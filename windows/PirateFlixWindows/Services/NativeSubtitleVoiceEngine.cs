using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Media;

namespace PirateFlixWindows.Services;

public sealed record SubtitleCue(double Start, double End, string Text);

public sealed class NativeSubtitleVoiceEngine : IDisposable
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(10) };
    private readonly ConcurrentDictionary<string, string> _audioFileCache = new();
    private readonly ConcurrentDictionary<string, Task<string?>> _inFlight = new();
    private readonly MediaPlayer _ttsPlayer = new();
    private readonly string _cacheDir;

    private List<SubtitleCue> _cues = new();
    private int _lastSpokenIdx = -1;
    private string _lastSpokenKey = "";
    private string _lastSpokenText = "";
    private DateTime _lastSpokenAt = DateTime.MinValue;
    private CancellationTokenSource _cts = new();

    public bool VoiceEnabled { get; set; }
    public string VoiceName { get; set; } = "fr-FR-HenriNeural";
    public double VoiceVolume { get; set; } = 0.72;
    public double VoiceRate { get; set; } = 1.05;
    public string GatewayBaseUrl { get; set; } = "https://pinceflix-edge-gateway.pinceflix-ezio.workers.dev";

    public bool HasCues => _cues.Count > 0;

    public NativeSubtitleVoiceEngine()
    {
        _cacheDir = Path.Combine(Path.GetTempPath(), "pirateflix_win_tts");
        Directory.CreateDirectory(_cacheDir);
        Http.DefaultRequestHeaders.TryAddWithoutValidation("User-Agent", $"PirateFlixWindows/{App.AppVersion}");
    }

    public async Task<int> LoadFromUrlAsync(string subUrl)
    {
        StopSpeaking();
        _cues = new List<SubtitleCue>();
        ResetSpokenTracking();
        if (string.IsNullOrWhiteSpace(subUrl)) return 0;

        string text = "";
        try
        {
            text = await Http.GetStringAsync(subUrl);
        }
        catch
        {
            try
            {
                if (!string.IsNullOrWhiteSpace(GatewayBaseUrl))
                {
                    var proxied = $"{GatewayBaseUrl.TrimEnd('/')}/proxy/sub?url={Uri.EscapeDataString(subUrl)}";
                    text = await Http.GetStringAsync(proxied);
                }
            }
            catch { }
        }

        if (string.IsNullOrWhiteSpace(text)) return 0;
        _cues = ParseSubtitles(text);
        if (VoiceEnabled && _cues.Count > 0)
        {
            PrefetchNextCues(-1);
        }
        return _cues.Count;
    }

    public void Clear()
    {
        StopSpeaking();
        _cues = new List<SubtitleCue>();
        ResetSpokenTracking();
    }

    public void ResetSpokenTracking()
    {
        _lastSpokenIdx = -1;
        _lastSpokenKey = "";
        _lastSpokenText = "";
        _lastSpokenAt = DateTime.MinValue;
    }

    public void StopSpeaking()
    {
        try { _cts.Cancel(); } catch { }
        _cts = new CancellationTokenSource();
        try { _ttsPlayer.Stop(); } catch { }
    }

    public string? EvaluateAt(double currentSec, bool isPlaying)
    {
        if (_cues.Count == 0) return null;

        int activeIdx = FindCueIndexAt(currentSec);
        if (activeIdx < 0) return null;

        var cue = _cues[activeIdx];
        if (VoiceEnabled && isPlaying)
        {
            var key = $"{activeIdx}:{cue.Start:F2}";
            var norm = NormalizeText(cue.Text);
            var isDup = key == _lastSpokenKey ||
                        (norm == _lastSpokenText && (DateTime.UtcNow - _lastSpokenAt).TotalSeconds < 4.0);
            if (!isDup && activeIdx != _lastSpokenIdx)
            {
                _lastSpokenIdx = activeIdx;
                _lastSpokenKey = key;
                _lastSpokenText = norm;
                _lastSpokenAt = DateTime.UtcNow;
                _ = SpeakCueAsync(cue.Text, _cts.Token);
                PrefetchNextCues(activeIdx);
            }
        }
        return cue.Text;
    }

    private int FindCueIndexAt(double sec)
    {
        int lo = 0, hi = _cues.Count - 1;
        while (lo <= hi)
        {
            int mid = (lo + hi) >> 1;
            var c = _cues[mid];
            if (sec < c.Start) hi = mid - 1;
            else if (sec > c.End) lo = mid + 1;
            else return mid;
        }
        return -1;
    }

    private void PrefetchNextCues(int fromIdx)
    {
        for (int i = fromIdx + 1; i <= Math.Min(_cues.Count - 1, fromIdx + 3); i++)
        {
            var txt = _cues[i].Text;
            if (!string.IsNullOrWhiteSpace(txt))
            {
                _ = FetchTtsFileAsync(txt);
            }
        }
    }

    private async Task SpeakCueAsync(string text, CancellationToken ct)
    {
        try
        {
            var filePath = await FetchTtsFileAsync(text);
            if (ct.IsCancellationRequested || string.IsNullOrEmpty(filePath) || !File.Exists(filePath)) return;

            await System.Windows.Application.Current.Dispatcher.InvokeAsync(() =>
            {
                if (ct.IsCancellationRequested || !VoiceEnabled) return;
                try
                {
                    _ttsPlayer.Stop();
                    _ttsPlayer.Open(new Uri(filePath));
                    _ttsPlayer.Volume = Math.Clamp(VoiceVolume, 0.05, 1.0);
                    _ttsPlayer.Play();
                }
                catch { }
            });
        }
        catch { }
    }

    private Task<string?> FetchTtsFileAsync(string rawText)
    {
        var clean = NormalizeText(rawText);
        if (string.IsNullOrWhiteSpace(clean)) return Task.FromResult<string?>(null);
        var rateClamped = Math.Clamp(VoiceRate, 0.75, 1.5);
        var cacheKey = $"{VoiceName}|{rateClamped:F2}|{clean}";
        if (_audioFileCache.TryGetValue(cacheKey, out var existing) && File.Exists(existing))
        {
            return Task.FromResult<string?>(existing);
        }

        return _inFlight.GetOrAdd(cacheKey, async _ =>
        {
            try
            {
                // 1) Moteur DIRECT Microsoft Edge Neural TTS v2 (0 serveur cloud, 100 % gratuit & illimité)
                byte[]? bytes = await EdgeNeuralTtsClient.SynthesizeAsync(clean, VoiceName, rateClamped).ConfigureAwait(false);

                // 2) Repli passerelle locale/cloud uniquement si le direct échoue
                if (bytes == null || bytes.Length < 128)
                {
                    var gw = string.IsNullOrWhiteSpace(GatewayBaseUrl)
                        ? "http://127.0.0.1:8787"
                        : GatewayBaseUrl.TrimEnd('/');
                    var url = $"{gw}/tts?text={Uri.EscapeDataString(clean)}&voice={Uri.EscapeDataString(VoiceName)}&rate={rateClamped.ToString("F2", System.Globalization.CultureInfo.InvariantCulture)}";
                    bytes = await Http.GetByteArrayAsync(url).ConfigureAwait(false);
                }
                if (bytes == null || bytes.Length < 128) return null;
                var hash = Convert.ToHexString(System.Security.Cryptography.SHA1.HashData(System.Text.Encoding.UTF8.GetBytes(cacheKey)))[..16];
                var path = Path.Combine(_cacheDir, $"tts_{hash}.mp3");
                await File.WriteAllBytesAsync(path, bytes).ConfigureAwait(false);
                _audioFileCache[cacheKey] = path;
                return path;
            }
            catch
            {
                return null;
            }
            finally
            {
                _inFlight.TryRemove(cacheKey, out Task<string?> _);
            }
        });
    }

    private static string NormalizeText(string s)
    {
        var cleaned = Regex.Replace(s ?? "", @"<[^>]+>|\{\\[^}]+\}", " ");
        cleaned = Regex.Replace(cleaned, @"\s+", " ").Trim();
        return cleaned.Length > 300 ? cleaned[..300] : cleaned;
    }

    private static readonly Regex TimeLineRegex = new(
        @"(\d{1,2}:)?(\d{1,2}):(\d{2})[.,](\d{1,3})\s*-->\s*(\d{1,2}:)?(\d{1,2}):(\d{2})[.,](\d{1,3})",
        RegexOptions.Compiled
    );

    public static List<SubtitleCue> ParseSubtitles(string raw)
    {
        var result = new List<SubtitleCue>();
        var blocks = Regex.Split((raw ?? "").Replace("\r\n", "\n").Replace('\r', '\n'), @"\n{2,}");
        foreach (var blk in blocks)
        {
            var lines = blk.Split('\n', StringSplitOptions.RemoveEmptyEntries);
            int timeIdx = -1;
            Match? m = null;
            for (int i = 0; i < lines.Length; i++)
            {
                var mm = TimeLineRegex.Match(lines[i]);
                if (mm.Success)
                {
                    timeIdx = i;
                    m = mm;
                    break;
                }
            }
            if (timeIdx < 0 || m == null) continue;
            double start = ParseTime(m.Groups[1].Value, m.Groups[2].Value, m.Groups[3].Value, m.Groups[4].Value);
            double end = ParseTime(m.Groups[5].Value, m.Groups[6].Value, m.Groups[7].Value, m.Groups[8].Value);
            if (end <= start) end = start + 2.5;
            var txt = string.Join("\n", lines.Skip(timeIdx + 1))
                .Replace("&amp;", "&").Replace("&lt;", "<").Replace("&gt;", ">").Replace("&quot;", "\"");
            txt = Regex.Replace(txt, @"<[^>]+>|\{\\[^}]+\}", "").Trim();
            if (!string.IsNullOrWhiteSpace(txt))
            {
                result.Add(new SubtitleCue(start, end, txt));
            }
        }
        result.Sort((a, b) => a.Start.CompareTo(b.Start));
        return result;
    }

    private static double ParseTime(string hOpt, string mStr, string sStr, string msStr)
    {
        int h = string.IsNullOrEmpty(hOpt) ? 0 : int.Parse(hOpt.TrimEnd(':'));
        int m = int.Parse(mStr);
        int s = int.Parse(sStr);
        int ms = int.Parse(msStr.PadRight(3, '0')[..3]);
        return h * 3600 + m * 60 + s + ms / 1000.0;
    }

    public void Dispose()
    {
        StopSpeaking();
        try { _ttsPlayer.Close(); } catch { }
    }
}
