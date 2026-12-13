import AppKit

func checkDesktopPolicy(_ panel: NSWindow) {
    let mode = panel.collectionBehavior
    precondition(mode.contains(.stationary))
    precondition(!mode.contains(.transient) && !mode.contains(.managed))
    precondition(mode.contains([.canJoinAllSpaces, .ignoresCycle, .fullScreenNone]))
    precondition(!mode.contains(.fullScreenAuxiliary))
    precondition(panel.level.rawValue == Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    precondition(panel.level.rawValue < NSWindow.Level.normal.rawValue)
    precondition(!panel.canBecomeKey && !panel.canBecomeMain)
}

// Compiled only into a transient test bundle. Capture the widget's view, never another window.
func runWindowCheck(panel: NSWindow, monitor: Monitor, material: @escaping (Bool) -> Void, layout: @escaping () -> Void, exercise: () -> Void, setAppearance: @escaping (Int) -> Void) {
    let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    material(false)
    exercise()
    setAppearance(1)
    layout()
    checkDesktopPolicy(panel)
    print("window", panel.windowNumber, panel.frame, "scale", panel.backingScaleFactor)
    fflush(stdout)
    func capture(_ name: String) {
        guard let host = panel.contentView else { return }
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        precondition(host.bounds.size == Widget.size(horizontal: monitor.horizontal))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if !monitor.useGlass {
            precondition(!panel.hasShadow)
            let x = bitmap.pixelsWide / 2, y = bitmap.pixelsHigh / 2
            let edge = bitmap.colorAt(x: x, y: 3)!.usingColorSpace(.sRGB)!
            let corner = bitmap.colorAt(x: 0, y: 0)!
            precondition(corner.alphaComponent < 0.01)
            precondition(edge.alphaComponent > 0.99)
            if name != "dark" {
                precondition(min(edge.redComponent, edge.greenComponent, edge.blueComponent) > 0.995)
            }
            print(name, "surface", edge, "corner opacity", corner.alphaComponent, "centre", x, y)
        }
        try? bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(name + ".png"))
        print(name, monitor.window?.remaining as Any, monitor.rate, "tok/s", monitor.failure?.message as Any, monitor.snapshot?.cardCount(at: .now) as Any, "cards", host.bounds)
        fflush(stdout)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { capture("horizontal"); layout() }
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { capture("light"); setAppearance(2) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 7) { capture("dark"); layout(); setAppearance(1); material(true) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { capture("glass"); material(false) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 9) { capture("restored"); NSApp.terminate(nil) }
}
