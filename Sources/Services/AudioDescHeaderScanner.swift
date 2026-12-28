import Foundation

struct AudioDescHeaderMatch: Sendable {
    let streamIndex: Int
    let audioIndex: Int
    let label: String
}

/// Scanner natif direct d'Audiodescription FR directement sur les flux AllDebrid (Range: bytes=0-262143).
/// Parse Matroska/EBML (TrackEntry: Language, Name, FlagVisualImpaired) et MP4 (moov/trak) localement (0 serveur cloud, illimité).
actor AudioDescHeaderScanner {
    static let shared = AudioDescHeaderScanner()

    private var positiveCache: [String: (Int, String)] = [:]
    private var negativeCache: [String: Date] = [:]

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 8
        return URLSession(configuration: cfg)
    }()

    private static let adRegex = try? NSRegularExpression(
        pattern: "(?:\\baudiodesc\\w*|\\baudio[\\s._-]*desc\\w*|\\bdescription[\\s._-]*audio|\\bvisual[\\s._-]*impair\\w*|\\bmalvoyant\\w*|\\bnon[\\s._-]*voyant\\w*|\\bdvs\\b|\\bvf[\\s._-]*ad\\b|\\bfrench[\\s._-]*ad\\b|\\bfr[\\s._-]*ad\\b|\\bad[\\s._-]*(?:fr|vf|vff|fre|fra)\\b|\\(ad\\)|\\[ad\\]|\\b-\\s*ad\\b|\\bad\\s*-)",
        options: [.caseInsensitive]
    )

    private static let frRegex = try? NSRegularExpression(
        pattern: "(?:\\bfr\\b|\\bfre\\b|\\bfra\\b|\\bfrench\\b|\\bfran[cç]ais\\b|\\bvf\\b|\\bvff\\b|\\bvfi\\b|\\bvfb\\b|\\btruefrench\\b|\\bquebec\\b|\\bvq\\b)",
        options: [.caseInsensitive]
    )

    private static func matches(_ regex: NSRegularExpression?, _ text: String) -> Bool {
        guard let regex, !text.isEmpty else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    func prewarmFrenchAudioDesc(urls: [String]) async {
        let targets = Array(urls.prefix(10))
        guard !targets.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            for u in targets {
                group.addTask {
                    _ = await self.probeSingleUrl(u)
                }
            }
        }
    }

    func findFrenchAudioDesc(urls: [String]) async -> AudioDescHeaderMatch? {
        let list = Array(urls.prefix(14))
        guard !list.isEmpty else { return nil }
        for (i, u) in list.enumerated() {
            if let hit = positiveCache[u] {
                return AudioDescHeaderMatch(streamIndex: i, audioIndex: hit.0, label: hit.1)
            }
        }

        return await withTaskGroup(of: AudioDescHeaderMatch?.self) { group in
            for (idx, u) in list.enumerated() {
                group.addTask {
                    if let hit = await self.probeSingleUrl(u) {
                        return AudioDescHeaderMatch(streamIndex: idx, audioIndex: hit.0, label: hit.1)
                    }
                    return nil
                }
            }
            var best: AudioDescHeaderMatch? = nil
            for await res in group {
                if let r = res {
                    if best == nil || r.streamIndex < best!.streamIndex {
                        best = r
                    }
                    if r.streamIndex == 0 {
                        group.cancelAll()
                        return r
                    }
                }
            }
            return best
        }
    }

    private func probeSingleUrl(_ urlStr: String) async -> (Int, String)? {
        if let hit = positiveCache[urlStr] { return hit }
        if let negAt = negativeCache[urlStr], Date().timeIntervalSince(negAt) < 600 { return nil }
        guard let url = URL(string: urlStr) else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=0-262143", forHTTPHeaderField: "Range")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              data.count >= 64 else {
            return nil
        }

        let bytes = [UInt8](data)
        let match: (Int, String)?
        if bytes[0] == 0x1A && bytes[1] == 0x45 && bytes[2] == 0xDF && bytes[3] == 0xA3 {
            match = Self.scanEbmlTracksForFrenchAd(bytes)
        } else {
            match = Self.scanMp4TracksForFrenchAd(bytes)
        }

        if let m = match {
            positiveCache[urlStr] = m
        } else {
            negativeCache[urlStr] = Date()
        }
        return match
    }

    private static func readEbmlId(_ buf: [UInt8], _ pos: inout Int, _ end: Int) -> UInt32? {
        guard pos < end else { return nil }
        let first = buf[pos]
        var len = 0
        var mask: UInt8 = 0x80
        while mask > 0 && len < 4 {
            len += 1
            if (first & mask) != 0 { break }
            mask >>= 1
        }
        guard len > 0 && pos + len <= end else { return nil }
        var v: UInt32 = 0
        for i in 0..<len { v = (v << 8) | UInt32(buf[pos + i]) }
        pos += len
        return v
    }

    private static func readEbmlSize(_ buf: [UInt8], _ pos: inout Int, _ end: Int) -> Int64? {
        guard pos < end else { return nil }
        let first = buf[pos]
        var len = 0
        var mask: UInt8 = 0x80
        while mask > 0 && len < 8 {
            len += 1
            if (first & mask) != 0 { break }
            mask >>= 1
        }
        guard len > 0 && pos + len <= end else { return nil }
        var v = Int64(first & (mask &- 1))
        for i in 1..<len { v = (v << 8) | Int64(buf[pos + i]) }
        pos += len
        return v
    }

    private static func scanEbmlTracksForFrenchAd(_ data: [UInt8]) -> (Int, String)? {
        var tracksPos = -1
        if data.count > 4 {
            for i in 0..<(data.count - 4) {
                if data[i] == 0x16 && data[i + 1] == 0x54 && data[i + 2] == 0xAE && data[i + 3] == 0x6B {
                    tracksPos = i + 4
                    break
                }
            }
        }
        guard tracksPos >= 0 else { return nil }
        var p = tracksPos
        guard let tracksSize = readEbmlSize(data, &p, data.count), tracksSize >= 0 else { return nil }
        let tracksEnd = min(data.count, p + Int(min(tracksSize, Int64(data.count))))

        var audioIdx = 0
        while p < tracksEnd {
            guard let id = readEbmlId(data, &p, tracksEnd),
                  let sz = readEbmlSize(data, &p, tracksEnd),
                  sz >= 0 else { break }
            let childEnd = min(tracksEnd, p + Int(min(sz, Int64(tracksEnd))))
            if id == 0xAE { // TrackEntry
                var trackType = 0
                var lang = ""
                var name = ""
                var visualImpaired = false
                var tp = p
                while tp < childEnd {
                    guard let cid = readEbmlId(data, &tp, childEnd),
                          let csz = readEbmlSize(data, &tp, childEnd),
                          csz >= 0 else { break }
                    let valEnd = min(childEnd, tp + Int(min(csz, Int64(childEnd))))
                    let valLen = valEnd - tp
                    if cid == 0x83 && valLen >= 1 && valLen <= 4 {
                        var v = 0
                        for k in tp..<valEnd { v = (v << 8) | Int(data[k]) }
                        trackType = v
                    } else if (cid == 0x22B59C || cid == 0x22B59D) && valLen > 0 && valLen < 64 {
                        if let s = String(bytes: data[tp..<valEnd], encoding: .utf8)?
                            .trimmingCharacters(in: CharacterSet(charactersIn: "\0 ")), !s.isEmpty {
                            lang = s
                        }
                    } else if cid == 0x536E && valLen > 0 && valLen < 256 {
                        if let s = String(bytes: data[tp..<valEnd], encoding: .utf8)?
                            .trimmingCharacters(in: CharacterSet(charactersIn: "\0 ")) {
                            name = s
                        }
                    } else if cid == 0x55AD {
                        for k in tp..<valEnd where data[k] != 0 { visualImpaired = true }
                    }
                    tp = valEnd
                }
                if trackType == 2 {
                    let meta = "\(lang) \(name)"
                    let isFr = matches(frRegex, meta)
                    let isAd = visualImpaired || matches(adRegex, name)
                    if isFr && isAd {
                        let lbl = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Français (AD)" : name
                        return (audioIdx, lbl)
                    }
                    audioIdx += 1
                }
            }
            p = childEnd
        }
        return nil
    }

    private static func scanMp4TracksForFrenchAd(_ data: [UInt8]) -> (Int, String)? {
        guard let ascii = String(bytes: data, encoding: .isoLatin1) else { return nil }
        var searchStart = ascii.startIndex
        var audioIdx = 0
        while let r = ascii.range(of: "trak", range: searchStart..<ascii.endIndex) {
            let nextSearch = r.upperBound
            let endIdx: String.Index
            if let nr = ascii.range(of: "trak", range: nextSearch..<ascii.endIndex) {
                endIdx = nr.lowerBound
            } else {
                endIdx = ascii.index(r.lowerBound, offsetBy: 8192, limitedBy: ascii.endIndex) ?? ascii.endIndex
            }
            let chunk = String(ascii[r.lowerBound..<endIdx])
            if chunk.contains("soun") {
                let isAd = matches(adRegex, chunk) || chunk.localizedCaseInsensitiveContains("describes-video")
                let isFr = matches(frRegex, chunk)
                if isAd && isFr { return (audioIdx, "Français (AD)") }
                audioIdx += 1
            }
            searchStart = nextSearch
        }
        return nil
    }
}
