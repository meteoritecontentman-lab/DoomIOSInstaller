import Foundation

final class DownloadManager {
    struct Result {
        let fileURL: URL
        let totalBytes: Int64
    }

    enum DownloadError: LocalizedError {
        case invalidURL
        case httpStatus(Int)
        case noSupportForRanges
        case missingContentLength
        case chunkFailed(String)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "The download URL is invalid."
            case .httpStatus(let code): return "Download server returned HTTP \(code)."
            case .noSupportForRanges: return "Server does not support range downloads; retry with fewer chunks."
            case .missingContentLength: return "Server did not provide file size."
            case .chunkFailed(let msg): return "A download chunk failed: \(msg)"
            case .cancelled: return "Download cancelled."
            }
        }
    }

    private let session: URLSession
    private var isCancelled = false

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 600
        cfg.httpMaximumConnectionsPerHost = 16
        cfg.waitsForConnectivity = true
        self.session = URLSession(configuration: cfg)
    }

    func cancel() { isCancelled = true }

    func download(urlString: String, chunkCount: Int, progress: @escaping (DownloadProgress) -> Void) async throws -> Result {
        isCancelled = false
        guard let url = URL(string: urlString), url.scheme?.hasPrefix("http") == true else {
            throw DownloadError.invalidURL
        }

        let (totalBytes, rangesSupported) = try await probe(url: url)
        let safeChunks = rangesSupported ? max(1, min(chunkCount, 16)) : 1
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("doom-ios-installer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let partDir = tempDir.appendingPathComponent("parts", isDirectory: true)
        try FileManager.default.createDirectory(at: partDir, withIntermediateDirectories: true)

        let ranges = Self.makeRanges(totalBytes: totalBytes, chunks: safeChunks)
        let progressState = ProgressState(totalBytes: totalBytes)
        let start = Date()

        try await withThrowingTaskGroup(of: Void.self) { group in
            var active = 0
            for (index, range) in ranges.enumerated() {
                if isCancelled { throw DownloadError.cancelled }
                let partURL = partDir.appendingPathComponent("part-\(index).bin")
                active += 1
                progressState.setActive(active)
                group.addTask { [session] in
                    try await Self.downloadChunk(session: session, url: url, range: range, to: partURL, rangesSupported: rangesSupported) { delta in
                        let snapshot = progressState.add(delta: delta, start: start)
                        progress(snapshot)
                    }
                }
            }
            do {
                while try await group.next() != nil {
                    active -= 1
                    progressState.setActive(max(0, active))
                    if isCancelled { group.cancelAll(); throw DownloadError.cancelled }
                }
            } catch {
                group.cancelAll()
                throw error
            }
        }

        let finalURL = tempDir.appendingPathComponent(suggestedFilename(from: url))
        try Self.merge(parts: ranges.indices.map { partDir.appendingPathComponent("part-\($0).bin") }, into: finalURL)

        // Cleanup parts but keep merged file.
        try? FileManager.default.removeItem(at: partDir)

        let snapshot = progressState.snapshot(start: start)
        progress(snapshot)
        return Result(fileURL: finalURL, totalBytes: totalBytes)
    }

    private func probe(url: URL) async throws -> (Int64, Bool) {
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (_, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw DownloadError.missingContentLength }
        if http.statusCode >= 400 { throw DownloadError.httpStatus(http.statusCode) }

        let rangesSupported = http.statusCode == 206 || ((http.value(forHTTPHeaderField: "Accept-Ranges") ?? "").lowercased().contains("bytes"))
        if let len = parseContentLength(http: http) { return (len, rangesSupported) }

        // Fallback: GET first byte to learn total.
        var getReq = URLRequest(url: url)
        getReq.httpMethod = "GET"
        getReq.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (_, getResp) = try await session.data(for: getReq)
        guard let getHttp = getResp as? HTTPURLResponse else { throw DownloadError.missingContentLength }
        if getHttp.statusCode >= 400 { throw DownloadError.httpStatus(getHttp.statusCode) }
        guard let len = parseContentLength(http: getHttp) else { throw DownloadError.missingContentLength }
        let supported = getHttp.statusCode == 206 || rangesSupported
        return (len, supported)
    }

    private func parseContentLength(http: HTTPURLResponse) -> Int64? {
        if let cr = http.value(forHTTPHeaderField: "Content-Range") {
            // bytes 0-0/12345
            if let slash = cr.split(separator: "/").last, let total = Int64(slash) { return total }
        }
        let len = http.expectedContentLength
        return len > 0 ? len : nil
    }

    private static func makeRanges(totalBytes: Int64, chunks: Int) -> [ClosedRange<Int64>] {
        guard totalBytes > 0 else { return [0...0] }
        let chunkSize = max(1, totalBytes / Int64(chunks))
        var ranges: [ClosedRange<Int64>] = []
        var start: Int64 = 0
        for i in 0..<chunks {
            let end = (i == chunks - 1) ? (totalBytes - 1) : min(totalBytes - 1, start + chunkSize - 1)
            ranges.append(start...end)
            start = end + 1
            if start >= totalBytes { break }
        }
        return ranges
    }

    private static func downloadChunk(session: URLSession, url: URL, range: ClosedRange<Int64>, to fileURL: URL, rangesSupported: Bool, onDelta: @escaping (Int64) -> Void) async throws {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        if rangesSupported {
            req.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
        }
        let (bytes, resp) = try await session.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else { throw DownloadError.chunkFailed("No HTTP response") }
        if rangesSupported {
            guard http.statusCode == 206 else { throw DownloadError.noSupportForRanges }
        } else {
            guard (200..<300).contains(http.statusCode) else { throw DownloadError.httpStatus(http.statusCode) }
        }

        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        var buffer = Data()
        buffer.reserveCapacity(64 * 1024)
        var pending: Int64 = 0
        for try await byte in bytes {
            try Task.checkCancellation()
            buffer.append(byte)
            if buffer.count >= 64 * 1024 {
                try handle.write(contentsOf: buffer)
                pending += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if pending >= 128 * 1024 {
                    onDelta(pending)
                    pending = 0
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            pending += Int64(buffer.count)
        }
        if pending > 0 { onDelta(pending) }
    }

    private static func merge(parts: [URL], into dest: URL) throws {
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let out = try FileHandle(forWritingTo: dest)
        defer { try? out.close() }
        for part in parts {
            let input = try FileHandle(forReadingFrom: part)
            defer { try? input.close() }
            while true {
                let data = try input.read(upToCount: 1024 * 1024) ?? Data()
                if data.isEmpty { break }
                try out.write(contentsOf: data)
            }
        }
    }

    private func suggestedFilename(from url: URL) -> String {
        let name = url.lastPathComponent
        if name.isEmpty || name == "/" { return "doom.ipa" }
        return name
    }
}

private final class ProgressState {
    private let lock = NSLock()
    private var bytes: Int64 = 0
    private let total: Int64
    private var active: Int = 0

    init(totalBytes: Int64) { self.total = totalBytes }

    func add(delta: Int64, start: Date) -> DownloadProgress {
        lock.lock(); bytes += delta; let snap = makeSnapshot(start: start); lock.unlock(); return snap
    }
    func setActive(_ n: Int) { lock.lock(); active = n; lock.unlock() }
    func snapshot(start: Date) -> DownloadProgress { lock.lock(); let s = makeSnapshot(start: start); lock.unlock(); return s }
    private func makeSnapshot(start: Date) -> DownloadProgress {
        let elapsed = max(0.001, Date().timeIntervalSince(start))
        return DownloadProgress(bytesReceived: bytes, totalBytes: total, bytesPerSecond: Double(bytes) / elapsed, activeChunks: active)
    }
}
