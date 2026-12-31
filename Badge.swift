import AppKit

enum Badge: Equatable {
    case unavailable, none, activity, count(Int, Bool)

    init(_ raw: String?) {
        guard let text = raw?.trimmingCharacters(in:.whitespacesAndNewlines), !text.isEmpty else {
            self = .none
            return
        }
        let plus = text.hasSuffix("+")
        let digits = plus ? String(text.dropLast()) : text
        if digits.allSatisfy(\.isNumber), let n = Int(digits) {
            self = n == 0 ? .none : .count(n,plus)
        } else { self = .activity }
    }

    var label: String {
        switch self {
        case .unavailable: return "?"
        case .none: return ""
        case .activity: return "•"
        case let .count(n,plus): return String(n) + (plus ? "+" : "")
        }
    }

    func increased(from old: Badge) -> Bool {
        switch (old,self) {
        case (.none,.activity), (.none,.count): return true
        case let (.count(a,p),.count(b,q)): return b > a || (b == a && !p && q)
        default: return false
        }
    }
}

private func attribute(_ element:AXUIElement, _ key:String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element,key as CFString,&result) == .success else { return nil }
    return result
}

struct SharedBadges {
    let values: [String:String]
    static func current() -> SharedBadges? {
        guard let data = try? Data(contentsOf:DockAnchor.directory.appendingPathComponent("Badges.json")),
              let labels = try? JSONDecoder().decode([String:String].self,from:data),
              let timestamp = Double(labels["_time"] ?? ""), abs(Date().timeIntervalSince1970-timestamp)<12,
              let pid = Int32(labels["_owner"] ?? ""),
              NSRunningApplication(processIdentifier:pid)?.bundleIdentifier == "local.pulsedock.shell" else {return nil}
        return SharedBadges(values:labels)
    }
    var trusted:Bool {values["_access"] == "yes"}
    func badge(_ source:Source)->Badge {
        guard let id = Bundle(path:source.path)?.bundleIdentifier, let value = values[id] else {return .unavailable}
        return Badge(value)
    }
}

extension Badge {
    static func aggregate(_ badges:[Badge])->Badge {
        var total = 0, partial = false, activity = false, available = false
        for badge in badges {
            switch badge {
            case .unavailable: continue
            case .none: break
            case .activity: activity = true
            case let .count(n,plus):
                total += min(n,1_000_000)
                partial = partial || plus
            }
            available = true
        }
        if total>0 {return .count(total,partial || activity)}
        if activity {return .activity}
        return available || badges.isEmpty ? .none : .unavailable
    }
}

func dockBadges(_ sources:Set<Source>,shared:SharedBadges?) -> [Source:Badge] {
    var result = Dictionary(uniqueKeysWithValues:sources.map { ($0,shared?.badge($0) ?? .unavailable) })
    if shared?.trusted == true {return result}
    guard AXIsProcessTrusted(),
          let dock = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.dock").first else { return result }
    let app = AXUIElementCreateApplication(dock.processIdentifier)
    AXUIElementSetMessagingTimeout(app,0.4)
    guard let list = (attribute(app,kAXChildrenAttribute) as? [AXUIElement])?.first,
          let items = attribute(list,kAXChildrenAttribute) as? [AXUIElement] else { return result }
    for item in items {
        guard let name = attribute(item,kAXTitleAttribute) as? String,
              let source = Source(rawValue:String(name.unicodeScalars.filter{$0.properties.generalCategory != .format})), sources.contains(source) else { continue }
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(item,"AXStatusLabel" as CFString,&value) {
        case .noValue, .success:
            let direct = Badge(value as? String)
            if direct != .none || result[source] == .unavailable {result[source] = direct}
        default: break
        }
    }
    return result
}

func clockButton() -> AXUIElement? {
    guard let cc = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.controlcenter").first,
          let bar = attribute(AXUIElementCreateApplication(cc.processIdentifier),kAXExtrasMenuBarAttribute),
          CFGetTypeID(bar) == AXUIElementGetTypeID(),
          let items = attribute(bar as! AXUIElement,kAXChildrenAttribute) as? [AXUIElement] else { return nil }
    return items.first { attribute($0,kAXIdentifierAttribute) as? String == "com.apple.menuextra.clock" }
}
