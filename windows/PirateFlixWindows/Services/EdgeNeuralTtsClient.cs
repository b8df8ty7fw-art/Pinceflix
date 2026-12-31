using System;
using System.Buffers.Binary;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net.WebSockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace PirateFlixWindows.Services;

/// <summary>
/// Client natif direct Microsoft Edge Neural TTS v2 (zéro serveur cloud, zéro quota, 100 % illimité).
/// Implémente le protocole officiel Sec-MS-GEC v2 (CS64 + SHA-256 ajusté) + WebSocket WSS direct.
/// </summary>
public static class EdgeNeuralTtsClient
{
    private const string TrustedClientToken = "6A5AA1D4EAFF4E9FB37E23D68491D6F4";
    private const string ChromiumFullVersion = "143.0.3650.75";
    private const string ChromiumMajorVersion = "143";
    private const string SecMsGecVersion = "2-" + ChromiumFullVersion;
    private const string WssBaseUrl = "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1?TrustedClientToken=" + TrustedClientToken;
    private const long WinEpochSeconds = 11644473600L;

    private static double _clockSkewSeconds = 0.0;

    private static readonly uint[] Sha256Initial =
    {
        0x6A09E667u, 0xBB67AE85u, 0x3C6EF372u, 0xA54FF53Au,
        0x510E527Fu, 0x9B05688Cu, 0x1F83D9ABu, 0x5BE0CD19u
    };

    private static readonly uint[] Sha256State =
    {
        0xFD9FBEA2u, 0x91243CE7u, 0xBE499094u, 0xCD2E1E0Au,
        0x6C006F49u, 0x04BD35ABu, 0xFEB0A7E4u, 0x03EFFBD2u
    };

    private static readonly uint[] Sha256Schedule =
    {
        0xEB24BF9Eu, 0x1558691Fu, 0xA0C09EE2u, 0x0CFA32BAu,
        0xA622EE8Cu, 0xD1DD9491u, 0xC0DD25A0u, 0xF9E70AB6u,
        0xF0C31573u, 0x7058CE4Eu, 0x7188E606u, 0x00E5AB33u,
        0xD258B060u, 0x72766564u
    };

    private static readonly uint[] Sha256K =
    {
        0x428A2F98u, 0x71374491u, 0xB5C0FBCFu, 0xE9B5DBA5u, 0x3956C25Bu, 0x59F111F1u, 0x923F82A4u, 0xAB1C5ED5u,
        0xD807AA98u, 0x12835B01u, 0x243185BEu, 0x550C7DC3u, 0x72BE5D74u, 0x80DEB1FEu, 0x9BDC06A7u, 0xC19BF174u,
        0xE49B69C1u, 0xEFBE4786u, 0x0FC19DC6u, 0x240CA1CCu, 0x2DE92C6Fu, 0x4A7484AAu, 0x5CB0A9DCu, 0x76F988DAu,
        0x983E5152u, 0xA831C66Du, 0xB00327C8u, 0xBF597FC7u, 0xC6E00BF3u, 0xD5A79147u, 0x06CA6351u, 0x14292967u,
        0x27B70A85u, 0x2E1B2138u, 0x4D2C6DFCu, 0x53380D13u, 0x650A7354u, 0x766A0ABBu, 0x81C2C92Eu, 0x92722C85u,
        0xA2BFE8A1u, 0xA81A664Bu, 0xC24B8B70u, 0xC76C51A3u, 0xD192E819u, 0xD6990624u, 0xF40E3585u, 0x106AA070u,
        0x19A4C116u, 0x1E376C08u, 0x2748774Cu, 0x34B0BCB5u, 0x391C0CB3u, 0x4ED8AA4Au, 0x5B9CCA4Fu, 0x682E6FF3u,
        0x748F82EEu, 0x78A5636Fu, 0x84C87814u, 0x8CC70208u, 0x90BEFFFAu, 0xA4506CEBu, 0xBEF9A3F7u, 0xC67178F2u
    };

