using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace PirateFlixWindows.Services;

public sealed record AudioDescScanResult(int StreamIndex, int AudioIndex, string TrackLabel);

/// <summary>
/// Scanner natif ultra-rapide d'Audiodescription directement sur les flux AllDebrid (Range: bytes=0-262143).
/// Parse les entêtes Matroska/EBML (TrackEntry: Language, Name, FlagVisualImpaired) et MP4 (moov/trak) sans aucun serveur cloud.
/// </summary>
public static class AudioDescHeaderScanner
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(6) };
    private static readonly ConcurrentDictionary<string, (int AudioIndex, string Label)?> Cache = new();

    private static readonly Regex AdRegex = new(
        @"(?:\baudiodesc\w*|\baudio[\s._-]*desc\w*|\bdescription[\s._-]*audio|\bvisual[\s._-]*impair\w*|\bmalvoyant\w*|\bnon[\s._-]*voyant\w*|\bdvs\b|\bvf[\s._-]*ad\b|\bfrench[\s._-]*ad\b|\bfr[\s._-]*ad\b|\bad[\s._-]*(?:fr|vf|vff|fre|fra)\b|\(ad\)|\[ad\]|\b-\s*ad\b|\bad\s*-)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled
    );

    private static readonly Regex FrRegex = new(
        @"(?:\bfr\b|\bfre\b|\bfra\b|\bfrench\b|\bfran[cç]ais\b|\bvf\b|\bvff\b|\bvfi\b|\bvfb\b|\btruefrench\b|\bquebec\b|\bvq\b)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled
    );

    static AudioDescHeaderScanner()
    {
        Http.DefaultRequestHeaders.TryAddWithoutValidation("User-Agent", "Mozilla/5.0");
    }

    public static async Task<AudioDescScanResult?> FindFrenchAudioDescAsync(IReadOnlyList<string> urls, CancellationToken ct = default)
    {
        if (urls == null || urls.Count == 0) return null;
        int limit = Math.Min(urls.Count, 14);
        using var sem = new SemaphoreSlim(6);
        var tasks = new Task<(int Idx, int AudioIdx, string Label)?>[limit];
        for (int i = 0; i < limit; i++)
        {
            int idx = i;
            string url = urls[i];
            tasks[i] = Task.Run(async () =>
            {
                await sem.WaitAsync(ct).ConfigureAwait(false);
                try
                {
                    var found = await ProbeSingleUrlAsync(url, ct).ConfigureAwait(false);
                    return found.HasValue ? (idx, found.Value.AudioIndex, found.Value.Label) : ((int, int, string)?)null;
                }
                catch { return null; }
                finally { sem.Release(); }
            }, ct);
        }

        var results = await Task.WhenAll(tasks).ConfigureAwait(false);
        foreach (var r in results)
        {
            if (r.HasValue) return new AudioDescScanResult(r.Value.Idx, r.Value.AudioIdx, r.Value.Label);
        }
        return null;
    }

    private static async Task<(int AudioIndex, string Label)?> ProbeSingleUrlAsync(string url, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(url)) return null;
        if (Cache.TryGetValue(url, out var cached)) return cached;

        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.Range = new RangeHeaderValue(0, 262143);
        using var resp = await Http.SendAsync(req, HttpCompletionOption.ResponseContentRead, ct).ConfigureAwait(false);
        if (!resp.IsSuccessStatusCode) return null;
        var data = await resp.Content.ReadAsByteArrayAsync(ct).ConfigureAwait(false);
        if (data.Length < 64) return null;

        (int AudioIndex, string Label)? found = null;
        if (data[0] == 0x1A && data[1] == 0x45 && data[2] == 0xDF && data[3] == 0xA3)
        {
            found = ScanEbmlTracksForFrenchAd(data);
        }
        else
        {
            found = ScanMp4TracksForFrenchAd(data);
        }
        Cache[url] = found;
        return found;
    }

    private static bool ReadEbmlId(byte[] buf, ref int pos, int end, out uint id)
    {
        id = 0;
        if (pos >= end) return false;
        byte first = buf[pos];
        int len = 0;
        for (int mask = 0x80; mask > 0 && len < 4; mask >>= 1)
        {
            len++;
            if ((first & mask) != 0) break;
        }
        if (len == 0 || pos + len > end) return false;
        uint val = 0;
        for (int i = 0; i < len; i++) val = (val << 8) | buf[pos + i];
        pos += len;
        id = val;
        return true;
    }

    private static bool ReadEbmlSize(byte[] buf, ref int pos, int end, out long size)
    {
        size = 0;
        if (pos >= end) return false;
        byte first = buf[pos];
        int len = 0;
        int mask = 0x80;
        while (mask > 0 && len < 8)
        {
            len++;
            if ((first & mask) != 0) break;
            mask >>= 1;
        }
        if (len == 0 || pos + len > end) return false;
        long val = first & (mask - 1);
        for (int i = 1; i < len; i++) val = (val << 8) | buf[pos + i];
        pos += len;
        size = val;
        return true;
    }

    private static (int AudioIndex, string Label)? ScanEbmlTracksForFrenchAd(byte[] data)
    {
        // Cherche le bloc Tracks (0x1654AE6B) dans les 256 Ko initiaux
        int tracksPos = -1;
        for (int i = 0; i + 4 < data.Length; i++)
        {
            if (data[i] == 0x16 && data[i + 1] == 0x54 && data[i + 2] == 0xAE && data[i + 3] == 0x6B)
            {
                tracksPos = i + 4;
                break;
            }
        }
        if (tracksPos < 0) return null;
        if (!ReadEbmlSize(data, ref tracksPos, data.Length, out long tracksSize)) return null;
        int tracksEnd = (int)Math.Min(data.Length, tracksPos + Math.Max(0, tracksSize));

        int audioIdx = 0;
        int p = tracksPos;
        while (p < tracksEnd)
        {
            if (!ReadEbmlId(data, ref p, tracksEnd, out uint id)) break;
            if (!ReadEbmlSize(data, ref p, tracksEnd, out long sz) || sz < 0) break;
            int childEnd = (int)Math.Min(tracksEnd, p + sz);
            if (id == 0xAE) // TrackEntry
            {
                int trackType = 0;
                string lang = "";
                string name = "";
                bool visualImpaired = false;

                int tp = p;
                while (tp < childEnd)
                {
                    if (!ReadEbmlId(data, ref tp, childEnd, out uint cid)) break;
                    if (!ReadEbmlSize(data, ref tp, childEnd, out long csz) || csz < 0) break;
                    int valEnd = (int)Math.Min(childEnd, tp + csz);
                    int valLen = valEnd - tp;
                    if (cid == 0x83 && valLen >= 1 && valLen <= 4) // TrackType
                    {
                        int v = 0;
                        for (int k = tp; k < valEnd; k++) v = (v << 8) | data[k];
                        trackType = v;
                    }
                    else if ((cid == 0x22B59C || cid == 0x22B59D) && valLen > 0 && valLen < 64) // Language / LanguageBCP47
                    {
                        var s = Encoding.UTF8.GetString(data, tp, valLen).Trim('\0', ' ');
                        if (!string.IsNullOrEmpty(s)) lang = s;
                    }
                    else if (cid == 0x536E && valLen > 0 && valLen < 256) // Name
                    {
                        name = Encoding.UTF8.GetString(data, tp, valLen).Trim('\0', ' ');
                    }
                    else if (cid == 0x55AD && valLen >= 1) // FlagVisualImpaired
                    {
                        for (int k = tp; k < valEnd; k++) if (data[k] != 0) visualImpaired = true;
                    }
                    tp = valEnd;
                }

                if (trackType == 2) // Audio
                {
                    string meta = $"{lang} {name}";
                    bool isFr = FrRegex.IsMatch(meta);
                    bool isAd = visualImpaired || AdRegex.IsMatch(name);
                    if (isFr && isAd)
                    {
                        string lbl = string.IsNullOrWhiteSpace(name) ? "Français (AD)" : name;
                        return (audioIdx, lbl);
                    }
                    audioIdx++;
                }
            }
            p = childEnd;
        }
        return null;
    }

    private static (int AudioIndex, string Label)? ScanMp4TracksForFrenchAd(byte[] data)
    {
        string ascii = Encoding.Latin1.GetString(data);
        int idx = 0;
        int audioIdx = 0;
        while ((idx = ascii.IndexOf("trak", idx, StringComparison.Ordinal)) >= 0)
        {
            int nextTrak = ascii.IndexOf("trak", idx + 4, StringComparison.Ordinal);
            int end = nextTrak > 0 ? Math.Min(nextTrak, idx + 8192) : Math.Min(ascii.Length, idx + 8192);
            string chunk = ascii[idx..end];
            if (chunk.Contains("soun", StringComparison.Ordinal))
            {
                bool isAd = AdRegex.IsMatch(chunk) || chunk.Contains("describes-video", StringComparison.OrdinalIgnoreCase);
                bool isFr = FrRegex.IsMatch(chunk);
                if (isAd && isFr) return (audioIdx, "Français (AD)");
                audioIdx++;
            }
            idx += 4;
        }
        return null;
    }
}
