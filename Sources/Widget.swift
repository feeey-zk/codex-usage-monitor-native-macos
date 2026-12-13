import SwiftUI

struct Widget: View {
    static func size(horizontal: Bool) -> NSSize {
        horizontal ? NSSize(width: 330, height: 100) : NSSize(width: 180, height: 180)
    }

    @ObservedObject var monitor: Monitor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    private var colors: GlassPalette { GlassPalette(dark: scheme == .dark) }
    private var outline: RoundedRectangle {
        RoundedRectangle(cornerRadius: monitor.useGlass ? 25 : 28, style: .continuous)
    }

    // The desktop appearance is a single opaque surface with transparent corners.
    // Keep all backdrop sampling, highlights and glass edging in the optional style.
    @ViewBuilder private var surface: some View {
        if monitor.useGlass {
            ZStack {
                colors.wash.opacity(solid ? 1 : (colors.dark ? 0.46 : 0.38))
                LinearGradient(colors: [.white.opacity(0.13), .clear, .clear, .white.opacity(0.036)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(outline)
            .glassEffect(.regular, in: outline)
            .overlay {
                outline.strokeBorder(LinearGradient(colors: [.white.opacity(0.36), .white.opacity(0.02), .white.opacity(0.16)],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
            }
        } else {
            outline.fill(colors.dark ? Color(red: 0.11, green: 0.11, blue: 0.12) : Color.white)
        }
    }

    var body: some View {
        let size = Self.size(horizontal: monitor.horizontal)
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 0), count: monitor.horizontal ? 4 : 2)
        LazyVGrid(columns: columns, spacing: 8) {
            quota
            throughput
            TimelineView(.periodic(from: .now, by: 1)) { context in
                countdown(at: context.date)
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                card(at: context.date)
            }
        }
        .padding(.horizontal, monitor.horizontal ? 9 : 11)
        .frame(width: size.width, height: size.height)
        .background { surface.allowsHitTesting(false) }
        .contentShape(outline)
        .gesture(WindowDragGesture())
    }

    private var quota: some View {
        let window = monitor.window
        let remaining = window?.expired(at: .now) == true ? nil : window?.remaining
        let value = remaining.map { "\($0)%" } ?? "—"
        let detail = ["Codex " + (window?.name ?? "额度") + "剩余 " + value, monitor.updateDescription,
                      "右键查看详情与外观"].filter { !$0.isEmpty }.joined(separator: "\n")
        return BatteryCell(glyph: .symbol("terminal.fill"), value: value,
                           progress: remaining.map { Double($0) / 100 },
                           description: detail, colors: colors,
                           caution: (remaining ?? 100) <= 10, stale: monitor.failure != nil)
    }

    private var throughput: some View {
        let sample = monitor.sample
        let total = sample?.buckets.reduce(0, +) ?? 0
        let peak = monitor.peakTokens
        let valid = sample?.accessible == true
        let text = valid ? monitor.rate + " tok/s" : "—"
        let detail = valid
            ? "本机近 60 秒平均输出 " + text + "\n圆环相对于本次运行峰值 " + String(format: "%.1f tok/s", Double(peak) / 60)
            : "暂无本机 Codex 用量数据"
        return BatteryCell(glyph: .symbol("waveform"), value: text,
                           progress: valid ? RingScale.fraction(Double(total), of: Double(peak)) : nil,
                           description: detail, colors: colors)
    }

    private func countdown(at now: Date) -> some View {
        let window = monitor.window
        let end = window?.end
        let text = end == nil ? "—" : DisplayText.countdown(end, now).replacingOccurrences(of: "天 ", with: "天")
        let detail = end.map { "额度重置倒计时 " + text + "\n" + DisplayText.format($0, "yyyy年M月d日 HH:mm:ss") + " 重置" } ?? "暂无重置时间"
        return BatteryCell(glyph: .symbol("timer"), value: text, progress: RingScale.timeLeft(window, now: now),
                           description: detail, colors: colors)
    }

    private func card(at now: Date) -> some View {
        let snapshot = monitor.snapshot
        let cards = snapshot?.available(at: now) ?? []
        let next = cards.first
        let count = snapshot?.cardCount(at: now)
        let text = next?.expiry.map { DisplayText.format($0, "MM/dd HH:mm") } ?? (count == 0 ? "暂无卡" : "—")
        var lines = [count.map { "可用重置卡 \($0) 张" } ?? "暂无重置卡数据"]
        for (i, card) in cards.enumerated() {
            let start = card.granted.map { DisplayText.format($0, "yyyy/MM/dd HH:mm") } ?? "未知"
            let end = card.expiry.map { DisplayText.format($0, "yyyy/MM/dd HH:mm") } ?? "未知"
            lines.append("第 \(i + 1) 张　发放 \(start)　到期 \(end)")
        }
        if let count, count > cards.count { lines.append("其余 \(count - cards.count) 张未提供日期") }
        return BatteryCell(glyph: .tickets(count), value: text, progress: RingScale.validity(next, now: now),
                           description: lines.joined(separator: "\n"), colors: colors, caution: next?.urgent(at: now) == true)
    }
}
