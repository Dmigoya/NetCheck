import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Notifier.shared.activate()
        let model = AppModel()
        self.model = model
        statusItemController = StatusItemController(model: model)
    }
}

/// Owns the menu bar icon.
///
/// The icon is a plain `NSStatusItem` instead of a SwiftUI `MenuBarExtra` because
/// only AppKit can tell the two mouse buttons apart: a left click opens the
/// menu, a right click (or Control-click) runs a check straight away.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let statusItem: NSStatusItem
    private var modelObservation: AnyCancellable?
    private var openMenu: NSMenu?

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = String(localized: "Click for the menu, right-click to check now")
        }

        // `objectWillChange` fires before the new values are in place, so the
        // refresh is deferred to the next pass of the main run loop.
        modelObservation = model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    private func refresh() {
        statusItem.button?.image = StatusIcon.image(
            for: model.indicator,
            accessibilityDescription: model.statusTitle
        )
        // Keep an open menu in step with the model (a check may finish while it is shown).
        if let openMenu {
            StatusMenu.populate(openMenu, model: model, target: self)
        }
    }

    // MARK: Clicks

    @objc private func statusItemClicked(_ sender: Any?) {
        let event = NSApp.currentEvent
        let isSecondaryClick = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        if isSecondaryClick {
            model.checkNow()
        } else {
            showMenu()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        StatusMenu.populate(menu, model: model, target: self)
        openMenu = menu

        // A status item with a menu shows it on every click, which would take the
        // right click away. So the menu is attached only while it is open.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
        openMenu = nil
    }

    // MARK: Menu actions

    @objc func checkNow(_ sender: Any?) {
        model.checkNow()
    }

    @objc func toggleRetry(_ sender: Any?) {
        model.retryEnabled.toggle()
    }

    @objc func openPortal(_ sender: Any?) {
        model.openPortal()
    }

    @objc func openSettings(_ sender: Any?) {
        SettingsWindowController.shared.show()
    }

    @objc func quit(_ sender: Any?) {
        NSApplication.shared.terminate(nil)
    }
}

/// Builds the contents of the menu from the current state.
@MainActor
enum StatusMenu {
    static func populate(_ menu: NSMenu, model: AppModel, target: AnyObject) {
        menu.removeAllItems()

        menu.addItem(information(model.statusTitle))
        if let lastChecked = model.lastChecked {
            let time = lastChecked.formatted(date: .omitted, time: .shortened)
            menu.addItem(information(String(localized: "Last check: \(time)")))
        }
        if model.state == .offline(vpnActive: true) {
            menu.addItem(information(String(localized: "The VPN may be hiding the portal")))
        }
        if !model.detailLines.isEmpty {
            let details = NSMenuItem(title: String(localized: "Details"), action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            submenu.autoenablesItems = false
            model.detailLines.forEach { submenu.addItem(information($0)) }
            details.submenu = submenu
            menu.addItem(details)
        }

        menu.addItem(.separator())

        let check = action(
            String(localized: "Check now"),
            #selector(StatusItemController.checkNow(_:)), key: "r", target: target
        )
        check.isEnabled = !model.isChecking
        menu.addItem(check)

        let retry = action(
            String(localized: "Retry every \(model.retryMinutes) min"),
            #selector(StatusItemController.toggleRetry(_:)), target: target
        )
        retry.state = model.retryEnabled ? .on : .off
        menu.addItem(retry)
        if let nextRetry = model.nextRetry {
            let time = nextRetry.formatted(date: .omitted, time: .shortened)
            menu.addItem(information(String(localized: "Next check at \(time)")))
        }

        if model.state == .portalAvailable, model.portalURL != nil {
            menu.addItem(action(
                String(localized: "Open portal page"),
                #selector(StatusItemController.openPortal(_:)), target: target
            ))
        }

        menu.addItem(.separator())

        menu.addItem(action(
            String(localized: "Settings…"),
            #selector(StatusItemController.openSettings(_:)), key: ",", target: target
        ))
        menu.addItem(action(
            String(localized: "Quit NetCheck"),
            #selector(StatusItemController.quit(_:)), key: "q", target: target
        ))
    }

    /// A line of text that cannot be chosen.
    private static func information(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private static func action(_ title: String, _ selector: Selector, key: String = "", target: AnyObject) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = target
        return item
    }
}
