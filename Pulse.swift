import AppKit
import SwiftUI

final class PulsePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}

@main @MainActor final class Pulse: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let inbox = Inbox()
    private let board = Board()
    private lazy var panel: PulsePanel = {
        let p = PulsePanel(contentRect:NSRect(x:0,y:0,width:388,height:514),styleMask:[.borderless],backing:.buffered,defer:false)
        p.title = "Pulse"
        p.level = .normal
        p.backgroundColor = .clear
        p.isOpaque = false
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = true
        p.hasShadow = true
        p.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        p.delegate = self
        return p
    }()
    // A status-button press can resign the panel before AppKit sends its action.
    // Remember that one event only, so a rapid second click can still reopen it.
    private var dismissedPress: TimeInterval?
    private func dismissOnFocusLoss() {
        guard panel.contentView != nil else { return }
        if let event = NSApp.currentEvent, event.type == .leftMouseDown {
            dismissedPress = event.timestamp
        }
        panel.close()
    }
    func applicationDidResignActive(_ notification:Notification) { dismissOnFocusLoss() }
    func windowDidResignKey(_ notification:Notification) { dismissOnFocusLoss() }
    func windowWillClose(_ notification:Notification) {
        panel.contentView = nil
        inbox.previews.removeAll()
        inbox.adding = false
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool) -> Bool {
        if !panel.isVisible || DockAnchor.current() != nil { showInbox() }
        return true
    }
    private func launchTile(_ tile:PulseItem,appOnly:Bool) {
        panel.close()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.12) {
            if tile.system {
                if !NSWorkspace.shared.open(tile.destination) { self.failed(tile) }
                return
            }
            if !appOnly,let id = tile.owner,MenuAccess.show(id) { return }
            NSWorkspace.shared.openApplication(at:tile.destination,configuration:.init()) { _,error in
                if error != nil { DispatchQueue.main.async { self.failed(tile) } }
            }
        }
    }
    private func failed(_ tile:PulseItem) {
        inbox.notice = "Couldn’t open " + tile.title + "."
        if !panel.isVisible { showInbox() }
    }
    @objc private func showNative() {
        panel.close()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) {
            if let clock = clockButton(), AXUIElementPerformAction(clock,kAXPressAction as CFString) == .success { return }
            self.inbox.notice = "Click the clock to open Apple Notification Center."
            self.showInbox()
        }
    }
    private func showInbox() {
        if panel.isVisible { panel.close(); return }
        guard let screen = NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main else { return }
        inbox.poll()
        panel.contentView = NSHostingView(rootView:BoardView(model:inbox,board:board))
        let area = screen.visibleFrame
        if let origin = DockAnchor.current()?.origin(in:area,size:panel.frame.size) {
            panel.setFrameOrigin(origin)
        } else {
            panel.setFrameTopLeftPoint(NSPoint(x:area.maxX-440,y:area.maxY-24))
        }
        NSApp.activate(ignoringOtherApps:true)
        panel.makeKeyAndOrderFront(nil)
    }
    private var item: NSStatusItem!
    private var last = Badge.unavailable
    private var timer: Timer?
    private var animation: Timer?
    private var pulseEnabled = !UserDefaults.standard.bool(forKey:"DisablePulse")
    static func main() {
        let app = NSApplication.shared
        let delegate = Pulse()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        inbox.requestAccess = { [weak self] in self?.requestAccess() }
        inbox.openTile = { [weak self] item, appOnly in self?.launchTile(item,appOnly:appOnly) }
        inbox.openCenter = { [weak self] in self?.showNative() }
        inbox.openSettings = { [weak self] in self?.settings() }
        inbox.dismiss = { [weak self] in self?.panel.close() }
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.autosaveName = "WhatsAppPulse"
        guard let button = item.button else { return }
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(click)
        button.sendAction(on:[.leftMouseDown,.rightMouseUp])
        update()
        if CommandLine.arguments.contains("--check-badges") {
            for source in inbox.sources {print(source.rawValue,inbox.badges[source]?.label ?? "?")}
            print("Total",inbox.total.label,"Shared access",SharedBadges.current()?.trusted == true)
            exit(0)
        }
        if CommandLine.arguments.contains("--check-placement") {
            let docked = DockAnchor.current() != nil
            print("Dock anchor:",docked,"Menu bar:",item.isVisible,"Accessibility:",AXIsProcessTrusted())
            exit(item.isVisible == docked ? 1 : 0)
        }
        if CommandLine.arguments.contains("--test-toggle") {
            DispatchQueue.main.async {
                for expected in [true,false,true,false] {
                    self.click()
                    guard self.panel.isVisible == expected else { exit(2) }
                }
                print("Pulse panel toggled open/closed twice. Accessibility:",AXIsProcessTrusted())
                NSApp.terminate(nil)
            }
        } else if CommandLine.arguments.contains("--show") {
            DispatchQueue.main.async { self.showInbox() }
        }
        timer = Timer.scheduledTimer(withTimeInterval:2,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer?.tolerance = 0.25
    }
    private func update() {
        let showItem = DockAnchor.current() == nil
        if item.isVisible != showItem { item.isVisible = showItem }
        inbox.poll()
        let value = inbox.total
        guard value != last || item.button?.image == nil else { return }
        let notify = value.increased(from:last)
        last = value
        animation?.invalidate()
        guard let button = item.button else { return }
        button.contentTintColor = nil
        let active = value != .none && value != .unavailable
        button.image = NSImage(systemSymbolName:active ? "phone.bubble.fill" : "phone.bubble", accessibilityDescription:"Pulse")
        button.title = value.label.isEmpty ? "" : " " + value.label
        let detail = value == .unavailable ? "Badge unavailable" : value == .none ? "No badge" : "Badge " + value.label
        button.toolTip = "Notifications · " + detail + "\nClick for Pulse. Right-click for options."
        button.setAccessibilityLabel("Pulse, notifications, " + detail)
        if notify { pulse() }
    }
    @objc private func pulse() {
        guard pulseEnabled, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        animation?.invalidate()
        let start = Date()
        animation = Timer.scheduledTimer(withTimeInterval:1.0/30,repeats:true) { [weak self] timer in
            MainActor.assumeIsolated {
                let elapsed = Date().timeIntervalSince(start)
                guard elapsed < 1.6, let self else {
                    timer.invalidate()
                    self?.item.button?.contentTintColor = nil
                    return
                }
                let strength = 0.5 - 0.5 * cos(elapsed * 2.5 * .pi)
                self.item.button?.contentTintColor = NSColor.labelColor.blended(withFraction:strength,of:.systemGreen)
            }
        }
    }
    @objc private func click() {
        if NSApp.currentEvent?.type != .rightMouseUp {
            let press = NSApp.currentEvent?.timestamp
            let alreadyDismissed = press != nil && press == dismissedPress
            dismissedPress = nil
            if alreadyDismissed { return }
            inbox.notice = ""
            showInbox()
            return
        }
        panel.close()
        let menu = NSMenu()
        func add(_ title:String,_ action:Selector) {
            let entry = menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            entry.target = self
        }
        if !AXIsProcessTrusted() { add("Allow Accessibility…",#selector(requestAccess)) }
        else if last == .unavailable { menu.addItem(withTitle:"Keep notification apps in the Dock",action:nil,keyEquivalent:"") }
        add("Apple Notification Center",#selector(showNative))
        add("Notification Settings…",#selector(settings))
        add("Pulse on new activity",#selector(togglePulse))
        menu.items.last?.state = pulseEnabled ? .on : .off
        if pulseEnabled { add("Test pulse",#selector(pulse)) }
        menu.addItem(.separator())
        add("Quit Pulse",#selector(quit))
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }
    @objc private func requestAccess() {
        panel.close()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
        }
    }
    @objc private func settings() {
        panel.close()
        if let url = URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }
    @objc private func togglePulse() {
        pulseEnabled.toggle()
        UserDefaults.standard.set(!pulseEnabled,forKey:"DisablePulse")
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