    private const uint Sha256Adjustment = 0xC9DC06A7u;
    private const uint Sha256Sigma0Adjustment = 0x059C0B80u;
    private const uint Sha256Sigma1Adjustment = 0x000B92C0u;

    private static readonly (uint Coeff, uint Offset)[] Cs64Coefficients =
    {
        (0xE82E91B1u, 0xB32700D0u), (0x44DE24C6u, 0x88DFF51Du),
        (0x3BEB65BCu, 0x29514038u), (0xC89C5933u, 0xB328CBDFu),
        (0x8D1EC211u, 0xD405B4D5u), (0x314EF5D5u, 0x26E55F3Cu),
        (0xE92491B1u, 0x607801C6u), (0xF0A5B9D5u, 0x82B2C1FBu),
        (0x06064CF3u, 0xFA51A3DAu), (0xDA79FA60u, 0x207CC464u),
        (0xBED20560u, 0x3C3C74F3u), (0x89F9C9F8u, 0xD2D14B61u),
        (0x35FA38C6u, 0xBB04A2C1u), (0xCB49E3C6u, 0xC5626167u)
    };

    private static uint Ror(uint v, int n) => (v >> n) | (v << (32 - n));
    private static uint Rol16(uint v) => (v << 16) | (v >> 16);
    private static uint Sigma0(uint v) => Ror(v, 7) ^ Ror(v, 18) ^ (v >> 3);
    private static uint Sigma1(uint v) => Ror(v, 17) ^ Ror(v, 19) ^ (v >> 10);

    private static uint[] Sha256Rounds(uint[] st, uint[] w, int firstRound)
    {
        uint a = st[0], b = st[1], c = st[2], d = st[3], e = st[4], f = st[5], g = st[6], h = st[7];
        for (int i = firstRound; i < 64; i++)
        {
            uint k = (firstRound == 14 && i == 14) ? Sha256Adjustment : Sha256K[i];
            uint s1 = Ror(e, 6) ^ Ror(e, 11) ^ Ror(e, 25);
            uint ch = g ^ (e & (f ^ g));
            uint t1 = unchecked(h + s1 + ch + k + w[i]);
            uint s0 = Ror(a, 2) ^ Ror(a, 13) ^ Ror(a, 22);
            uint maj = (a & b) | (c & (a | b));
            uint t2 = unchecked(s0 + maj);
            h = g; g = f; f = e; e = unchecked(d + t1);
            d = c; c = b; b = a; a = unchecked(t1 + t2);
        }
        return new[] { a, b, c, d, e, f, g, h };
    }

    private static uint[] Sha256Init(byte[] data)
    {
        var w = new uint[64];
        w[14] = ((uint)data[0] << 16) | ((uint)data[1] << 8) | data[2];
        w[15] = ((uint)data[3] << 24) | ((uint)data[4] << 16) | ((uint)data[5] << 8) | data[6];
        for (int i = 16; i < 30; i++)
        {
            uint val = Sha256Schedule[i - 16];
            if (i - 2 >= 14)
            {
                uint s1 = Sigma1(w[i - 2]);
                val = unchecked(val + (i == 16 ? (s1 ^ Sha256Sigma1Adjustment) : s1));
            }
            if (i - 7 >= 14) val = unchecked(val + w[i - 7]);
            if (i - 15 >= 14)
            {
                uint s0 = Sigma0(w[i - 15]);
                val = unchecked(val + (i == 29 ? (s0 ^ Sha256Sigma0Adjustment) : s0));
            }
            w[i] = val;
        }
        w[30] = unchecked(Sigma1(w[28]) + w[23] + Sigma0(w[15]) + w[14] + Sha256Adjustment - Sha256K[14]);
        for (int i = 31; i < 64; i++)
        {
            w[i] = unchecked(Sigma1(w[i - 2]) + w[i - 7] + Sigma0(w[i - 15]) + w[i - 16]);
        }
        var working = Sha256Rounds(Sha256State, w, 14);
        var res = new uint[8];
        for (int i = 0; i < 8; i++) res[i] = unchecked(Sha256Initial[i] + working[i]);
        return res;
    }

