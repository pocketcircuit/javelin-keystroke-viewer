import AppKit
import SwiftUI

private struct ConnectedViewer: View {
    @ObservedObject var session: HIDSession
    var body: some View { Viewer(keyboard: session.keyboard) }
}

private enum Theme: String, CaseIterable {
    case system = "Match System"
    case light = "Light"
    case dark = "Dark"

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

final class Delegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let session = HIDSession()
    private var item: NSStatusItem!
    private var panel: NSPanel!
    private let status = NSMenuItem()
    private let toggle = NSMenuItem(title: "", action: #selector(toggleViewer), keyEquivalent: "")

    private let deviceMenu = NSMenu(title: "Device")
    private let themeMenu = NSMenu(title: "Theme")
    private let themePreference = "viewerTheme"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let savedTheme = UserDefaults.standard.string(forKey: themePreference).flatMap(Theme.init(rawValue:)) ?? .system
        NSApp.appearance = savedTheme.appearance
        let content = NSHostingView(rootView: ConnectedViewer(session: session))
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 330),
                        styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.title = "Javelin Keystroke Viewer"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.contentView = content
        panel.contentMinSize = NSSize(width: 400, height: 260)
        panel.center()
        panel.setFrameAutosaveName("JavelinViewer")
        panel.orderFrontRegardless()

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: panel.title)
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(status)
        let deviceItem = NSMenuItem(title: "Device", action: nil, keyEquivalent: "")
        deviceItem.submenu = deviceMenu
        menu.addItem(deviceItem)
        session.menuDidChange = { [weak self] in self?.updateDevices() }
        updateDevices()
        menu.addItem(.separator())
        toggle.target = self
        menu.addItem(toggle)
        let layoutMenu = NSMenu(title: "Layout")
        let selection = UserDefaults.standard.string(forKey: BoardLayout.preference)
            .flatMap(BoardLayout.init(rawValue:))?.rawValue ?? BoardLayout.matchConnected
        for title in [BoardLayout.matchConnected] + BoardLayout.allCases.map(\.rawValue) {
            let option = layoutMenu.addItem(withTitle: title, action: #selector(selectLayout(_:)), keyEquivalent: "")
            option.target = self
            option.state = title == selection ? .on : .off
        }
        let layoutItem = NSMenuItem(title: "Layout", action: nil, keyEquivalent: "")
        layoutItem.submenu = layoutMenu
        menu.addItem(layoutItem)
        let themeItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        for theme in Theme.allCases {
            let option = themeMenu.addItem(withTitle: theme.rawValue, action: #selector(selectTheme(_:)), keyEquivalent: "")
            option.target = self
            option.state = theme == savedTheme ? .on : .off
        }
        themeItem.submenu = themeMenu
        menu.addItem(themeItem)
        menu.addItem(withTitle: "Quit Javelin Keystroke Viewer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        session.start()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        status.title = session.status
        toggle.title = panel.isVisible ? "Hide Keyboard Viewer" : "Show Keyboard Viewer"
    }

    private func updateDevices() {
        status.title = session.status
        item.button?.toolTip = session.status
        deviceMenu.removeAllItems()
        let picker = session.picker
        let automatic = deviceMenu.addItem(withTitle: "Automatic", action: #selector(selectDevice(_:)), keyEquivalent: "")
        automatic.target = self
        automatic.state = picker.preference == nil ? .on : .off
        deviceMenu.addItem(.separator())
        if let saved = picker.preference, picker.selected == nil {
            let missing = deviceMenu.addItem(withTitle: saved.name + " (disconnected)", action: nil, keyEquivalent: "")
            missing.state = .on
        } else if picker.devices.isEmpty {
            deviceMenu.addItem(withTitle: "No Javelin keyboards attached", action: nil, keyEquivalent: "")
        }
        for entry in picker.ordered {
            let option = deviceMenu.addItem(withTitle: picker.title(for: entry), action: #selector(selectDevice(_:)), keyEquivalent: "")
            option.target = self
            option.representedObject = entry.id
            option.state = picker.selected?.id == entry.id ? .on : .off
        }
    }

    @objc private func selectDevice(_ sender: NSMenuItem) {
        session.select(sender.representedObject as? UInt64)
    }

    @objc private func selectLayout(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.title, forKey: BoardLayout.preference)
        for item in sender.menu?.items ?? [] { item.state = item === sender ? .on : .off }
    }

    @objc private func selectTheme(_ sender: NSMenuItem) {
        guard let theme = Theme(rawValue: sender.title) else { return }
        UserDefaults.standard.set(theme.rawValue, forKey: themePreference)
        NSApp.appearance = theme.appearance
        for option in themeMenu.items {
            option.state = option === sender ? .on : .off
        }
    }

    @objc private func toggleViewer() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }
    @objc private func sleep() { session.stop() }
    @objc private func wake() { session.start() }
    func applicationWillTerminate(_ notification: Notification) { session.stop() }
}

let application = NSApplication.shared
let delegate = Delegate()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()
