import Foundation

/// Client natif direct Microsoft Edge Neural TTS v2 (0 serveur cloud, 0 quota, 100 % gratuit & illimité).
/// Implémente le protocole officiel Sec-MS-GEC v2 (CS64 + SHA-256 ajusté) + WebSocket WSS natif URLSessionWebSocketTask.
final class EdgeNeuralTtsClient: @unchecked Sendable {
    static let shared = EdgeNeuralTtsClient()

    private let trustedClientToken = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    private let chromiumFullVersion = "143.0.3650.75"
    private let chromiumMajorVersion = "143"
    private var secMsGecVersion: String { "2-\(chromiumFullVersion)" }
    private var wssBase: String {
        "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1?TrustedClientToken=\(trustedClientToken)"
    }
    private let winEpochSec: Int64 = 11_644_473_600

    private let skewLock = NSLock()
    private var clockSkewSeconds: Double = 0.0

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 12
        return URLSession(configuration: cfg)
    }()

    private static let sha256Initial: [UInt32] = [
        0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
        0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19
    ]

    private static let sha256State: [UInt32] = [
        0xFD9FBEA2, 0x91243CE7, 0xBE499094, 0xCD2E1E0A,
        0x6C006F49, 0x04BD35AB, 0xFEB0A7E4, 0x03EFFBD2
    ]

    private static let sha256Schedule: [UInt32] = [
        0xEB24BF9E, 0x1558691F, 0xA0C09EE2, 0x0CFA32BA,
        0xA622EE8C, 0xD1DD9491, 0xC0DD25A0, 0xF9E70AB6,
        0xF0C31573, 0x7058CE4E, 0x7188E606, 0x00E5AB33,
        0xD258B060, 0x72766564
    ]

    private static let sha256K: [UInt32] = [
        0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5, 0x3956C25B, 0x59F111F1, 0x923F82A4, 0xAB1C5ED5,
        0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3, 0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174,
        0xE49B69C1, 0xEFBE4786, 0x0FC19DC6, 0x240CA1CC, 0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
        0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7, 0xC6E00BF3, 0xD5A79147, 0x06CA6351, 0x14292967,
        0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13, 0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85,
        0xA2BFE8A1, 0xA81A664B, 0xC24B8B70, 0xC76C51A3, 0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
        0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5, 0x391C0CB3, 0x4ED8AA4A, 0x5B9CCA4F, 0x682E6FF3,
        0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208, 0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2
    ]

    private static let sha256Adj: UInt32 = 0xC9DC06A7
    private static let sha256S0Adj: UInt32 = 0x059C0B80
    private static let sha256S1Adj: UInt32 = 0x000B92C0

    private static let cs64Coeff: [UInt32] = [
        0xE82E91B1, 0x44DE24C6, 0x3BEB65BC, 0xC89C5933, 0x8D1EC211, 0x314EF5D5, 0xE92491B1,
        0xF0A5B9D5, 0x06064CF3, 0xDA79FA60, 0xBED20560, 0x89F9C9F8, 0x35FA38C6, 0xCB49E3C6
    ]
    private static let cs64Off: [UInt32] = [
        0xB32700D0, 0x88DFF51D, 0x29514038, 0xB328CBDF, 0xD405B4D5, 0x26E55F3C, 0x607801C6,
        0x82B2C1FB, 0xFA51A3DA, 0x207CC464, 0x3C3C74F3, 0xD2D14B61, 0xBB04A2C1, 0xC5626167
    ]

    @inline(__always) private static func ror(_ v: UInt32, _ n: UInt32) -> UInt32 { (v >> n) | (v << (32 - n)) }
    @inline(__always) private static func rol16(_ v: UInt32) -> UInt32 { (v << 16) | (v >> 16) }
    @inline(__always) private static func sigma0(_ v: UInt32) -> UInt32 { ror(v, 7) ^ ror(v, 18) ^ (v >> 3) }
    @inline(__always) private static func sigma1(_ v: UInt32) -> UInt32 { ror(v, 17) ^ ror(v, 19) ^ (v >> 10) }

    @inline(__always) private static func readBE(_ b: [UInt8], _ o: Int) -> UInt32 {
        (UInt32(b[o]) << 24) | (UInt32(b[o + 1]) << 16) | (UInt32(b[o + 2]) << 8) | UInt32(b[o + 3])
    }

    @inline(__always) private static func readLE(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
    }

    private static func sha256Rounds(_ st: [UInt32], _ w: [UInt32], firstRound: Int) -> [UInt32] {
        var a = st[0], b = st[1], c = st[2], d = st[3]
        var e = st[4], f = st[5], g = st[6], h = st[7]
        for i in firstRound..<64 {
            let k: UInt32 = (firstRound == 14 && i == 14) ? sha256Adj : sha256K[i]
            let s1 = ror(e, 6) ^ ror(e, 11) ^ ror(e, 25)
            let ch = g ^ (e & (f ^ g))
            let t1 = h &+ s1 &+ ch &+ k &+ w[i]
            let s0 = ror(a, 2) ^ ror(a, 13) ^ ror(a, 22)
            let maj = (a & b) | (c & (a | b))
            let t2 = s0 &+ maj
            h = g; g = f; f = e; e = d &+ t1
            d = c; c = b; b = a; a = t1 &+ t2
        }
        return [a, b, c, d, e, f, g, h]
    }

    private static func sha256Init(_ data: [UInt8]) -> [UInt32] {
        var w = [UInt32](repeating: 0, count: 64)
        w[14] = (UInt32(data[0]) << 16) | (UInt32(data[1]) << 8) | UInt32(data[2])
        w[15] = readBE(data, 3)
        for i in 16..<30 {
            var v = sha256Schedule[i - 16]
            if i - 2 >= 14 {
                let s1 = sigma1(w[i - 2])
                v = v &+ (i == 16 ? (s1 ^ sha256S1Adj) : s1)
            }
            if i - 7 >= 14 { v = v &+ w[i - 7] }
            if i - 15 >= 14 {
                let s0 = sigma0(w[i - 15])
                v = v &+ (i == 29 ? (s0 ^ sha256S0Adj) : s0)
            }
            w[i] = v
        }
        w[30] = sigma1(w[28]) &+ w[23] &+ sigma0(w[15]) &+ w[14] &+ sha256Adj &- sha256K[14]
        for i in 31..<64 {
            w[i] = sigma1(w[i - 2]) &+ w[i - 7] &+ sigma0(w[i - 15]) &+ w[i - 16]
        }
        let working = sha256Rounds(sha256State, w, firstRound: 14)
        return (0..<8).map { sha256Initial[$0] &+ working[$0] }
    }

    private static func tokenSha256Digest(_ data: [UInt8]) -> [UInt8] {
        let length = 57 + data.count
        let padZeros = (((55 - length) % 64) + 64) % 64
        let remLen = data.count - 7
        var padded = [UInt8](repeating: 0, count: remLen + 1 + padZeros + 8)
        for i in 0..<remLen { padded[i] = data[7 + i] }
        padded[remLen] = 0x80
        let bitLen = UInt64(length) * 8
        for i in 0..<8 {
            padded[padded.count - 1 - i] = UInt8((bitLen >> (i * 8)) & 0xFF)
        }
        var state = sha256Init(data)
        var w = [UInt32](repeating: 0, count: 64)
        var off = 0
        while off < padded.count {
            for i in 0..<16 { w[i] = readBE(padded, off + i * 4) }
            for i in 16..<64 { w[i] = sigma1(w[i - 2]) &+ w[i - 7] &+ sigma0(w[i - 15]) &+ w[i - 16] }
            let working = sha256Rounds(state, w, firstRound: 0)
            for i in 0..<8 { state[i] = state[i] &+ working[i] }
            off += 64
        }
        var out = [UInt8](repeating: 0, count: 32)
        for i in 0..<8 {
            let v = state[i]
            out[i * 4] = UInt8((v >> 24) & 0xFF)
            out[i * 4 + 1] = UInt8((v >> 16) & 0xFF)
            out[i * 4 + 2] = UInt8((v >> 8) & 0xFF)
            out[i * 4 + 3] = UInt8(v & 0xFF)
        }
        return out
    }

    private static func cs64Digest(_ data: [UInt8], _ digest: [UInt8]) -> (UInt32, UInt32) {
        let keyA = readLE(digest, 0) | 1
        let keyB = readLE(digest, 4) | 1
        let facA = keyA &* 0x82893933
        let facB = keyB &* 0x82893933

        var terms: [UInt32] = []
        var offs: [UInt32] = []
        terms.reserveCapacity(32)
        offs.reserveCapacity(32)
        for i in 0..<14 {
            terms.append(cs64Coeff[i] &* (i % 2 == 0 ? facA : facB))
            offs.append(cs64Off[i])
        }

        let padLen = (1 + data.count + 3) & ~3
        var buf = [UInt8](repeating: 0, count: padLen)
        for i in 0..<data.count { buf[1 + i] = data[i] }
        var words: [UInt32] = []
        words.reserveCapacity(padLen / 4 + 1)
        for i in 0..<(padLen / 4) { words.append(readLE(buf, i * 4)) }
        if words.count % 2 != 0 { words.append(0) }

        for i in 0..<words.count {
            let wd = words[i]
            var tm = wd &* (i % 2 == 0 ? keyA : keyB)
            var of = rol16(wd) &* (i % 2 == 0 ? 0xEF0569FB : 0xC31713DB)
            if i == 0 {
                tm = tm &+ (0xF2F90B1A &* facA)
                of = of &+ 0x0B1A0000
            }
            terms.append(tm)
            offs.append(of)
        }

        var swapAcc: UInt32 = 0
        var swapLast: UInt32 = 0
        var st: UInt32 = 0
        var acc: UInt32 = 0
        var i = 0
        while i < terms.count {
            let x = terms[i]
            let y = terms[i + 1]
            var t = rol16(offs[i] &+ x)
            var q = t &* 0x76F50F34
            swapAcc = swapAcc &+ (rol16(q) &* 0xC3EFEA97 &+ q)

            t = rol16(offs[i + 1] &+ y)
            q = t &* 0x1881CE3C
            swapLast = rol16(q) &* 0x35BD1EC9 &+ q
            swapAcc = swapAcc &+ swapLast

            st = st &* keyA &+ x
            st = rol16(st) &* 0xCF98B111
            st = rol16(st) &* 0x87085B9F
            st = rol16(st) &* 0x12CEB96D
            st = rol16(st) &* 0x257E1D83
            acc = acc &+ st

            t = st &* keyB &+ y
            t = rol16(t) &* 0xA27416F5
            t = rol16(t) &* 0xD38396FF
            st = rol16(rol16(t) &* 0x7C932B89) &* 0xBFA49F69
            acc = acc &+ st
            i += 2
        }
        return (swapLast ^ st, swapAcc ^ acc)
    }

    private static func toHexUpper(_ bytes: [UInt8]) -> String {
        let chars: [Character] = Array("0123456789ABCDEF")
        var s = ""
        s.reserveCapacity(bytes.count * 2)
        for b in bytes {
            s.append(chars[Int(b >> 4)])
            s.append(chars[Int(b & 0x0F)])
        }
        return s
    }

    func generateSecMsGecV2(unixSecondsOverride: Double? = nil) -> String {
        let skew: Double
        skewLock.lock()
        skew = clockSkewSeconds
        skewLock.unlock()

        let unix = unixSecondsOverride ?? (Date().timeIntervalSince1970 + skew)
        var secs = Int64(floor(unix)) + winEpochSec
        secs -= secs % 300
        let raw = "\(secs)0000000\(trustedClientToken)"
        let data = Array(raw.utf8)
        let digest = Self.tokenSha256Digest(data)
        let (lo, hi) = Self.cs64Digest(data, digest)
        let csBytes: [UInt8] = [
            UInt8(lo & 0xFF), UInt8((lo >> 8) & 0xFF), UInt8((lo >> 16) & 0xFF), UInt8((lo >> 24) & 0xFF),
            UInt8(hi & 0xFF), UInt8((hi >> 8) & 0xFF), UInt8((hi >> 16) & 0xFF), UInt8((hi >> 24) & 0xFF)
        ]
        return "\(Self.toHexUpper(csBytes))-\(Self.toHexUpper(digest))"
    }

    private static func jsUtcTimestamp() -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "EEE MMM dd yyyy HH:mm:ss"
        return "\(df.string(from: Date())) GMT+0000 (Coordinated Universal Time)"
    }

    private static func escapeXml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private func syncClockFromMicrosoft() async {
        guard let url = URL(string: "https://speech.platform.bing.com/") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        if let (_, resp) = try? await session.data(for: req),
           let http = resp as? HTTPURLResponse,
           let dateStr = http.value(forHTTPHeaderField: "Date") {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            if let serverDate = df.date(from: dateStr) {
                let diff = serverDate.timeIntervalSince1970 - Date().timeIntervalSince1970
                skewLock.lock()
                clockSkewSeconds = diff
                skewLock.unlock()
            }
        }
    }

    func synthesize(text: String, voice: String = "fr-FR-HenriNeural", rate: Float = 1.0) async -> Data? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let clean = String(trimmed.prefix(360))
        let safeVoice = voice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "fr-FR-HenriNeural" : voice.trimmingCharacters(in: .whitespacesAndNewlines)
        let clampedRate = min(max(rate, 0.5), 2.0)
        let pct = Int(((clampedRate - 1.0) * 100.0).rounded())
        let rateStr = pct >= 0 ? "+\(pct)%" : "\(pct)%"

        for attempt in 0...1 {
            let connId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            let gec = generateSecMsGecV2()
            guard let url = URL(string: "\(wssBase)&ConnectionId=\(connId)&Sec-MS-GEC=\(gec)&Sec-MS-GEC-Version=\(secMsGecVersion)") else {
                return nil
            }
            let muid = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
            var req = URLRequest(url: url)
            req.timeoutInterval = 10
            req.setValue("no-cache", forHTTPHeaderField: "Pragma")
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            req.setValue("chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold", forHTTPHeaderField: "Origin")
            req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/\(chromiumMajorVersion).0.0.0 Safari/537.36 Edg/\(chromiumMajorVersion).0.0.0", forHTTPHeaderField: "User-Agent")
            req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
            req.setValue("muid=\(muid);", forHTTPHeaderField: "Cookie")

            let task = session.webSocketTask(with: req)
            task.resume()

            let ts = Self.jsUtcTimestamp()
            let cfgMsg =
                "X-Timestamp:\(ts)\r\n" +
                "Content-Type:application/json; charset=utf-8\r\n" +
                "Path:speech.config\r\n\r\n" +
                "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"false\"},\"outputFormat\":\"audio-24khz-48kbitrate-mono-mp3\"}}}}\r\n"
            let reqId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            let ssml =
                "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='fr-FR'>" +
                "<voice name='\(Self.escapeXml(safeVoice))'>" +
                "<prosody pitch='+0Hz' rate='\(rateStr)' volume='+0%'>\(Self.escapeXml(clean))</prosody>" +
                "</voice></speak>"
            let ssmlMsg =
                "X-RequestId:\(reqId)\r\n" +
                "Content-Type:application/ssml+xml\r\n" +
                "X-Timestamp:\(ts)Z\r\n" +
                "Path:ssml\r\n\r\n" +
                ssml

            do {
                try await task.send(.string(cfgMsg))
                try await task.send(.string(ssmlMsg))
                var mp3 = Data()
                mp3.reserveCapacity(16384)
                while true {
                    let msg = try await task.receive()
                    switch msg {
                    case .string(let s):
                        if s.localizedCaseInsensitiveContains("Path:turn.end") {
                            task.cancel(with: .normalClosure, reason: nil)
                            return mp3.count >= 128 ? mp3 : nil
                        }
                    case .data(let raw):
                        if raw.count >= 2 {
                            let hdrLen = (Int(raw[raw.startIndex]) << 8) | Int(raw[raw.startIndex + 1])
                            if hdrLen + 2 <= raw.count {
                                let hdrData = raw.subdata(in: (raw.startIndex + 2)..<(raw.startIndex + 2 + hdrLen))
                                if let hdrStr = String(data: hdrData, encoding: .ascii),
                                   hdrStr.localizedCaseInsensitiveContains("Path:audio") {
                                    let payloadStart = raw.startIndex + 2 + hdrLen
                                    if payloadStart < raw.endIndex {
                                        mp3.append(raw[payloadStart..<raw.endIndex])
                                    }
                                }
                            }
                        }
                    @unknown default:
                        break
                    }
                }
            } catch {
                task.cancel(with: .goingAway, reason: nil)
                if attempt == 0 {
                    await syncClockFromMicrosoft()
                    continue
                }
                return nil
            }
        }
        return nil
    }
}