    private static byte[] TokenSha256Digest(byte[] data)
    {
        int length = 57 + data.Length;
        int padZeros = (((55 - length) % 64) + 64) % 64;
        int remLen = data.Length - 7;
        var padded = new byte[remLen + 1 + padZeros + 8];
        Buffer.BlockCopy(data, 7, padded, 0, remLen);
        padded[remLen] = 0x80;
        BinaryPrimitives.WriteUInt64BigEndian(padded.AsSpan(padded.Length - 8, 8), (ulong)length * 8UL);

        var state = Sha256Init(data);
        var w = new uint[64];
        for (int off = 0; off < padded.Length; off += 64)
        {
            for (int i = 0; i < 16; i++)
                w[i] = BinaryPrimitives.ReadUInt32BigEndian(padded.AsSpan(off + i * 4, 4));
            for (int i = 16; i < 64; i++)
                w[i] = unchecked(Sigma1(w[i - 2]) + w[i - 7] + Sigma0(w[i - 15]) + w[i - 16]);
            var working = Sha256Rounds(state, w, 0);
            for (int i = 0; i < 8; i++) state[i] = unchecked(state[i] + working[i]);
        }
        var outBytes = new byte[32];
        for (int i = 0; i < 8; i++)
            BinaryPrimitives.WriteUInt32BigEndian(outBytes.AsSpan(i * 4, 4), state[i]);
        return outBytes;
    }

    private static (uint Lo, uint Hi) Cs64Digest(byte[] data, byte[] digest)
    {
        uint keyA = BinaryPrimitives.ReadUInt32LittleEndian(digest.AsSpan(0, 4)) | 1u;
        uint keyB = BinaryPrimitives.ReadUInt32LittleEndian(digest.AsSpan(4, 4)) | 1u;
        uint facA = unchecked(keyA * 0x82893933u);
        uint facB = unchecked(keyB * 0x82893933u);

        var terms = new List<uint>(32);
        var offsets = new List<uint>(32);
        for (int i = 0; i < Cs64Coefficients.Length; i++)
        {
            terms.Add(unchecked(Cs64Coefficients[i].Coeff * (i % 2 == 0 ? facA : facB)));
            offsets.Add(Cs64Coefficients[i].Offset);
        }

        int rawLen = 1 + data.Length;
        int padLen = (rawLen + 3) & ~3;
        var buf = new byte[padLen];
        Buffer.BlockCopy(data, 0, buf, 1, data.Length);
        int wordCount = padLen / 4;
        var words = new List<uint>(wordCount + 1);
        for (int i = 0; i < wordCount; i++)
            words.Add(BinaryPrimitives.ReadUInt32LittleEndian(buf.AsSpan(i * 4, 4)));
        if (words.Count % 2 != 0) words.Add(0u);

        for (int i = 0; i < words.Count; i++)
        {
            uint word = words[i];
            uint term = unchecked(word * (i % 2 == 0 ? keyA : keyB));
            uint offset = unchecked(Rol16(word) * (i % 2 == 0 ? 0xEF0569FBu : 0xC31713DBu));
            if (i == 0)
            {
                term = unchecked(term + 0xF2F90B1Au * facA);
                offset = unchecked(offset + 0x0B1A0000u);
            }
            terms.Add(term);
            offsets.Add(offset);
        }

        uint swapAcc = 0, swapLast = 0, state = 0, acc = 0;
        for (int i = 0; i < terms.Count; i += 2)
        {
            uint x = terms[i], y = terms[i + 1];
            uint t = Rol16(unchecked(offsets[i] + x));
            uint q = unchecked(t * 0x76F50F34u);
            swapAcc = unchecked(swapAcc + (Rol16(q) * 0xC3EFEA97u + q));

            t = Rol16(unchecked(offsets[i + 1] + y));
            q = unchecked(t * 0x1881CE3Cu);
            swapLast = unchecked(Rol16(q) * 0x35BD1EC9u + q);
            swapAcc = unchecked(swapAcc + swapLast);

            state = unchecked(state * keyA + x);
            state = unchecked(Rol16(state) * 0xCF98B111u);
            state = unchecked(Rol16(state) * 0x87085B9Fu);
            state = unchecked(Rol16(state) * 0x12CEB96Du);
            state = unchecked(Rol16(state) * 0x257E1D83u);
            acc = unchecked(acc + state);

            t = unchecked(state * keyB + y);
            t = unchecked(Rol16(t) * 0xA27416F5u);
            t = unchecked(Rol16(t) * 0xD38396FFu);
            state = unchecked(Rol16(unchecked(Rol16(t) * 0x7C932B89u)) * 0xBFA49F69u);
            acc = unchecked(acc + state);
        }
        return (swapLast ^ state, swapAcc ^ acc);
    }

