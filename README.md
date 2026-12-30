# DPI Switch

English | [Türkçe](README.tr.md)

A macOS menu bar app that turns [SpoofDPI](https://github.com/xvzc/SpoofDPI) on and off. It opens sites that your network blocks by inspecting connections (DPI), such as Discord in Turkey.

This project is not affiliated with SpoofDPI or Discord. The app's interface is in Turkish.

## Install

You need macOS 14 or later, [Homebrew](https://brew.sh), and Xcode or the Command Line Tools with Swift 6.

```bash
brew install spoofdpi
git clone https://github.com/byigitt/dpi-switch && cd dpi-switch && ./install.sh
```

The script builds the app, copies it to `/Applications` and opens it. Run it again to update.

## Use

Click the shield in the menu bar:

- **DPI Switch**: turns the bypass on or off. The app remembers the choice the next time it opens.
- **Discord'u Aç** (Open Discord): turns the bypass on if needed, then opens Discord.
- **Oturum Açılınca Başlat** (Start at login)
- **Çık** (Quit): turns the bypass off and quits.

You can also open Discord from the Dock. Its updater ignores the system proxy setting, so while the bypass is on, the app closes a Discord that was started without the proxy and opens it again with it.

## How it works

While on, the app runs SpoofDPI on a free local port and SpoofDPI sets itself as the automatic proxy of the active network. DNS goes to `1.1.1.1` over HTTPS, and the first packet of each TLS connection is sent in one-byte pieces (`chunk:1`) so that the filter does not see the site name.

The proxy setting is turned off again when you switch off, quit, or the app crashes. SpoofDPI is restarted when it crashes or the network changes. If you use an automatic proxy (PAC) of your own, note that it is replaced and not restored.

## Limits

- It is not a VPN: your IP address stays the same and traffic is not encrypted further.
- Only traffic that follows the system proxy is covered. Discord voice uses UDP and does not go through it; if voice does not connect, use a VPN or Cloudflare WARP.
- Networks filter differently, and `chunk:1` may not work on yours. `spoofdpi livetest` finds the options that do; change them in `Sources/DPISwitch/Engine.swift`.

## License

[MIT](LICENSE)
