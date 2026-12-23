![Ping: know when your internet is about to let you down. A macOS menu bar app that checks your connection every second and shows the last three minutes at a glance.](docs/readme-splash.png)

# Ping

A macOS menu bar app that shows whether your internet is working and how good it is.
Native Swift; the only dependency is Sparkle, for updates.

The menu bar shows a 3×3 grid of the last three minutes, one square per 20 seconds, next
to a word or the response time. Click it for the popover:

- **Simple** says it in words: "Your internet is struggling. Video calls will drop."
- **Details** shows the numbers: response time, jitter, loss and average.

The number is deliberately hard to make twitch. It's the *median* of the last 10 replies,
and only redrawn once it drifts >8% from what's already shown.

## Build

Needs macOS 13+ and Xcode.

```sh
make run                  # build and open without installing
make install              # copy to ~/Applications, link it into /Applications and open it
make release VERSION=1.0  # signed, notarized Ping.dmg on GitHub Releases + Sparkle appcast (needs uv)
make site                 # deploy the landing page in web/ to Cloudflare
```

Set `DEVELOPMENT_TEAM=<team ID>` to sign with your Apple Development identity, so macOS
remembers Ping's permissions between builds. Without it, builds are ad-hoc signed.

## What it measures

One ICMP echo request per second to a configurable target (Cloudflare's `1.1.1.1` by
default). A reply that takes over 2 s counts as lost.

| Metric        | Meaning |
| ------------- | ------- |
| Response time | Median of the last 10 replies |
| Jitter        | Mean absolute difference between consecutive replies over the last minute |
| Loss 1m       | Share of the last minute's pings that never came back |
| Avg 3m        | Mean response time over the last three minutes |

Four response-time bands colour everything: **Fast** < 60 ms, **OK** < 150, **Slower** < 300,
**Slow** 300 and up. The status word adds packet loss:

- **Good**: Fast, with 5% loss or less
- **Fair**: OK or Slower, or over 5% loss
- **Poor**: Slow, or over 10% loss
- **Offline**: no network path, or no reply to the last 10 pings

The rules live in `Band` and `Quality` in `macos/Sources/Ping/PingHistory.swift`.

## The grid

One square per ping, 20 per row, 9 rows. Rows are tied to the clock (:00, :20, :40), so
squares never move within a row; the grid slides up once every 20 seconds. A hollow red
square is a lost ping. A faint one is a second with no result yet.

## Menu

- **Ping Target**: Cloudflare, Google, Quad9, your router, or a custom host. The other
  servers are pinged only while this submenu is open. Pinging the router separates "my
  Wi-Fi is bad" from "my ISP is bad"; macOS asks for Local Network access the first time.
- **Menu Bar Display**: until you pick one, it follows the mode (Simple: Grid + word,
  Details: Grid + ms).
- **Appearance**: System follows macOS, including Auto (light by day, dark at night).
- **Launch at Login**: via `SMAppService`; only shown when running as a bundled app.
- **Copy Diagnostics**: the current stats as plain text, for pasting into a bug report.
- **Check for Updates…**: Sparkle also checks daily, if you allow it.

## How it works

`ICMPPinger` sends echo requests on an unprivileged `SOCK_DGRAM`/`IPPROTO_ICMP`
socket, so **no root and no setuid helper** is needed, and there's no subprocess
parsing `/sbin/ping` output.

Three Darwin specifics the implementation has to handle:

1. **Replies keep their IPv4 header.** Unlike Linux, Darwin hands back the full
   packet, so the parser skips `IHL * 4` bytes. The version nibble (`0x4X`) is a safe
   discriminator because it can never be a valid echo-reply type (`0`).
2. **The kernel rewrites the ICMP `id` field**, and this socket also receives echo
   replies belonging to *other* processes' pings — verified during development.
   Neither id nor sequence number alone identifies our traffic, so every payload
   carries a random per-instance magic token that is checked on receipt.
3. **Sockets don't survive sleep.** The socket is rebuilt on
   `NSWorkspace.didWakeNotification`, and `NWPathMonitor` reports link changes so
   losing Wi-Fi shows as offline immediately instead of after the timeouts pile up.

A send failure (`ENETDOWN`, `EHOSTUNREACH`) counts as a lost packet and triggers a
socket rebuild, which is what makes unplugging Ethernet register right away.

## Layout

```
macos/Sources/Ping/
  main.swift           NSApplication bootstrap (.accessory, so no Dock icon)
  AppDelegate.swift    status item, opening and closing the popover
  PingModel.swift      state shared by the menu bar and popover, server probes
  ICMPPinger.swift     the ICMP socket, send/receive/timeout loop
  PingHistory.swift    last three minutes, stats, bands and status rules
  StatusLabel.swift    menu bar indicator
  PopoverPanel.swift   the borderless window
  PopoverView.swift    popover, submenu placement, panel material
  StatusSection.swift  header, Simple and Details top sections
  PingGrid.swift       the ping grid and its legend
  MenuSection.swift    menu rows and submenus
  Theme.swift          colour tokens and fonts
  Preferences.swift    UserDefaults, target presets, gateway detection
macos/Resources/       Info.plist, app icon, Inter and JetBrains Mono (OFL)
```