    public static string GenerateSecMsGecV2(double? unixSecondsOverride = null)
    {
        double unix = unixSecondsOverride ?? (DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0 + _clockSkewSeconds);
        long secs = (long)Math.Floor(unix) + WinEpochSeconds;
        secs -= secs % 300L;
        string raw = $"{secs}0000000{TrustedClientToken}";
        byte[] data = Encoding.ASCII.GetBytes(raw);
        byte[] digest = TokenSha256Digest(data);
        var (lo, hi) = Cs64Digest(data, digest);
        Span<byte> csBytes = stackalloc byte[8];
        BinaryPrimitives.WriteUInt32LittleEndian(csBytes[..4], lo);
        BinaryPrimitives.WriteUInt32LittleEndian(csBytes[4..], hi);
        return $"{Convert.ToHexString(csBytes)}-{Convert.ToHexString(digest)}";
    }

    private static string JsUtcTimestamp()
    {
        var now = DateTime.UtcNow;
        return now.ToString("ddd MMM dd yyyy HH:mm:ss", CultureInfo.InvariantCulture) + " GMT+0000 (Coordinated Universal Time)";
    }

    private static string EscapeXml(string s) =>
        (s ?? "").Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace("\"", "&quot;").Replace("'", "&apos;");

    public static async Task<byte[]?> SynthesizeAsync(string text, string voice = "fr-FR-HenriNeural", double rate = 1.0, CancellationToken ct = default)
    {
        var clean = (text ?? "").Trim();
        if (string.IsNullOrWhiteSpace(clean)) return null;
        if (clean.Length > 360) clean = clean[..360];

        var safeVoice = string.IsNullOrWhiteSpace(voice) ? "fr-FR-HenriNeural" : voice.Trim();
        int pct = (int)Math.Round((Math.Clamp(rate, 0.5, 2.0) - 1.0) * 100.0);
        string rateStr = pct >= 0 ? $"+{pct}%" : $"{pct}%";

        for (int attempt = 0; attempt < 2; attempt++)
        {
            using var ws = new ClientWebSocket();
            ws.Options.SetRequestHeader("Pragma", "no-cache");
            ws.Options.SetRequestHeader("Cache-Control", "no-cache");
            ws.Options.SetRequestHeader("Origin", "chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold");
            ws.Options.SetRequestHeader("User-Agent", $"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/{ChromiumMajorVersion}.0.0.0 Safari/537.36 Edg/{ChromiumMajorVersion}.0.0.0");
            ws.Options.SetRequestHeader("Accept-Language", "en-US,en;q=0.9");
            ws.Options.SetRequestHeader("Cookie", $"muid={Convert.ToHexString(RandomNumberGenerator.GetBytes(16))};");

            string connId = Guid.NewGuid().ToString("N");
            string gec = GenerateSecMsGecV2();
            var uri = new Uri($"{WssBaseUrl}&ConnectionId={connId}&Sec-MS-GEC={gec}&Sec-MS-GEC-Version={SecMsGecVersion}");

            using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            timeoutCts.CancelAfter(TimeSpan.FromSeconds(10));
            try
            {
                await ws.ConnectAsync(uri, timeoutCts.Token).ConfigureAwait(false);
            }
            catch (WebSocketException)
            {
                if (attempt == 0)
                {
                    await SyncClockFromMicrosoftAsync(timeoutCts.Token).ConfigureAwait(false);
                    continue;
                }
                return null;
            }
            catch
            {
                return null;
            }

            try
            {
                string ts = JsUtcTimestamp();
                string cfgMsg =
                    $"X-Timestamp:{ts}\r\n" +
                    "Content-Type:application/json; charset=utf-8\r\n" +
                    "Path:speech.config\r\n\r\n" +
                    "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"false\"},\"outputFormat\":\"audio-24khz-48kbitrate-mono-mp3\"}}}}\r\n";

                string reqId = Guid.NewGuid().ToString("N");
                string ssml =
                    "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='fr-FR'>" +
                    $"<voice name='{EscapeXml(safeVoice)}'>" +
                    $"<prosody pitch='+0Hz' rate='{rateStr}' volume='+0%'>{EscapeXml(clean)}</prosody>" +
                    "</voice></speak>";
                string ssmlMsg =
                    $"X-RequestId:{reqId}\r\n" +
                    "Content-Type:application/ssml+xml\r\n" +
                    $"X-Timestamp:{ts}Z\r\n" +
                    "Path:ssml\r\n\r\n" +
                    ssml;

                await ws.SendAsync(Encoding.UTF8.GetBytes(cfgMsg), WebSocketMessageType.Text, true, timeoutCts.Token).ConfigureAwait(false);
                await ws.SendAsync(Encoding.UTF8.GetBytes(ssmlMsg), WebSocketMessageType.Text, true, timeoutCts.Token).ConfigureAwait(false);

                using var mp3 = new MemoryStream(16384);
                var rxBuf = new byte[16384];
                using var msgStream = new MemoryStream(16384);

                while (ws.State == WebSocketState.Open && !timeoutCts.IsCancellationRequested)
                {
                    msgStream.SetLength(0);
                    WebSocketReceiveResult r;
                    do
                    {
                        r = await ws.ReceiveAsync(rxBuf, timeoutCts.Token).ConfigureAwait(false);
                        if (r.MessageType == WebSocketMessageType.Close) goto Done;
                        if (r.Count > 0) msgStream.Write(rxBuf, 0, r.Count);
                    } while (!r.EndOfMessage);

                    var msgBytes = msgStream.ToArray();
                    if (r.MessageType == WebSocketMessageType.Text)
                    {
                        string txt = Encoding.UTF8.GetString(msgBytes);
                        if (txt.Contains("Path:turn.end", StringComparison.OrdinalIgnoreCase))
                        {
                            break;
                        }
                    }
                    else if (r.MessageType == WebSocketMessageType.Binary && msgBytes.Length >= 2)
                    {
                        int hdrLen = (msgBytes[0] << 8) | msgBytes[1];
                        if (hdrLen + 2 <= msgBytes.Length)
                        {
                            string hdr = Encoding.ASCII.GetString(msgBytes, 2, hdrLen);
                            if (hdr.Contains("Path:audio", StringComparison.OrdinalIgnoreCase))
                            {
                                int payloadLen = msgBytes.Length - (hdrLen + 2);
                                if (payloadLen > 0) mp3.Write(msgBytes, hdrLen + 2, payloadLen);
                            }
                        }
                    }
                }
            Done:
                try { if (ws.State == WebSocketState.Open) await ws.CloseAsync(WebSocketCloseStatus.NormalClosure, "", CancellationToken.None).ConfigureAwait(false); } catch { }
                var arr = mp3.ToArray();
                if (arr.Length >= 128) return arr;
            }
            catch
            {
                if (attempt == 1) return null;
            }
        }
        return null;
    }

    private static async Task SyncClockFromMicrosoftAsync(CancellationToken ct)
    {
        try
        {
            using var http = new System.Net.Http.HttpClient { Timeout = TimeSpan.FromSeconds(4) };
            using var resp = await http.GetAsync("https://speech.platform.bing.com/", ct).ConfigureAwait(false);
            if (resp.Headers.Date.HasValue)
            {
                double serverUnix = resp.Headers.Date.Value.ToUnixTimeMilliseconds() / 1000.0;
                double localUnix = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0;
                _clockSkewSeconds = serverUnix - localUnix;
            }
        }
        catch { }
    }
}
