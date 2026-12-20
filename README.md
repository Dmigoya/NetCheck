<p align="center">
  <img src="docs/icon.png" width="128" alt="NetCheck icon">
</p>

# NetCheck

A tiny macOS menu bar tool that tells you whether you are online, built for
connections that sit behind a captive portal and are usually used through a VPN.

It checks two addresses and either answer is useful:

| Internet address answers | Portal address answers | State |
| --- | --- | --- |
| yes | (not needed) | **Connected**: you are online |
| no | yes | **Portal available**: sign in to the portal to get online |
| no | no | **Offline**, or **Offline (VPN active)** when a VPN tunnel is up |

The internet answer always wins, because behind a VPN the portal is normally
unreachable even though everything works.

The default addresses are set for ETECSA's portal in Cuba; change them in
Settings to use the tool on any other network.

## Install

1. Download `NetCheck-<version>.zip` from the
   [latest release](https://github.com/Dmigoya/NetCheck/releases/latest) and unzip it.
2. Move `NetCheck.app` to your Applications folder and open it.
3. The app is not notarized by Apple, so macOS blocks it the first time:
   - **macOS 15 or later:** open *System Settings → Privacy & Security*, scroll
     down and press *Open Anyway* next to the NetCheck message.
   - **macOS 13 and 14:** right-click the app, choose *Open*, then *Open* again.
4. Allow notifications when macOS asks.

A Wi-Fi icon appears in the menu bar. The app has no Dock icon and no window
other than its settings. It runs on Apple silicon and Intel Macs with macOS 13
or later.

## How it behaves

- **Right-click the menu bar icon to check at once.** A left click opens the
  menu, which also has *Check now*.
- **Nothing runs in the background.** A check happens only when you ask for one.
- If a manual check finds no internet, you get a notification. It carries a
  *Turn on automatic retry* button, so the retry can be started right there.
- While offline you can also switch on **Retry every X min** from the menu. The
  app then checks on its own and, as soon as *either* address answers, notifies
  you which one it was and switches the retry off.
- **When only the portal answers, its page opens in your browser** so you can
  sign in right away. After a check you asked for, the browser comes to the
  front; after an automatic retry it opens behind what you are doing, and the
  notification has an *Open portal page* button. This can be turned off in
  Settings.
- The menu bar icon changes shape and color with the state (green Wi-Fi, orange
  Wi-Fi with an exclamation mark, red crossed-out Wi-Fi, red circular arrows
  while retrying).
- **Details** in the menu shows what each address answered in the last check,
  how long it took, and whether a VPN tunnel was up.
- **Offline (VPN active)** means neither address answered while a VPN tunnel was
  up. A VPN kill switch can hide a portal that is otherwise reachable, so turning
  the VPN off and checking again is worth a try.

## Settings

<p align="center">
  <img src="docs/settings.png" width="480" alt="NetCheck settings window">
</p>

Open *Settings…* from the menu:

- **Portal address** and **Internet address**: both editable, either may be left
  empty. Defaults: `https://secure.etecsa.net:8443` and
  `https://www.google.com/generate_204`. The arrow next to each field puts its
  default back.
- **Check every**: the interval used by the automatic retry. Pick 1, 5 or
  15 minutes, or *Custom* to type any number of minutes from 1 to 1440.
- **Open the portal page when it is available**: on by default.
- **Open at login**.

The interface is available in English and Spanish and follows the system
language.

### How an answer is judged

- **Internet address**: must return a 2xx status from the site that was asked
  (a redirect to another host, such as a portal login page, does not count).
  Addresses ending in `generate_204` must return exactly `204`.
- **Portal address**: any answer counts, whatever the status code, even when the
  TLS certificate is rejected. It only has to prove that something is there.
- Before reporting anything other than *Connected*, the internet address is
  asked a second time so that a single hiccup does not raise a false alarm.

## Privacy

NetCheck sends a plain `GET` request to the two addresses you configure and
looks only at whether they answer. It sends no data of yours, has no analytics
and contacts nothing else.

## Build from source

Requires Xcode (or the Swift toolchain) on macOS 13 or later.

```bash
scripts/build-app.sh               # builds build/NetCheck.app for this Mac
scripts/build-app.sh --install     # also copies it to /Applications
scripts/build-app.sh --universal --zip   # Apple silicon + Intel, zipped for a release
open build/NetCheck.app
```

Install the app in `/Applications` before turning on *Open at login*, so the
login item points at a stable location.

Run the tests with `swift test`. GitHub Actions runs them on every pull
request; changes reach `main` only through a pull request.

To ship the tool with other default addresses, edit `SettingsDefault` in
`Sources/NetCheck/AppSettings.swift`.

### Diagnosing from the terminal

```bash
/Applications/NetCheck.app/Contents/MacOS/NetCheck --check
```

prints the same details the menu shows and the resulting state, then exits
(status 0 when connected).

## Project layout

- `Sources/NetCheckCore`: connectivity logic with no UI (probing, evaluation,
  VPN detection, retry interval rules). Covered by `Tests/NetCheckCoreTests`.
- `Sources/NetCheck`: the menu bar app (menu, settings window, notifications,
  login item). Its check and retry flow is covered by `Tests/NetCheckTests`.
- `AppBundle`: `Info.plist`, the app icon and translations. English is the base
  language and Spanish is included; add another
  `<language>.lproj/Localizable.strings` to translate it further.
- `scripts/build-app.sh`: assembles and ad-hoc signs the `.app` bundle.
- `scripts/make-icon.swift`: draws the app icon in code and regenerates
  `AppBundle/AppIcon.icns` (`swift scripts/make-icon.swift`).

## License

[MIT](LICENSE)
