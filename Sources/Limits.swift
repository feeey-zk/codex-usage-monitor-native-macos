import Foundation

struct LimitWindow: Decodable, Equatable {
    let usedPercent: Double?
    let windowDurationMins: Int?
    let resetsAt: TimeInterval?

    var remaining: Int? {
        usedPercent.map { Int(max(0, min(100, 100 - $0)).rounded()) }
    }
    var end: Date? { resetsAt.map { Date(timeIntervalSince1970: $0) } }
    func expired(at now: Date) -> Bool { end.map { now >= $0 } ?? false }
    var name: String {
        guard let m = windowDurationMins, m > 0 else { return "额度" }
        if m == 10080 { return "周额度" }
        if m == 1440 { return "日额度" }
        if m % 1440 == 0 { return "\(m / 1440) 天额度" }
        if m % 60 == 0 { return "\(m / 60) 小时额度" }
        return "\(m) 分钟额度"
    }
}

struct ResetCard: Decodable, Equatable {
    let status: String?
    let grantedAt: TimeInterval?
    let expiresAt: TimeInterval?
    var expiry: Date? { expiresAt.map { Date(timeIntervalSince1970: $0) } }
    var granted: Date? { grantedAt.map { Date(timeIntervalSince1970: $0) } }
    func usable(at now: Date) -> Bool {
        status == "available" && (expiry.map { now < $0 } ?? true)
    }
    func urgent(at now: Date) -> Bool {
        usable(at: now) && (expiry.map { $0.timeIntervalSince(now) < 86400 } ?? false)
    }
}

struct LimitSnapshot: Decodable {
    private struct Bucket: Decodable {
        let primary: LimitWindow?
        let secondary: LimitWindow?
    }
    private struct Cards: Decodable {
        let availableCount: Int?
        let credits: [ResetCard]?
    }
    private let rateLimitsByLimitId: [String: Bucket?]?
    private let rateLimits: Bucket?
    private let rateLimitResetCredits: Cards?

    var windows: [LimitWindow] {
        let bucket = (rateLimitsByLimitId?["codex"] ?? nil) ?? rateLimits
        return [bucket?.primary, bucket?.secondary].compactMap { $0 }
    }
    private var listed: [ResetCard] { rateLimitResetCredits?.credits ?? [] }
    func available(at now: Date) -> [ResetCard] {
        let sorted = listed.filter { $0.usable(at: now) }.sorted {
            ($0.expiry ?? .distantFuture) < ($1.expiry ?? .distantFuture)
        }
        return Array(sorted.prefix(cardCount(at: now) ?? sorted.count))
    }
    func cardCount(at now: Date) -> Int? {
        guard let count = rateLimitResetCredits?.availableCount else { return nil }
        // A still-cached response may span an expiry boundary.
        let expired = listed.filter { $0.status == "available" && !$0.usable(at: now) }.count
        let valid = listed.filter { $0.usable(at: now) }.count
        return min(max(0, count), max(valid, count - expired))
    }
    func nextChange(after now: Date) -> Date? {
        (windows.compactMap(\.end) + available(at: now).compactMap(\.expiry)).filter { $0 > now }.min()
    }
}

enum LimitFailure: Error {
    case missing, start, timeout, unavailable, incomplete
    var message: String {
        switch self {
        case .missing: return "未找到 Codex，请检查 ChatGPT 或 Codex 的安装位置。"
        case .start: return "无法启动 Codex 的本地服务。"
        case .timeout: return "额度查询超时，请检查网络后重试。"
        case .unavailable: return "额度暂不可用，请检查 Codex 登录状态或网络。"
        case .incomplete: return "Codex 没有返回可用的额度数据。"
        }
    }
}

enum LimitReader {
    static let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    static func executable() -> URL? {
        let suffixes = ["/codex-cli/CodexCLI.app/Contents/MacOS/codex", "/codex"]
        let apps = ["/Applications", home.path + "/Applications"].flatMap { base in
            ["ChatGPT", "Codex"].flatMap { app in
                suffixes.map { base + "/" + app + ".app/Contents/Resources" + $0 }
            }
        }
        let paths = apps + ["/opt/homebrew/bin/codex", "/usr/local/bin/codex", home.path + "/.local/bin/codex"]
        return paths.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    private struct Reply: Decodable {
        let id: Int?
        let result: LimitSnapshot?
    }

    // Only the bundled CLI talks to the account. Never open the credential store or save a reply.
    static func read() throws -> LimitSnapshot {
        guard let tool = executable() else { throw LimitFailure.missing }
        let child = Process(), input = Pipe(), output = Pipe()
        child.executableURL = tool
        child.arguments = ["app-server", "--stdio"]
        child.currentDirectoryURL = home
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        do { try child.run() } catch { throw LimitFailure.start }
        let done = DispatchSemaphore(value: 0)
        let deadline = DispatchTime.now() + .seconds(18)
        let timeout = DispatchWorkItem {
            if child.isRunning { child.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: deadline, execute: timeout)
        defer {
            try? input.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
            // The CLI normally exits on EOF. Limit a stalled helper to this single query.
            DispatchQueue.global(qos: .utility).async {
                child.waitUntilExit()
                done.signal()
            }
            if done.wait(timeout: .now() + 1) == .timedOut, child.isRunning { child.terminate() }
            timeout.cancel()
        }
        func send(_ message: String) throws {
            try input.fileHandleForWriting.write(contentsOf: Data((message + "\n").utf8))
        }
        try send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"codex_glass","title":"Codex Glass","version":"1.4"}}}"#)
        var pending = Data(), initialized = false
        let decoder = JSONDecoder()
        while DispatchTime.now() < deadline {
            let part = output.fileHandleForReading.availableData
            if part.isEmpty { break }
            pending.append(part)
            if pending.count > 4_194_304 { throw LimitFailure.incomplete }
            while let newline = pending.firstIndex(of: 10) {
                let line = Data(pending[..<newline])
                pending.removeSubrange(...newline)
                guard let reply = try? decoder.decode(Reply.self, from: line) else { continue }
                if reply.id == 1 && !initialized {
                    guard reply.result != nil else { throw LimitFailure.start }
                    initialized = true
                    try send(#"{"method":"initialized"}"#)
                    try send(#"{"id":2,"method":"account/rateLimits/read","params":null}"#)
                } else if reply.id == 2 {
                    guard let snapshot = reply.result else { throw LimitFailure.unavailable }
                    guard !snapshot.windows.isEmpty || snapshot.cardCount(at: Date()) != nil else {
                        throw LimitFailure.incomplete
                    }
                    return snapshot
                }
            }
        }
        throw DispatchTime.now() >= deadline ? LimitFailure.timeout : LimitFailure.unavailable
    }
}

enum DisplayText {
    static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
    static func countdown(_ date: Date?, _ now: Date) -> String {
        guard let date else { return "时间未知" }
        let seconds = Int(ceil(date.timeIntervalSince(now)))
        guard seconds > 0 else { return "待同步" }
        let days = seconds / 86400
        let rest = String(format: "%02d:%02d:%02d", seconds / 3600 % 24, seconds / 60 % 60, seconds % 60)
        return days == 0 ? rest : "\(days)天 " + rest
    }
}
