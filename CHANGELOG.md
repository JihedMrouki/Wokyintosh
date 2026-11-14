# Changelog

## 1.1 — 2026-11

### Changed
- New five-panel layout: clock and weather on top, a narrower media card beside the usage card, CPU/RAM/DISK along the bottom. The media card no longer spans the full width.
- The media card is now a stack: one card per live source (Spotify paused, YouTube playing, a second paused tab in another window), with the front card following whatever is playing. Cards animate as they move; click a card, the dots, or ▲/▼ to switch.
- The settings button is smaller and opens a panel with themes and a short usage note (`⌘,`).
- Usage now follows T3 Code's model instead of a Claude status-line hook: both Claude Code and OpenCode are shown, with daily activity bars, today/7-day spend, tokens and sessions.
- Browsers only add a paused tab to the stack once it has played in the current session, so stale video tabs don't pile up.

### Added
- Universal Now Playing: any media app, not just Spotify — Music, Spotify, QuickTime Player, VLC, and web browsers (YouTube, Netflix, SoundCloud…). Whichever app is actually playing wins; paused-but-loaded apps no longer hog the card.
- YouTube tab detection with video title and thumbnail artwork.
- Working playback controls: play/pause, previous, next (AppleScript for native apps, simulated system media keys for browsers; Accessibility access is requested on first use).
- Click-to-seek on the progress bar; Space toggles play/pause; ←/→ seek ±5 s (native apps, and browsers with "Allow JavaScript from Apple Events" enabled).
- Drag-to-scrub on the progress bar, volume slider and mute.
- Provider usage card for Claude Code and OpenCode. Messages are read from `~/.claude/projects` and OpenCode's SQLite store, then priced with the same model rate table T3 Code uses (`~/.t3/userdata/usage-model-rates.json`). Shows today's spend, 7-day spend, today's tokens, session count and a seven-day chart.
- Weather and location card, using CoreLocation with an IP fallback and Open-Meteo for current conditions.
- Six themes: Auto, Classic Paper, Platinum, Terminal Green, NeXT Black, Aurora — plus a palette generated from the desktop wallpaper.

### Fixed
- Browser tabs in Chrome, Arc, Edge, Brave and other Chromium browsers are tracked by their stable tab id instead of their window/tab position. Opening or closing tabs no longer duplicates a video's card or sends controls to the wrong tab.
- The debug log is off by default. Turn it on with `defaults write com.jihedmrouki.wokyintosh debugLog -bool YES` or `WOKY_DEBUG=1`. It is written to `~/Library/Logs/Wokyintosh/debug.log` and capped at 1 MB.
- A browser whose Automation access was denied is retried once a minute, not on every poll.
- Music artwork lookups that time out are retried after a minute instead of staying blank for the whole session.
- Browser audio detection measures the sound level correctly.
- Added the audio-capture permission description that macOS requires for audio taps.
- Fixed a small memory leak in audio-tap process lookup.
- Local builds keep their macOS permissions across rebuilds. They are signed with a stable, self-signed local certificate instead of an ad-hoc signature.

### Developer
- New bundle identifier `com.jihedmrouki.wokyintosh`. Saved settings (theme, design, clock) are carried over from the original app on first launch; macOS permissions have to be granted once more.
- The code builds as a Swift package (`Package.swift`). Pure logic (usage pricing, Claude Code and OpenCode transcript parsing, browser control targets, media URL helpers) lives in a `WokyintoshCore` library with unit tests (`swift test`).
- GitHub Actions builds and tests every push and pull request.

### Removed
- The footer bar.
- The network activity tile.
- The optional Claude `statusLine` hook and its 5h/7d plan meters; usage now comes from provider history instead.

## 1.0.0 — 2026-09

Initial public release.

### Added
- Native macOS application shell
- Live CPU, RAM, SSD and network monitoring
- Apple Music and Spotify Now Playing support
- Album artwork
- Local weather
- Automatic system-based light/dark appearance
- Retro Macintosh-inspired dashboard
- Short startup sequence
- Wokyintosh app icon

### Notes
- Requires macOS 13 or later.
- This release is ad-hoc signed and is not Apple-notarized.
