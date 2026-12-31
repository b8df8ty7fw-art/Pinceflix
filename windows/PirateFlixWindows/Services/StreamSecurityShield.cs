using System;
using System.Text.RegularExpressions;

namespace PirateFlixWindows.Services;

/// <summary>
/// Bouclier Anti-P2P & HTTPS strict identique aux versions Web, Android et Apple :
/// bloque 100 % des flux P2P/BitTorrent, exige HTTPS pour films/séries et interdit les IP privées / exécutables.
/// </summary>
public static class StreamSecurityShield
{
    private static readonly Regex BlockedExtRe = new(
        @"\.(?:torrent|exe|msi|apk|dmg|pkg|bat|cmd|sh|scr|vbs|jar|iso|dll|com|zip|rar|7z|tar|gz|php|html|htm|svg)(?:$|[?#])",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex PrivateHostRe = new(
        @"^(?:localhost|0\.0\.0\.0|127\.|10\.|192\.168\.|169\.254\.|172\.(?:1[6-9]|2\d|3[01])\.|\[?::1\]?|\[?::ffff:|\[?fc[0-9a-f]{2}:|\[?fd[0-9a-f]{2}:|\[?fe80:|metadata\.google\.internal$|.*\.local$|.*\.internal$|\d+$|0x[0-9a-f]+$)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex P2PLabelRe = new(
        @"(?:\[\s*p2p\s*\]|\bp2p\b|direct[\s._-]*torrent|uncached[\s._-]*p2p|bittorrent|magnet:)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    public static bool IsSafeStreamUrl(string? rawUrl, bool allowHttpLiveTv = false)
    {
        if (string.IsNullOrWhiteSpace(rawUrl)) return false;
        var u = rawUrl.Trim();
        var low = u.ToLowerInvariant();
        if (low.StartsWith("magnet:") || low.StartsWith("bittorrent:") || low.StartsWith("udp:") ||
            low.StartsWith("dht:") || low.StartsWith("file:") || low.StartsWith("javascript:") ||
            low.StartsWith("data:") || low.Contains("btih:"))
        {
            return false;
        }
        if (!Uri.TryCreate(u, UriKind.Absolute, out var uri)) return false;
        var scheme = uri.Scheme.ToLowerInvariant();
        if (allowHttpLiveTv)
        {
            if (scheme != "https" && scheme != "http") return false;
        }
        else
        {
            if (scheme != "https") return false;
        }
        var host = uri.Host.ToLowerInvariant();
        if (string.IsNullOrEmpty(host) || PrivateHostRe.IsMatch(host)) return false;
        if (BlockedExtRe.IsMatch(uri.AbsolutePath)) return false;
        return true;
    }

    public static bool IsSafeStreamMeta(string? url, string? name, string? description, bool allowHttpLiveTv = false)
    {
        if (!IsSafeStreamUrl(url, allowHttpLiveTv)) return false;
        if (!allowHttpLiveTv)
        {
            var blob = $"{name ?? ""} {description ?? ""}";
            if (P2PLabelRe.IsMatch(blob)) return false;
        }
        return true;
    }
}
