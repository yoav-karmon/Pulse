import AppKit

struct PulseItem: Identifiable {
    let id: String
    let title: String
    let symbol: String?
    let destination: URL
    let owner: String?
    var system: Bool { symbol != nil }
    static let initial = ["wifi","bluetooth","sound","display","io.tailscale.ipn.macsys","vpn","remote","org.openvpn.client.app","net.whatsapp.WhatsApp","com.apple.MobileSMS","com.tinyspeck.slackmacgap","com.google.drivefs"]
    static let controls = [
        ("wifi","Wi-Fi","wifi","wifi-settings-extension"),
        ("bluetooth","Bluetooth","antenna.radiowaves.left.and.right","BluetoothSettings"),
        ("sound","Sound","speaker.wave.2.fill","Sound-Settings.extension"),
        ("display","Display","display","Displays-Settings.extension"),
        ("vpn","VPN","lock.shield.fill","NetworkExtensionSettingsUI.NESettingsUIExtension"),
        ("remote","Remote Management","binoculars.fill","Sharing-Settings.extension"),
        ("airdrop","AirDrop","airplayaudio","AirDrop-Handoff-Settings.extension"),
        ("focus","Focus","moon.fill","Focus-Settings.extension"),
        ("battery","Battery","battery.75percent","Battery-Settings.extension"),
        ("notifications","Notifications","bell.fill","Notifications-Settings.extension"),
        ("menu","Menu Bar","menubar.rectangle","ControlCenter-Settings.extension"),
        ("network","Network","network","Network-Settings.extension")
    ]
    static func catalog() -> [PulseItem] {
        let system = controls.map { key,title,icon,pane in
            PulseItem(id:key,title:title,symbol:icon,destination:URL(string:"x-apple.systempreferences:com.apple."+pane)!,owner:nil)
        }
        var apps = [String:PulseItem]()
        let fm = FileManager.default
        let roots = ["/Applications","/System/Applications","/System/Applications/Utilities",fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        for path in roots {
            guard let urls = try? fm.contentsOfDirectory(at:URL(fileURLWithPath:path),includingPropertiesForKeys:nil,options:.skipsHiddenFiles) else {continue}
            for url in urls where url.pathExtension == "app" {
                guard let bundle = Bundle(url:url),let key = bundle.bundleIdentifier,
                      !key.hasPrefix("local.connectioncontrols"), apps[key] == nil else {continue}
                let title = url.deletingPathExtension().lastPathComponent
                apps[key] = PulseItem(id:key,title:title,symbol:nil,destination:url,owner:key)
            }
        }
        return system + apps.values.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    var badgeSource: Source? { Source.allCases.first { $0.rawValue == title } }
}

// Ask only for the selected app's menu extra. Never synthesize a press on an
// arbitrary one-click command. A missing menu falls back to the app itself.
enum MenuAccess {
    static func show(_ id:String) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        for owner in NSRunningApplication.runningApplications(withBundleIdentifier:id) {
            let app = AXUIElementCreateApplication(owner.processIdentifier)
            AXUIElementSetMessagingTimeout(app,0.35)
            var bar:CFTypeRef?
            var children:CFTypeRef?
            guard AXUIElementCopyAttributeValue(app,kAXExtrasMenuBarAttribute as CFString,&bar) == .success,
                  let bar,CFGetTypeID(bar) == AXUIElementGetTypeID(),
                  AXUIElementCopyAttributeValue(bar as! AXUIElement,kAXChildrenAttribute as CFString,&children) == .success,
                  let items = children as? [AXUIElement],items.count == 1, let item = items.first else {continue}
            var actions:CFArray?
            guard AXUIElementCopyActionNames(item,&actions) == .success,let names = actions as? [String] else {continue}
            if names.contains(kAXShowMenuAction), AXUIElementPerformAction(item,kAXShowMenuAction as CFString) == .success { return true }
            var sub: CFTypeRef?
            if AXUIElementCopyAttributeValue(item,kAXChildrenAttribute as CFString,&sub) == .success,
               let menu = (sub as? [AXUIElement])?.first {
                var role: CFTypeRef?
                if AXUIElementCopyAttributeValue(menu,kAXRoleAttribute as CFString,&role) == .success,
                   role as? String == kAXMenuRole, names.contains(kAXPressAction) {
                    let result = AXUIElementPerformAction(item,kAXPressAction as CFString)
                    return result == .success || result == .cannotComplete
                }
            }
        }
        return false
    }
}

@MainActor final class Board: ObservableObject {
    @Published var catalog = [PulseItem]()
    @Published var keys: [String] {
        didSet { store.set(keys,forKey:"pulseTiles") }
    }
    private let store: UserDefaults
    init(store:UserDefaults = .standard) {
        self.store = store
        keys = store.stringArray(forKey:"pulseTiles") ?? PulseItem.initial
        catalog = PulseItem.catalog()
    }
    var chosen: [PulseItem] {
        let all = Dictionary(uniqueKeysWithValues:catalog.map{($0.id,$0)})
        return keys.compactMap{ all[$0] }
    }
    func set(_ key:String,_ enabled:Bool) {
        if enabled {
            if !keys.contains(key) { keys.append(key) }
        } else { keys.removeAll{$0 == key} }
    }
    func shift(_ key:String,_ offset:Int) {
        guard let i = keys.firstIndex(of:key),keys.indices.contains(i+offset) else {return}
        keys.swapAt(i,i+offset)
    }
}
