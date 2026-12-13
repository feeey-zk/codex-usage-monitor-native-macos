import Foundation

// Compile this file with Sources/TokenMeter.swift, separately from the app.
@main
enum TokenMeterTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("meter-" + UUID().uuidString)
        let meter = TokenMeter(root: root)
        let now = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func event(_ offset: Double, _ total: Int, _ last: Int, wholeSeconds: Bool = false) -> String {
            let timestamp = (wholeSeconds ? ISO8601DateFormatter() : iso).string(from: now.addingTimeInterval(offset))
            return """
            {"timestamp":"\(timestamp)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":99999,"output_tokens":\(total)},"last_token_usage":{"output_tokens":\(last),"reasoning_output_tokens":12}}}}

            """
        }
        func append(_ string: String, to file: URL) throws {
            let writer = try FileHandle(forWritingTo: file)
            defer { try? writer.close() }
            try writer.seekToEnd()
            try writer.write(contentsOf: Data(string.utf8))
        }
        func sample(_ offset: Double = 0) -> TokenSample {
            meter.poll(now: now.addingTimeInterval(offset))
        }
        precondition(!sample().accessible)
        let old = root.appendingPathComponent("2024/01/01")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        precondition(sample().accessible && sample().lastEvent == nil)
        let a = old.appendingPathComponent("a.jsonl")
        let b = root.appendingPathComponent("b.jsonl")
        let junk = String(repeating: "x", count: 2_200_000) + "\n"
        let ignored = "{broken token_count}\n{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":null}}\n"
        let content = junk + ignored + event(-59.5, 8050, 50) + event(-3, 8070, 20) + event(-2, 8070, 20)
        try Data(content.utf8).write(to: a)
        let first = sample()
        precondition(first.buckets.count == 30 && first.buckets[0] == 50 && first.buckets[28] == 20)
        precondition(first.buckets.reduce(0, +) == 70 && first.lastEvent == now.addingTimeInterval(-3))
        precondition(first.buckets == sample().buckets)
        try Data((event(-60, 200, 200) + event(-1, 218, 18, wholeSeconds: true)).utf8).write(to: b)
        let partial = event(0, 8081, 11)
        try append(String(partial.prefix(30)), to: a)
        precondition(sample().buckets.reduce(0, +) == 88)
        try append(String(partial.dropFirst(30)), to: a)
        precondition(sample().buckets[29] == 29 && sample().lastEvent == now)
        try append(event(1, 4, 4), to: b)
        precondition(sample(1).buckets.reduce(0, +) == 53)
        precondition(sample(2).buckets[28] == 29 && sample(2).buckets[29] == 4)
        // An atomic replacement resets both the byte offset and the cumulative baseline.
        try Data(event(2, 2500, 5).utf8).write(to: b, options: .atomic)
        precondition(sample(2).buckets.reduce(0, +) == 36)
        precondition(sample(62).buckets.reduce(0, +) == 0)
        print("TokenMeter tests passed")
    }
}
