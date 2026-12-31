import AppKit

struct DockAnchor:Decodable {
    let pid: Int32
    let edge: String
    let frames: [String]
    static let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/PulseDock")

    static func current() -> DockAnchor? {
        guard let data = try? Data(contentsOf:directory.appendingPathComponent("PulseAnchor.json")),
              let anchor = try? JSONDecoder().decode(Self.self,from:data),
              NSRunningApplication(processIdentifier:anchor.pid)?.bundleIdentifier == "local.pulsedock.shell",
              !anchor.frames.isEmpty else {return nil}
        return anchor
    }

    func origin(in area:NSRect,size:NSSize) -> NSPoint? {
        guard let rect = frames.map(NSRectFromString).first(where:{ area.intersects($0) }) else {return nil}
        var x = rect.midX-size.width/2
        var y = rect.midY-size.height/2
        switch edge {
        case "Bottom": y = rect.maxY+12
        case "Top": y = rect.minY-12-size.height
        case "Left": x = rect.maxX+12
        case "Right": x = rect.minX-12-size.width
        default: return nil
        }
        return NSPoint(x:max(area.minX+5,min(x,area.maxX-size.width-5)),
                       y:max(area.minY+5,min(y,area.maxY-size.height-5)))
    }
}
