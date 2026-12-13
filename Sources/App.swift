import AppKit
import SwiftUI

final class DesktopWindow: NSWindow {
    var showOptions: (() -> Void)?
    override var canBecomeMain: Bool { false }
    override var canBecomeKey: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown { showOptions?() }
        else { super.sendEvent(event) }
    }
}

@main
final class GlassApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let defaults = UserDefaults.standard
    private let monitor = Monitor()
    private var panel: DesktopWindow!
    private var item: NSStatusItem!
    private let overview = OverviewObserver()
    private var requestedVisible = true
    private var inOverview = false
    private var desktopLevel: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }
    private var theme: Int {
        get { (defaults.object(forKey: "theme") as? Int) ?? 0 }
        set { defaults.set(newValue, forKey: "theme") }
    }
    private var size: NSSize { Widget.size(horizontal: monitor.horizontal) }
    private var anchorKey: String { "widgetTopLeft" }

    static func main() {
        // CLI writes to a closed pipe must fail as ordinary I/O, never terminate the widget.
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let delegate = GlassApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor.horizontal = defaults.bool(forKey: "horizontal")
        monitor.useGlass = defaults.bool(forKey: "useGlass")
        let frame = NSRect(origin: .zero, size: size)
        panel = DesktopWindow(contentRect: frame, styleMask: [.borderless],
                           backing: .buffered, defer: false)
        panel.title = "Codex Glass"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = monitor.useGlass
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.isExcludedFromWindowsMenu = true
        // Keep one desktop window. Never promote it to a panel, a fullscreen auxiliary or a floater.
        panel.level = desktopLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.animationBehavior = .none
        panel.showOptions = { [weak self] in self?.showMenu() }
        applyTheme()
        let host = NSHostingView(rootView: Widget(monitor: monitor))
        host.sizingOptions = []
        host.frame = frame
        panel.contentView = host
        position()
        panel.delegate = self
        watchDesktop()

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: "Codex Glass")
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.target = self
            button.action = #selector(statusClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        monitor.changed = { [weak self] in self?.updateItem() }
        monitor.start()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sleepScreen),
                                                          name: NSWorkspace.screensDidSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wakeScreen),
                                                          name: NSWorkspace.screensDidWakeNotification, object: nil)
        #if CHECK_WINDOW
        runWindowCheck(panel: panel, monitor: monitor, material: { [self] glass in
            setGlass(glass)
            precondition(monitor.useGlass == glass && panel.hasShadow == glass)
        }, layout: { [self] in
            changeLayout()
            precondition(panel.frame.size == size)
        }, exercise: { [self] in
            if monitor.horizontal { changeLayout() }
            checkDesktopPolicy(panel)
            let saved = panel.frame
            setOverview(true)
            precondition(!panel.isVisible && !monitor.showing)
            setOverview(false)
            precondition(panel.isVisible && panel.frame == saved)
            checkDesktopPolicy(panel)
            toggle()
            setOverview(true)
            setOverview(false)
            precondition(!panel.isVisible && !monitor.showing)
            toggle()
            precondition(panel.isVisible && monitor.showing)
            _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
            checkDesktopPolicy(panel)
            precondition(panel.frame == saved)
            restore()
            precondition(NSScreen.screens.contains { $0.visibleFrame.contains(panel.frame) })
            print("Desktop-only level, overview suppression, restoration, manual hiding and reopen passed")
        }, setAppearance: { [self] value in
            let row = NSMenuItem()
            row.tag = value
            setTheme(row)
        })
        #endif
    }

    private func position(reset: Bool = false) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        var origin = NSPoint(x: visible.maxX - size.width - 24, y: visible.maxY - size.height - 24)
        if !reset {
            let topLeft: NSPoint? = defaults.string(forKey: anchorKey).map(NSPointFromString)
                ?? defaults.string(forKey: "desktopPosition").map {
                    // v1.0 stored the lower-left corner of its 288 pt high window.
                    let old = NSPointFromString($0)
                    return NSPoint(x: old.x, y: old.y + 288)
                }
            if let point = topLeft, let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
                let bounds = screen.visibleFrame
                origin.x = min(bounds.maxX - size.width, max(bounds.minX, point.x))
                origin.y = min(bounds.maxY - size.height, max(bounds.minY, point.y - size.height))
            }
        }
        panel.setFrameOrigin(origin)
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel else { return }
        defaults.set(NSStringFromPoint(NSPoint(x: panel.frame.minX, y: panel.frame.maxY)), forKey: anchorKey)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard panel != nil else { return }
        position()
        watchDesktop()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        if panel != nil && panel.isVisible { watchDesktop() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel != nil && !requestedVisible { toggle() }
        return true
    }

    private func watchDesktop() {
        overview.stop()
        inOverview = false
        if requestedVisible && !monitor.screenAsleep {
            overview.start(screen: panel.screen) { [weak self] active in self?.setOverview(active) }
        }
        reconcileVisibility()
    }

    private func setOverview(_ active: Bool) {
        inOverview = active
        reconcileVisibility()
    }

    private func reconcileVisibility() {
        let show = requestedVisible && !inOverview && !monitor.screenAsleep
        monitor.showing = show
        panel.level = desktopLevel
        if show {
            if !panel.isVisible { panel.orderBack(nil) }
        } else if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    private func applyTheme() {
        switch theme {
        case 1: panel.appearance = NSAppearance(named: .aqua)
        case 2: panel.appearance = NSAppearance(named: .darkAqua)
        default: panel.appearance = nil
        }
    }

    private func updateItem() {
        guard let button = item?.button else { return }
        let percent = monitor.window.flatMap { $0.expired(at: Date()) ? nil : $0.remaining }
        let text = percent.map { "\($0)%" } ?? "—"
        button.title = " " + text + (monitor.failure == nil ? "" : " !")
        button.toolTip = ["Codex " + (monitor.window?.name ?? "额度") + "剩余 " + text,
                          monitor.updateDescription, "点按查看详情和桌面显示选项"]
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    @objc private func sleepScreen() {
        monitor.screenAsleep = true
        watchDesktop()
    }
    @objc private func wakeScreen() {
        monitor.screenAsleep = false
        watchDesktop()
        monitor.tick()
    }
    @objc private func woke() {
        monitor.didWake()
        watchDesktop()
    }

    @objc private func statusClick() { showMenu(fromStatus: true) }

    @objc private func toggle() {
        requestedVisible.toggle()
        watchDesktop()
        if monitor.showing { monitor.tick() }
    }
    @objc private func changeLayout() {
        let old = panel.frame
        let bounds = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? old
        monitor.horizontal.toggle()
        defaults.set(monitor.horizontal, forKey: "horizontal")
        let origin = NSPoint(x: min(max(old.minX, bounds.minX), bounds.maxX - size.width),
                             y: max(bounds.minY, min(old.maxY, bounds.maxY) - size.height))
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        windowDidMove(Notification(name: NSWindow.didMoveNotification, object: panel))
    }
    @objc private func switchWindow() { monitor.advance() }
    private func setGlass(_ enabled: Bool) {
        monitor.useGlass = enabled
        defaults.set(enabled, forKey: "useGlass")
        panel.hasShadow = enabled
        panel.invalidateShadow()
    }
    @objc private func setMaterial(_ sender: NSMenuItem) {
        setGlass(sender.tag == 1)
    }
    @objc private func setTheme(_ sender: NSMenuItem) {
        theme = sender.tag
        applyTheme()
    }
    @objc private func restore() {
        position(reset: true)
        if !requestedVisible { toggle() }
    }
    @objc private func quit() { NSApp.terminate(nil) }

    private func showMenu(fromStatus: Bool = false) {
        let menu = NSMenu()
        @discardableResult
        func add(_ title: String, _ action: Selector? = nil, to target: NSMenu? = nil) -> NSMenuItem {
            let row = NSMenuItem(title: title, action: action, keyEquivalent: "")
            row.target = self
            (target ?? menu).addItem(row)
            return row
        }
        let now = Date()
        if let error = monitor.failure { add(error.message) }
        if let last = monitor.lastSuccess { add("Codex · 自动同步于 " + DisplayText.format(last, "M月d日 HH:mm:ss")) }
        for window in monitor.snapshot?.windows ?? [] {
            let remaining = window.expired(at: now) ? "待同步" : (window.remaining.map { "\($0)%" } ?? "未知")
            let end = window.end.map { "  ·  " + DisplayText.format($0, "M月d日 HH:mm") + " 重置" } ?? ""
            add(window.name + "剩余 " + remaining + end)
        }
        if (monitor.snapshot?.windows.count ?? 0) > 1 { add("切换额度周期", #selector(switchWindow)) }
        if let cards = monitor.snapshot?.available(at: now), !cards.isEmpty {
            let details = NSMenu()
            for (i, card) in cards.enumerated() {
                let start = card.granted.map { DisplayText.format($0, "yyyy年M月d日 HH:mm") } ?? "未知"
                let end = card.expiry.map { DisplayText.format($0, "yyyy年M月d日 HH:mm:ss") } ?? "未知"
                if i > 0 { details.addItem(.separator()) }
                add("第 \(i + 1) 张　发放  " + start, to: details)
                add("　　　 到期  " + end, to: details)
            }
            if let count = monitor.snapshot?.cardCount(at: now), count > cards.count {
                add("另有 \(count - cards.count) 张未提供日期", to: details)
            }
            add("重置卡日期").submenu = details
        }
        add(monitor.sample?.accessible == false ? "无法读取本机用量" : "输出速率按本机近 60 秒平均值计算")
        menu.addItem(.separator())
        add("横排显示", #selector(changeLayout)).state = monitor.horizontal ? .on : .off
        add(requestedVisible ? "隐藏组件" : "显示组件", #selector(toggle))
        let appearance = NSMenu()
        for (i, title) in ["桌面小组件", "液态玻璃"].enumerated() {
            let row = add(title, #selector(setMaterial(_:)), to: appearance)
            row.tag = i
            row.state = (monitor.useGlass == (i == 1)) ? .on : .off
        }
        appearance.addItem(.separator())
        for (i, title) in ["跟随系统", "浅色", "深色"].enumerated() {
            let row = add(title, #selector(setTheme(_:)), to: appearance)
            row.tag = i
            row.state = theme == i ? .on : .off
        }
        add("外观").submenu = appearance
        add("移回右上角", #selector(restore))
        menu.addItem(.separator())
        add("退出 Codex Glass", #selector(quit))
        if fromStatus, let button = item.button {
            menu.popUp(positioning: nil, at: CGPoint(x: 0, y: button.bounds.maxY + 2), in: button)
        } else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }
}
