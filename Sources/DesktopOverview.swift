import AppKit

/// macOS 27 shows a WindowManager overlay and a spaces strip while in Mission Control.
/// Window levels are checked together with the system owner and display geometry.
/// No screen capture, accessibility access, window titles or user input are needed.
enum DesktopOverview {
    static func matches(layer: Int, frame: CGRect, display: CGRect, legacyDock: Bool) -> Bool {
        guard abs(frame.minX - display.minX) <= 2,
              abs(frame.minY - display.minY) <= 2,
              abs(frame.width - display.width) <= 2 else { return false }
        if legacyDock { return layer == 18 && abs(frame.height - display.height) <= 2 }
        if layer == 19 { return abs(frame.height - display.height) <= 2 }
        // The strip remains for part of the closing animation after the overlay disappears.
        return layer == 14 && frame.height >= 40 && frame.height < display.height * 0.55
    }

    static func isOpen(on display: CGRect, manager: pid_t?, dock: pid_t?) -> Bool? {
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [NSDictionary] else { return nil }
        for row in rows {
            guard let layer = row[kCGWindowLayer] as? Int, layer == 19 || layer == 14 || layer == 18,
                  let pid = row[kCGWindowOwnerPID] as? pid_t, pid == manager || pid == dock,
                  let bounds = row[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
            if matches(layer: layer, frame: frame, display: display, legacyDock: pid == dock) {
                return true
            }
        }
        return false
    }
}

final class OverviewObserver {
    private var manager: NSRunningApplication?
    private var dock: NSRunningApplication?
    private let queue = DispatchQueue(label: "local.codexglass.desktop", qos: .utility)
    private var timer: Timer?
    private var checking = false
    private var clearSamples = 0
    private var last = false
    private var generation = 0

    func stop() {
        timer?.invalidate()
        timer = nil
        generation += 1
        last = false
        clearSamples = 0
    }

    func start(screen: NSScreen?, onChange: @escaping (Bool) -> Void) {
        stop()
        let revision = generation
        let id = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        let display = CGDisplayBounds(id ?? CGMainDisplayID())
        func sample() {
            guard !checking else { return }
            if manager?.isTerminated != false {
                manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
            }
            if dock?.isTerminated != false {
                dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
            }
            let wm = manager?.processIdentifier, dockPID = dock?.processIdentifier
            checking = true
            queue.async { [weak self] in
                let active = DesktopOverview.isOpen(on: display, manager: wm, dock: dockPID)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.checking = false
                    guard revision == self.generation, let active else { return }
                    if active { self.clearSamples = 0 }
                    if !active && self.last {
                        self.clearSamples += 1
                        if self.clearSamples < 2 { return }
                    }
                    guard active != self.last else { return }
                    self.last = active
                    onChange(active)
                }
            }
        }
        sample()
        let t = Timer(timeInterval: 0.15, repeats: true) { _ in sample() }
        t.tolerance = 0.018
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }
}
