<div align="center">

<img src="assets/wokyintosh-icon.png" width="180" alt="Wokyintosh app icon">

# Wokyintosh

### A retro Macintosh-inspired system monitor for macOS.

A small native macOS dashboard for a stack of live media sources, local weather, system stats, and Claude Code / OpenCode usage — designed to feel at home on a retro Mac-inspired setup.

[**Download the latest release**](https://github.com/JihedMrouki/Wokyintosh/releases/latest)

</div>

<p align="center">
  <img src="assets/wokyintosh-dashboard-1.1.png" alt="Wokyintosh dashboard with stacked media cards, local weather, provider usage charts and CPU/RAM/DISK tiles">
</p>

---

## About this fork

Wokyintosh was created by [Salar Farahani](https://github.com/SalarFarahani/Wokyintosh), who released it as open source under the MIT License. This fork, maintained by Jihed Mrouki, builds on that work with version 1.1: stacked media cards for every source, Claude Code and OpenCode usage, the weather card and new themes, plus reliability fixes and a Swift package with unit tests. See the [changelog](CHANGELOG.md).

### The original story, in Salar's words

After several months of owning a **Wokyis M5 Retro Dock Station**, I still couldn't find the dashboard/widget I actually wanted for its display — not even a paid one.

So I decided to build it myself.

With the help of **ChatGPT** and a vibe-coding approach, that idea became **Wokyintosh**: a small native macOS system monitor designed around the kind of retro dashboard I wanted to see on my own setup.

It started as a personal project for my M5 Retro Dock Station, but I decided to make it public in case other Mac users were looking for something similar.

> Wokyintosh — A Mac System Monitor for Team Wokyis, by Salar Farahani ;-)

## Features

- Live CPU usage
- Live RAM usage
- SSD usage
- Local weather and location
- A stack of media cards: Spotify, Music, QuickTime Player, VLC and browser tabs (YouTube, Netflix, SoundCloud…), one card per source, front card following whatever is playing
- Click, scroll or use ▲/▼ to flip through the stack; cards animate into place
- YouTube thumbnails as album artwork
- Working playback controls per source: play/pause, previous, next (click or press Space)
- Click or drag the progress bar (or use ←/→) to seek in Music, Spotify, QuickTime, and browsers with JavaScript enabled
- Provider usage for **Claude Code and OpenCode**: today and 7-day spend, daily activity bars and session counts, priced the way T3 Code prices it
- Automatic light / dark appearance following macOS, plus six manual themes
- Short classic-Mac-inspired startup screen
- Retro Macintosh-inspired interface
- Native macOS app built with AppKit + WebKit

## Download

### Latest release

**[Download the latest release](https://github.com/JihedMrouki/Wokyintosh/releases/latest)**

Requires **macOS 13 Ventura or later**.

### Installation

1. Download `Wokyintosh-<version>-macOS.zip` from the latest release.
2. Extract the ZIP.
3. Move `Wokyintosh.app` to your Applications folder.
4. Open Wokyintosh.

### Gatekeeper notice

Wokyintosh 1.0 is currently distributed without an Apple Developer ID and is **not notarized by Apple**.

Because of this, macOS may block the first launch.

If that happens:

1. Control-click or right-click `Wokyintosh.app`.
2. Choose **Open**.
3. If macOS still blocks it, go to **System Settings → Privacy & Security**.
4. Choose **Open Anyway** for Wokyintosh.

Only bypass Gatekeeper for a copy downloaded from this official repository.

## Permissions

Wokyintosh may request:

- **Automation access** — used to read Now Playing information and control playback from media apps (Music, Spotify, QuickTime Player, VLC) and web browsers.
- **Accessibility** — only if you use the playback controls for apps without scripting support (e.g. browsers); used to simulate system media keys.
- **Location** — used only to show the local weather card. If location access is denied, Wokyintosh falls back to an approximate IP-based location.

### Browser tips

Wokyintosh shows what's playing in your browser by reading open tabs (title + URL). Every tab with a video gets its own card in the media stack, so a video playing in one tab and another paused in a different window both stay reachable. Two optional levels of detail:

- **YouTube artwork** works automatically for `youtube.com` / `youtu.be` tabs.
- **Exact progress and play/pause state for any website** work if you enable *View → Developer → Allow JavaScript from Apple Events* in Chrome (or *Develop → Allow JavaScript from Apple Events* in Safari). Without it, tabs are detected but no position is shown.

## Usage

The usage card follows the same approach as T3 Code's own usage page: it reads each provider's local history, splits every message into its token buckets, and prices those tokens with the shared model rate table.

- **Claude Code** — assistant records in `~/.claude/projects/**/*.jsonl`. A per-message `costUSD` is used when Claude Code wrote one; otherwise the tokens are priced with `~/.t3/userdata/usage-model-rates.json`, the table T3 Code keeps up to date.
- **OpenCode** — assistant messages in `~/.local/share/opencode/opencode.db`, including each message's own reported cost. Free gateway models correctly stay at `$0.00` while their tokens still count.

Each provider shows today's spend, 7-day spend, today's tokens, today's session count and a seven-day activity chart. Both readers are incremental and local; nothing is uploaded anywhere.

Cost figures are API-equivalent estimates, so they can differ from a subscription's `/usage` view. Tokens and sessions always come straight from the provider's own records.

## Privacy

Wokyintosh is designed to run locally on your Mac.

- System statistics are read locally.
- No Wokyintosh account is required.
- Version 1.1 does not include analytics.
- Playback information is read locally through macOS automation.
- Weather uses your approximate location and [Open-Meteo](https://open-meteo.com/); no account, no API key.
- Usage is read from local files in `~/.claude`, `~/.local/share/opencode` and `~/.t3/userdata`; nothing is sent over the network.

## Build from source

If you'd rather build Wokyintosh yourself:

1. Clone or download this repository.
2. Run `Build Wokyintosh.command`.
3. The resulting app will be created at `build/Wokyintosh.app`.

The build uses Swift Package Manager (`Package.swift`) through Apple's Command Line Tools; the full Xcode application is not required. Run the unit tests with `swift test`.

Local builds are signed with a self-signed "Wokyintosh Local Signing" certificate that the build script creates on first run, in its own keychain (`~/Library/Keychains/wokyintosh-dev-signing.keychain-db`). A stable signature means macOS keeps Wokyintosh's Automation, Accessibility and Location permissions across rebuilds. To sign with your own certificate instead, set `WOKY_SIGN_IDENTITY`. `Package Release.command` signs ad-hoc unless you do.

To turn on diagnostics, run `defaults write com.jihedmrouki.wokyintosh debugLog -bool YES` and relaunch. The log is written to `~/Library/Logs/Wokyintosh/debug.log`.

## Built with

- Swift
- AppKit
- WebKit / WKWebView
- Native macOS system APIs
- AppleScript integration for media apps and browser tabs
- ChatGPT-assisted vibe coding

## Roadmap

Some ideas for future versions:

- User-configurable panel layout
- Manual per-panel sizing and position
- Better display and window controls (open on a chosen screen)
- More dashboard customization
- Easier installation and distribution
- Further UI polish

## Feedback

Found a bug or have an idea?

Use [GitHub Issues](https://github.com/JihedMrouki/Wokyintosh/issues).

Bug reports, feature requests, and suggestions are welcome.

## License

Wokyintosh is released under the [MIT License](LICENSE). The original copyright notice by Salar Farahani is kept, as the license requires.

---

<div align="center">

Maintained by **Jihed Mrouki** · Originally created by **[Salar Farahani](https://github.com/SalarFarahani/Wokyintosh)**

</div>
