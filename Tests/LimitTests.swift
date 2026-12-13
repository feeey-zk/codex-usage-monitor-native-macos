import Foundation

@main
struct LimitTests {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let payload = #"""
        {
          "rateLimitsByLimitId":{"codex":{"primary":{"windowDurationMins":10080,"usedPercent":14,"resetsAt":1900}}},
          "rateLimits":{"primary":{"windowDurationMins":300,"usedPercent":90,"resetsAt":3000}},
          "rateLimitResetCredits":{"availableCount":3,"credits":[
            {"status":"available","expiresAt":3000},{"status":"used","expiresAt":1500},
            {"status":"available","expiresAt":1200}]}
        }
        """#
        func parse(_ s: String) throws -> LimitSnapshot {
            try JSONDecoder().decode(LimitSnapshot.self, from: Data(s.utf8))
        }
        let value = try parse(payload)
        assert(value.windows.count == 1 && value.windows[0].name == "周额度" && value.windows[0].remaining == 86)
        assert(value.cardCount(at: now) == 3)
        assert(value.available(at: now).count == 2 && value.available(at: now).first?.expiresAt == 1200)
        assert(value.nextChange(after: now) == Date(timeIntervalSince1970: 1200))
        assert(value.cardCount(at: now.addingTimeInterval(200)) == 2)
        let adjacent = try parse(#"{"rateLimitResetCredits":{"availableCount":1,"credits":[{"status":"available","expiresAt":999},{"status":"available","expiresAt":1200}]}}"#)
        assert(adjacent.cardCount(at: now) == 1 && adjacent.available(at: now).first?.expiresAt == 1200)
        assert(value.windows[0].expired(at: now.addingTimeInterval(900)))
        let fallback = try parse(#"{"rateLimits":{"primary":{"windowDurationMins":300,"usedPercent":105},"secondary":{"usedPercent":null}}}"#)
        assert(fallback.windows.count == 2 && fallback.windows[0].remaining == 0 && fallback.windows[1].remaining == nil)
        assert(fallback.windows.first?.name == "5 小时额度" && fallback.cardCount(at: now) == nil)
        let zero = try parse(#"{"rateLimitResetCredits":{"availableCount":0,"credits":null}}"#)
        assert(zero.cardCount(at: now) == 0)
        assert(DisplayText.countdown(now.addingTimeInterval(90061),now) == "1天 01:01:01")
        assert(DisplayText.countdown(now,now) == "待同步")
        assert(RingScale.timeLeft(value.windows[0], now: now) == 900.0 / (10080 * 60))
        assert(RingScale.timeLeft(value.windows[0], now: now.addingTimeInterval(901)) == 0)
        assert(RingScale.fraction(0, of: 0) == nil && RingScale.fraction(20, of: 3) == 1)
        assert(RingScale.validity(value.available(at: now).first, now: now) == nil)
        let expiring = ResetCard(status: "available", grantedAt: 900, expiresAt: 1100)
        assert(RingScale.validity(expiring, now: now) == 0.5 && expiring.urgent(at: now))
        let expiry = now.addingTimeInterval(100)
        assert(!expiring.usable(at: expiry) && RingScale.validity(expiring, now: expiry) == 0)
        print("Ring, limits and date tests passed")
        if CommandLine.arguments.contains("--live") {
            let live = try LimitReader.read()
            for w in live.windows { print(w.name, w.remaining as Any, w.end.map { DisplayText.format($0, "yyyy-MM-dd HH:mm:ss") } as Any) }
            print("cards", live.cardCount(at: Date()) as Any, live.available(at: Date()).compactMap { $0.expiry.map { DisplayText.format($0, "yyyy-MM-dd HH:mm:ss") } })
        }
    }
}
