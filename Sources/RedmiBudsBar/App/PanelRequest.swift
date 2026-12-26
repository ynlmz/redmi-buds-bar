import Foundation

/// `redmibudsbar://toggle-panel?x=…&y=…&w=…&h=…` asks for the panel below another app's menu bar item.
/// The frame is measured from the top left corner of the primary display, as Hammerspoon reports it.
struct PanelRequest: Equatable {
    let frame: CGRect

    init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "redmibudsbar", parts.host == "toggle-panel",
              let query = parts.queryItems, query.count == 4 else { return nil }
        func value(_ name: String) -> Double? {
            query.first { $0.name == name }?.value.flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil }
        }
        guard let x = value("x"), let y = value("y"), let width = value("w"), let height = value("h"),
              (1...256).contains(width), (1...128).contains(height) else { return nil }
        frame = CGRect(x: x, y: y, width: width, height: height)
    }

    /// AppKit measures from the bottom of the primary display instead.
    func anchor(primaryScreenMaxY: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryScreenMaxY - frame.maxY, width: frame.width, height: frame.height)
    }
}
