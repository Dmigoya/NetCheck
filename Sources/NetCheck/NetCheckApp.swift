import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Notifier.shared.activate()
    }
}

struct NetCheckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Image(nsImage: StatusIcon.image(for: model.indicator, accessibilityDescription: model.statusTitle))
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuContent: View {
    @ObservedObject var model: AppModel
    @AppStorage(SettingsKey.retryMinutes) private var retryMinutes = SettingsDefault.retryMinutes

    var body: some View {
        Text(model.statusTitle)
        if let lastChecked = model.lastChecked {
            Text("Last check: \(lastChecked.formatted(date: .omitted, time: .shortened))")
        }
        if model.state == .offline(vpnActive: true) {
            Text("The VPN may be hiding the portal")
        }
        if !model.detailLines.isEmpty {
            Menu("Details") {
                ForEach(model.detailLines, id: \.self) { line in
                    Text(line)
                }
            }
        }

        Divider()

        Button("Check now") { model.checkNow() }
            .keyboardShortcut("r")
            .disabled(model.isChecking)

        Toggle("Retry every \(retryMinutes) min", isOn: $model.retryEnabled)
        if let nextRetry = model.nextRetry {
            Text("Next check at \(nextRetry.formatted(date: .omitted, time: .shortened))")
        }

        if model.state == .portalAvailable, model.portalURL != nil {
            Button("Open portal page") { model.openPortal() }
        }

        Divider()

        Button("Settings…") { SettingsWindowController.shared.show() }
            .keyboardShortcut(",")
        Button("Quit NetCheck") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
