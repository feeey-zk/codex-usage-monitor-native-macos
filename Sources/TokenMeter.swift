import Foundation

struct TokenSample {
    /// Oldest to newest. Each entry counts output tokens in a two-second interval.
    let buckets: [Int]
    let accessible: Bool
    let lastEvent: Date?
}

/// Call on a single background queue. No transcript text is retained between polls.
final class TokenMeter {
    private struct File {
        let url: URL
        let id: UInt64
        let size: Int
        let modified: Date
    }

    private struct Cursor {
        var file: File
        var offset = 0
        var observedSize = -1
        var total: Int?
        var lastEvent: Date?
        var recent: [(date: Date, count: Int)] = []
    }

    private struct Event: Decodable {
        let type: String
        let timestamp: String
        let payload: Payload
        struct Payload: Decodable {
            let type: String
            let info: Info?
        }
        struct Info: Decodable {
            let total_token_usage: Usage?
            let last_token_usage: Usage?
        }
        struct Usage: Decodable { let output_tokens: Int }
    }

    private let root: URL
    private var cursors: [URL: Cursor] = [:]
    private let decoder = JSONDecoder()
    private let seconds = ISO8601DateFormatter()
    private let fractional = ISO8601DateFormatter()
    private let marker = Data("\"token_count\"".utf8)
    private let readLimit = 2 * 1024 * 1024

    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")) {
        self.root = root
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func poll(now: Date) -> TokenSample {
        var buckets = Array(repeating: 0, count: 30)
        let manager = FileManager.default
        var directory: ObjCBool = false
        guard manager.fileExists(atPath: root.path, isDirectory: &directory), directory.boolValue,
              manager.isReadableFile(atPath: root.path),
              let entries = manager.enumerator(at: root, includingPropertiesForKeys: [],
                                               options: [.skipsHiddenFiles]) else {
            return TokenSample(buckets: buckets, accessible: false, lastEvent: nil)
        }

        // A resumed conversation keeps its original YYYY/MM/DD directory.
        var files: [File] = []
        for case let url as URL in entries where url.pathExtension == "jsonl" {
            guard let attributes = try? manager.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let inode = attributes[.systemFileNumber] as? NSNumber,
                  let size = attributes[.size] as? NSNumber,
                  let modified = attributes[.modificationDate] as? Date else { continue }
            files.append(File(url: url, id: inode.uint64Value, size: size.intValue, modified: modified))
        }

        var latest: Date?
        var active: [URL: Cursor] = [:]
        var accessible = files.isEmpty
        // Limit I/O for a cold start or a large import. Look back for a stale
        // timestamp only until we find one. Unchanged files need no content read.
        for file in files.sorted(by: { $0.modified > $1.modified }).prefix(16) {
            if now.timeIntervalSince(file.modified) > 60, latest != nil { break }
            var cursor = cursors[file.url] ?? Cursor(file: file)
            if cursor.file.id != file.id || file.size < cursor.file.size ||
                (file.size == cursor.file.size && cursor.file.modified != file.modified) {
                cursor = Cursor(file: file)
            }
            if cursor.offset < file.size, cursor.observedSize != file.size {
                do { try read(file, into: &cursor, now: now) }
                catch { continue }
            }
            cursor.observedSize = file.size
            cursor.file = file
            cursor.recent.removeAll { now.timeIntervalSince($0.date) >= 60 }
            active[file.url] = cursor
            accessible = true
            if let date = cursor.lastEvent { latest = max(date, latest ?? date) }
            for event in cursor.recent {
                let age = now.timeIntervalSince(event.date)
                guard age >= 0, age < 60 else { continue }
                buckets[29 - Int(age / 2)] += event.count
            }
        }
        cursors = active
        return TokenSample(buckets: buckets, accessible: accessible, lastEvent: latest)
    }

    private func read(_ file: File, into cursor: inout Cursor, now: Date) throws {
        let handle = try FileHandle(forReadingFrom: file.url)
        defer { try? handle.close() }
        // Include the byte preceding a truncated tail to detect a line boundary.
        let start = max(cursor.offset, file.size - readLimit - 1)
        try handle.seek(toOffset: UInt64(start))
        guard let bytes = try handle.read(upToCount: file.size - start) else { return }
        var lower = bytes.startIndex
        if start > cursor.offset {
            cursor.total = nil
            guard let first = bytes.firstIndex(of: 10) else { return }
            lower = first + 1
        }
        // Re-read the unfinished line on the next append, never store its contents.
        while let end = bytes[lower...].firstIndex(of: 10) {
            let line = bytes[lower..<end]
            lower = end + 1
            guard line.count <= 65_536, line.range(of: marker) != nil,
                  let event = try? decoder.decode(Event.self, from: line),
                  event.type == "event_msg", event.payload.type == "token_count",
                  let info = event.payload.info,
                  let date = fractional.date(from: event.timestamp) ?? seconds.date(from: event.timestamp),
                  date.timeIntervalSince(now) <= 2 else { continue }
            let total = info.total_token_usage?.output_tokens
            let count: Int
            if let total, total >= 0, let previous = cursor.total, total >= previous {
                count = total - previous
            } else {
                // First record, fork or counter reset. Never count the full history.
                count = info.last_token_usage?.output_tokens ?? 0
            }
            if let total, total >= 0 { cursor.total = total }
            guard count > 0, count <= 100_000_000 else { continue }
            cursor.lastEvent = max(cursor.lastEvent ?? date, date)
            if now.timeIntervalSince(date) < 60 { cursor.recent.append((date, count)) }
        }
        cursor.offset = start + lower
    }
}
