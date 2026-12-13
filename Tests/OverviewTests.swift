import AppKit

@main
struct OverviewTests {
    static func main() {
        let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)
        let strip = CGRect(x: 0, y: 0, width: 1710, height: 130)
        let other = screen.offsetBy(dx: 1710, dy: -20)
        func detected(_ layer: Int, _ frame: CGRect, legacy: Bool = false) -> Bool {
            DesktopOverview.matches(layer: layer, frame: frame, display: screen, legacyDock: legacy)
        }
        precondition(detected(19, screen) && detected(14, strip))
        precondition(!detected(19, strip) && !detected(14, screen))
        precondition(!detected(19, other) && !detected(14, strip.offsetBy(dx: 0, dy: 750)))
        precondition(!detected(0, screen) && !detected(20, screen, legacy: true))
        precondition(!detected(19, screen, legacy: true) && detected(18, screen, legacy: true))
        print("Overview geometry, ownership and display separation passed")
    }
}
