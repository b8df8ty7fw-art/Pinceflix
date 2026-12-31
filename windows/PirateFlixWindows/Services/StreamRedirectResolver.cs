using System;
using System.Collections.Concurrent;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Threading.Tasks;

namespace PirateFlixWindows.Services;

public static class StreamRedirectResolver
{
    private static readonly HttpClient Http = new(new HttpClientHandler { AllowAutoRedirect = true })
    {
        Timeout = TimeSpan.FromSeconds(7)
    };

    private static readonly ConcurrentDictionary<string, (DateTime At, string FinalUrl)> Cache = new();
    private static readonly ConcurrentDictionary<string, byte> InFlight = new();

    static StreamRedirectResolver()
    {
        Http.DefaultRequestHeaders.TryAddWithoutValidation("User-Agent", $"PirateFlixWindows/{App.AppVersion}");
    }

    public static string GetCachedOrOriginal(string rawUrl)
    {
        if (string.IsNullOrWhiteSpace(rawUrl)) return rawUrl;
        if (Cache.TryGetValue(rawUrl, out var hit) && (DateTime.UtcNow - hit.At).TotalSeconds < 300)
        {
            return hit.FinalUrl;
        }
        return rawUrl;
    }

    public static async Task<string> ResolveDirectAllDebridAsync(string rawUrl, bool allowHttpLiveTv = false)
    {
        if (!StreamSecurityShield.IsSafeStreamUrl(rawUrl, allowHttpLiveTv)) return rawUrl;
        var cached = GetCachedOrOriginal(rawUrl);
        if (!string.Equals(cached, rawUrl, StringComparison.Ordinal)) return cached;

        try
        {
            using var req = new HttpRequestMessage(HttpMethod.Get, rawUrl);
            req.Headers.Range = new RangeHeaderValue(0, 0);
            using var resp = await Http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead);
            var finalUrl = resp.RequestMessage?.RequestUri?.AbsoluteUri;
            if (!string.IsNullOrWhiteSpace(finalUrl) && StreamSecurityShield.IsSafeStreamUrl(finalUrl, allowHttpLiveTv))
            {
                Cache[rawUrl] = (DateTime.UtcNow, finalUrl);
                return finalUrl;
            }
        }
        catch { }

        return rawUrl;
    }

    public static void PreResolveInBackground(string? rawUrl)
    {
        if (string.IsNullOrWhiteSpace(rawUrl) || !StreamSecurityShield.IsSafeStreamUrl(rawUrl, false)) return;
        if (Cache.TryGetValue(rawUrl, out var hit) && (DateTime.UtcNow - hit.At).TotalSeconds < 240) return;
        if (!InFlight.TryAdd(rawUrl, 0)) return;

        _ = Task.Run(async () =>
        {
            try
            {
                await ResolveDirectAllDebridAsync(rawUrl, allowHttpLiveTv: false);
            }
            finally
            {
                InFlight.TryRemove(rawUrl, out _);
            }
        });
    }
}
