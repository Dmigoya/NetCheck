import AppKit
import NetCheckCore
import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingsKey.portalAddress) private var portalAddress = SettingsDefault.portalAddress
    @AppStorage(SettingsKey.internetAddress) private var internetAddress = SettingsDefault.internetAddress
    @AppStorage(SettingsKey.retryMinutes) private var retryMinutes = SettingsDefault.retryMinutes
    @AppStorage(SettingsKey.retryUsesCustom) private var retryUsesCustom = false
    @AppStorage(SettingsKey.opensPortalAutomatically)
    private var opensPortalAutomatically = SettingsDefault.opensPortalAutomatically
    @State private var customMinutesText = ""
    @State private var opensAtLogin = LoginItem.isEnabled
    @State private var loginItemError: String?

    private var hasInvalidAddress: Bool {
        [portalAddress, internetAddress].contains { text in
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && CheckConfiguration.parseAddress(trimmed) == nil
        }
    }

    /// A stored interval that matches no preset can only have come from the custom field.
    private var showsCustomInterval: Bool {
        retryUsesCustom || !RetryInterval.presets.contains(retryMinutes)
    }

    private var intervalChoice: Binding<IntervalChoice> {
        Binding(
            get: { showsCustomInterval ? .custom : .preset(retryMinutes) },
            set: { choice in
                switch choice {
                case let .preset(minutes):
                    retryUsesCustom = false
                    retryMinutes = minutes
                case .custom:
                    retryUsesCustom = true
                    customMinutesText = String(retryMinutes)
                }
            }
        )
    }

    private var customMinutesIsInvalid: Bool {
        RetryInterval.parseCustom(customMinutesText).minutes == nil
    }

    private var loginItemBinding: Binding<Bool> {
        Binding(
            get: { opensAtLogin },
            set: { newValue in
                do {
                    try LoginItem.setEnabled(newValue)
                    loginItemError = nil
                } catch {
                    loginItemError = error.localizedDescription
                }
                opensAtLogin = LoginItem.isEnabled
            }
        )
    }

    var body: some View {
        Form {
            Section {
                AddressRow(
                    title: "Portal address",
                    placeholder: "https://portal.example.com",
                    defaultValue: SettingsDefault.portalAddress,
                    text: $portalAddress
                )
                AddressRow(
                    title: "Internet address",
                    placeholder: "https://www.google.com/generate_204",
                    defaultValue: SettingsDefault.internetAddress,
                    text: $internetAddress
                )
                if hasInvalidAddress {
                    Text("Enter a valid http or https address, or leave it empty.")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Addresses")
            } footer: {
                SectionNote("A response from the portal address means you can sign in. A response from the internet address means you are already online.")
            }

            Section {
                // Label and control are stacked by hand so the segments stay inside
                // the row's margins on both sides.
                VStack(alignment: .leading, spacing: 8) {
                    Text("Check every")
                    Picker("Check every", selection: intervalChoice) {
                        ForEach(RetryInterval.presets, id: \.self) { minutes in
                            Text(verbatim: "\(minutes) min").tag(IntervalChoice.preset(minutes))
                        }
                        Text("Custom").tag(IntervalChoice.custom)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                if showsCustomInterval {
                    TextField("Minutes", text: $customMinutesText, prompt: Text(verbatim: "30"))
                        .onChange(of: customMinutesText) { typed in
                            // Numbers only: anything else is dropped as it is typed.
                            let parsed = RetryInterval.parseCustom(typed)
                            if parsed.text != typed { customMinutesText = parsed.text }
                            if let minutes = parsed.minutes { retryMinutes = minutes }
                        }
                    if customMinutesIsInvalid {
                        Text("Enter a number of minutes from 1 to 1440.")
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                }
            } header: {
                Text("Automatic retry")
            } footer: {
                SectionNote("Turn it on from the menu while you are offline. It turns itself off as soon as either address responds.")
            }

            Section {
                Toggle("Open the portal page when it is available", isOn: $opensPortalAutomatically)
                Toggle("Open at login", isOn: loginItemBinding)
                if let loginItemError {
                    Text("Could not change the login item: \(loginItemError)")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("General")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 520)
        .onAppear {
            if customMinutesText.isEmpty { customMinutesText = String(retryMinutes) }
        }
    }
}

/// One segment of the retry interval picker.
private enum IntervalChoice: Hashable {
    case preset(Int)
    case custom
}

/// An address field with a button that puts the default address back.
private struct AddressRow: View {
    let title: LocalizedStringKey
    let placeholder: String
    let defaultValue: String
    @Binding var text: String

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, text: $text, prompt: Text(verbatim: placeholder))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                Button {
                    text = defaultValue
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .disabled(text == defaultValue)
                .help("Restore the default address")
                .accessibilityLabel("Restore the default address")
            }
        }
    }
}

/// Explanatory text under a form section. Form footers do not wrap reliably on
/// their own (depending on the macOS form style they get cut to one line or
/// right-aligned), so wrapping and alignment are spelled out here.
private struct SectionNote: View {
    private let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .multilineTextAlignment(.leading)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Hosts the settings in a plain AppKit window. A menu bar app has no Dock icon,
/// so the window has to be brought to the front explicitly.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    func show() {
        let window = self.window ?? Self.makeWindow()
        self.window = window
        let wasAlreadyOpen = window.isVisible

        installEditingShortcutsIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if !wasAlreadyOpen {
            Self.clearFocus(in: window)
        }
    }

    static func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
        window.title = String(localized: "NetCheck Settings")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    /// A window hands the keyboard to its first text field as soon as it opens,
    /// with the whole address selected: one stray keystroke would replace it.
    /// Opening with nothing focused avoids that; Tab or a click still reaches the fields.
    static func clearFocus(in window: NSWindow) {
        window.makeFirstResponder(nil)
        // SwiftUI may assign the focus one run loop pass after the window appears.
        DispatchQueue.main.async {
            window.makeFirstResponder(nil)
        }
    }

    /// Text fields only get Cut/Copy/Paste/Undo shortcuts when the app has a main
    /// menu that defines them, and a menu bar app starts without one.
    private func installEditingShortcutsIfNeeded() {
        let mainMenu = NSApp.mainMenu ?? NSMenu()
        let alreadyInstalled = mainMenu.items.contains { item in
            item.submenu?.items.contains { $0.action == #selector(NSText.paste(_:)) } ?? false
        }
        guard !alreadyInstalled else { return }

        if mainMenu.items.isEmpty {
            // The first item of a main menu is always treated as the app menu.
            let appMenu = NSMenu()
            appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
            let appItem = NSMenuItem()
            appItem.submenu = appMenu
            mainMenu.addItem(appItem)
        }

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }
}
