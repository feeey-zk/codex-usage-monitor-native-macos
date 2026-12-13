import SwiftUI

/// Percentages, time fractions and the local speed scale have distinct denominators.
enum RingScale {
    static func fraction(_ part: Double, of total: Double) -> Double? {
        guard total > 0, total.isFinite, part.isFinite else { return nil }
        return min(1, max(0, part / total))
    }

    static func timeLeft(_ window: LimitWindow?, now: Date) -> Double? {
        guard let end = window?.end, let minutes = window?.windowDurationMins else { return nil }
        return fraction(end.timeIntervalSince(now), of: Double(minutes) * 60)
    }

    static func validity(_ card: ResetCard?, now: Date) -> Double? {
        guard let start = card?.granted, let end = card?.expiry else { return nil }
        return fraction(end.timeIntervalSince(now), of: end.timeIntervalSince(start))
    }
}

struct GlassPalette {
    let dark: Bool
    var ink: Color { dark ? .white : Color(white: 0.075) }
    var track: Color { ink.opacity(dark ? 0.22 : 0.145) }
    var green: Color { dark ? Color(red: 0.25, green: 0.9, blue: 0.42) : Color(red: 0.15, green: 0.76, blue: 0.3) }
    var amber: Color { dark ? Color(red: 1, green: 0.69, blue: 0.16) : Color(red: 1, green: 0.55, blue: 0) }
    var warning: Color { dark ? Color(red: 1, green: 0.77, blue: 0.41) : Color(red: 0.64, green: 0.28, blue: 0.015) }
    var wash: Color { dark ? Color(red: 0.045, green: 0.065, blue: 0.09) : Color(red: 0.97, green: 0.985, blue: 1) }
}

// Filled ticket with side notches and a clear centre for a readable card count.
private struct PassGlyph: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(roundedRect: r, cornerRadius: 3.2, style: .continuous)
        for x in [r.minX, r.maxX] {
            p.addEllipse(in: CGRect(x: x - 2.6, y: r.midY - 2.6, width: 5.2, height: 5.2))
        }
        return p
    }
}

enum MeterGlyph {
    case symbol(String)
    case tickets(Int?)
}

struct BatteryCell: View {
    let glyph: MeterGlyph
    let value: String
    let progress: Double?
    let description: String
    let colors: GlassPalette
    var caution = false
    var stale = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var icon: some View {
        Group {
            switch glyph {
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: name == "terminal.fill" ? 20 : 22, weight: .semibold))
            case .tickets(let count):
                ZStack {
                    PassGlyph().fill(style: FillStyle(eoFill: true))
                        .frame(width: 27, height: 19).clipped()
                    Text(count.map { $0 > 99 ? "99+" : String($0) } ?? "?")
                        .font(.system(size: (count ?? 0) < 10 ? 14 : 10, weight: .bold, design: .rounded))
                        .foregroundStyle(colors.dark ? Color.black : Color.white)
                }
            }
        }
        .foregroundStyle(colors.ink.opacity(stale ? 0.65 : 1))
    }

    var body: some View {
        let hue = caution || stale ? colors.amber : colors.green
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(colors.track, lineWidth: 5)
                if let progress, progress > 0 {
                    Circle()
                        .trim(from: 0, to: min(1, progress))
                        .stroke(hue, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: progress)
                }
                icon
                if stale {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white, colors.amber).offset(x: 17, y: -17)
                }
            }
            .frame(width: 46, height: 46)
            .padding(3)
            Text(value)
                .font(.system(size: value.count > 7 ? 12 : 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(caution ? colors.warning : colors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.76)
                .frame(height: 16)
                .padding(.horizontal, 4)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
        .help(description)
    }
}
