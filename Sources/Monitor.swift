import AppKit
import Combine

final class Monitor: ObservableObject {
    @Published private(set) var snapshot: LimitSnapshot?
    @Published private(set) var lastSuccess: Date?
    @Published private(set) var failure: LimitFailure?
    @Published private(set) var loading = false
    @Published private(set) var sample: TokenSample?
    @Published private(set) var selection = 0
    @Published var horizontal = false
    @Published var useGlass = false
    private(set) var peakTokens = 0
    var changed: (() -> Void)?
    var showing = true
    var screenAsleep = false

    private let logQueue = DispatchQueue(label: "local.codexglass.meter", qos: .utility)
    private let meter = TokenMeter()
    private var readingLogs = false
    private var refreshAfter = Date.distantPast
    private var transition: Date?
    private var timer: Timer?

    var window: LimitWindow? {
        guard let list = snapshot?.windows, !list.isEmpty else { return nil }
        return list[min(selection, list.count - 1)]
    }
    var rate: String {
        guard let sample, sample.accessible else { return "—" }
        return String(format: "%.1f", Double(sample.buckets.reduce(0, +)) / 60)
    }
    var updateDescription: String {
        let last = lastSuccess.map { "上次同步 " + DisplayText.format($0, "MM月dd日 HH:mm:ss") }
        return [failure?.message, last].compactMap { $0 }.joined(separator: "\n")
    }

    func start() {
        tick()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.25
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    func advance() {
        guard let n = snapshot?.windows.count, n > 1 else { return }
        selection = (selection + 1) % n
        changed?()
    }

    func tick() {
        guard !screenAsleep else { return }
        let now = Date()
        if now >= refreshAfter || (transition.map { now >= $0 } ?? false) {
            transition = snapshot?.nextChange(after: now)
            refresh()
        }
        if showing { sampleLogs() }
    }

    func sampleLogs() {
        guard !readingLogs else { return }
        readingLogs = true
        logQueue.async { [weak self] in
            guard let reading = self?.meter.poll(now: Date()) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.readingLogs = false
                if self.sample?.buckets != reading.buckets || self.sample?.accessible != reading.accessible
                    || self.sample?.lastEvent != reading.lastEvent {
                    self.peakTokens = max(self.peakTokens, reading.buckets.reduce(0, +))
                    self.sample = reading
                }
            }
        }
    }

    func didWake() {
        screenAsleep = false
        refreshAfter = .distantPast
        tick()
    }

    private func refresh() {
        guard !loading else { return }
        loading = true
        changed?()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try LimitReader.read() }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.loading = false
                let now = Date()
                switch result {
                case .success(let value):
                    self.snapshot = value
                    if self.selection >= value.windows.count { self.selection = 0 }
                    self.failure = nil
                    self.lastSuccess = now
                    self.refreshAfter = now.addingTimeInterval(value.windows.contains { $0.expired(at: now) } ? 60 : 300)
                case .failure(let error):
                    self.failure = (error as? LimitFailure) ?? .unavailable
                    self.refreshAfter = now.addingTimeInterval(60)
                }
                self.transition = self.snapshot?.nextChange(after: now)
                self.changed?()
            }
        }
    }
}
