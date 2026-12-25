<div align="center">

<img src="assets/banner.png" alt="Sonic — Time-synced lyrics, word by word, on your desktop and lock screen." width="100%"/>

<br/><br/>

<p>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-E8EAF2?style=flat-square&labelColor=17162A" alt="MIT License"/></a>
  <img src="https://img.shields.io/badge/macOS-27%2B-FF5F5E?style=flat-square&labelColor=17162A" alt="macOS 27+"/>
  <img src="https://img.shields.io/badge/Windows-Rust%20%2B%20Direct2D-FFB36B?style=flat-square&labelColor=17162A" alt="Windows companion"/>
  <img src="https://img.shields.io/badge/Styles-24%20Live%20Scenes-E8EAF2?style=flat-square&labelColor=17162A" alt="24 Live Styles"/>
  <img src="https://img.shields.io/badge/Clocks-10%20Lock--Screen-E8EAF2?style=flat-square&labelColor=17162A" alt="10 Lock-Screen Clocks"/>
  <img src="https://img.shields.io/badge/Inspired%20by-Needle-FF5F5E?style=flat-square&labelColor=17162A" alt="Inspired by Needle"/>
</p>

<h3>A free, open-source alternative inspired by the Needle app.</h3>

<p>
  Sonic brings word-by-word, time-synced lyrics and atmospheric album-cover lock screens to your Mac — plus a lightweight native Rust companion for Windows. No subscriptions, no Electron bloat, no closed box.
</p>

<p>
  <a href="https://github.com/rajadityaaa23/sonic-app/releases/latest/download/Sonic-macOS.dmg"><img src="https://img.shields.io/badge/Download%20macOS-.dmg-FF5F5E?style=for-the-badge&logo=apple&logoColor=white&labelColor=17162A" alt="Download macOS .dmg"/></a>
  &nbsp;
  <a href="https://github.com/rajadityaaa23/sonic-app/releases/latest/download/Sonic-Windows-x64.exe"><img src="https://img.shields.io/badge/Download%20Windows-.exe-FFB36B?style=for-the-badge&logo=windows&logoColor=white&labelColor=17162A" alt="Download Windows .exe"/></a>
  &nbsp;
  <a href="https://github.com/rajadityaaa23/sonic-app/releases/latest/download/Sonic-Install-Guide.zip"><img src="https://img.shields.io/badge/Install%20Guide-.zip-E8EAF2?style=for-the-badge&labelColor=17162A" alt="Download Install Guide .zip"/></a>
</p>

<p>
  <a href="#why-sonic">Why Sonic</a> ·
  <a href="#features">Features</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="#all-24-styles">All 24 Styles</a> ·
  <a href="#install">Install</a> ·
  <a href="#walkthrough-guide">Walkthrough Guide</a> ·
  <a href="#documentation">Docs</a>
</p>

</div>

---

## Why Sonic?

If you have seen the **Needle** app and loved the idea of turning whatever song you are playing into living typography across your screen, **Sonic is a free and open-source alternative built from that same inspiration.**

The goal is straightforward: anyone who listens to music on a computer should be able to enjoy kinetic, word-synced lyrics, rich lock-screen visuals, and deep customization — without paying for a license or giving up transparency over what runs on their machine. Sonic is native SwiftUI on macOS (built with zero third-party UI frameworks), paired with an ultra-low-RAM Rust + Win32 + Direct2D companion target in [`windows/`](windows/README.md).

---

## Features

| Capability | What you get |
| :--- | :--- |
| **24 Live Lyric Styles** | Three distinct families — **Kinetic type** (9), **Motion scenes** (9), and **Phone screens** (6) — each tuned to fill a balanced visual footprint at any screen size, with clean Aeroplane exit fades. |
| **Liquid Glass Studio (6 Routes)** | Rebuilt native macOS 27 Liquid Glass shell with a floating sidebar and six focused routes: **Effects**, **Appearance**, **Lock Screen**, **Players & Sync**, **Features**, and **Settings**. |
| **Album Cover Lock-Screen Backdrop** | Full-bleed blurred album artwork extending edge-to-edge behind the top notch and bottom login area (`AlbumBackdropView`), complete with live visibility and blur sliders, a palette-tinted drifting atmospheric orb, configurable particle amount (`0.25x–2.5x`), and a quick popover toggle. |
| **10 Real-Time Lock-Screen Clocks** | Ten handcrafted digital clock faces (`LockClockStyle`) — *Liquid Retina*, *Windows 11*, *Windows 10 Metro*, *Liquid Glass Outline*, *Stacked Poster*, *Classic Serif*, *Cyber Monospace*, *Retro LED*, *Minimal Pill*, and *Neon Vapor*. |
| **Spotify, Apple Music & YouTube** | Automatic detection and playback polling for Spotify, Apple Music, and YouTube / YouTube Music in Google Chrome (no browser extension required), with artwork colour extraction (`ArtworkColorSync`). |
| **Minimal Liquid Glass Popover** | Quiet menu bar icon opening a compact `280px` Liquid Glass popover with an inline Show Lyrics switch, effect switcher, Drag/Reset placement, Copy/Export menu, Sleep Timer, **Backdrop / Ambient / Particles** quick-toggle pills, and inline **Size / Sync** steppers. |
| **Word-Level Timing** | Highlights every word as it is sung, handles long held notes, instrumental gaps, and falls back gracefully when only line-level or unsynced lyrics are available. |
| **Native Windows Overlay** | Standalone Rust + Win32 + Direct2D/DirectWrite + SMTC app in [`windows/`](windows/README.md) with LRCLIB time-synced lyrics, blurred foggy album-cover backdrop (`≤256 px`), bounded lyric cache (8 tracks), system tray controls, and ~0% idle CPU. |
| **Auto-Updates & Self-Checks** | Integrated Sparkle updater with checksum-verified downloads, plus built-in `--self-check` and headless CLI frame/gallery renderers. |

---

## Screenshots

<p align="center">
  <img src="assets/window.png" alt="Sonic Studio Effects view in native macOS 27 Liquid Glass" width="100%"/>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/window-clock.png" alt="Sonic Studio Lock Screen editor with album backdrop, particles, and 10 clock styles" width="100%"/><br/>
      <sub><strong>Lock Screen</strong> — album backdrop, visibility &amp; blur sliders, particle amount, and 10 real-time clocks</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/window-lockscreen.png" alt="Sonic Studio Features view with display, lyric helper, and playback toggles" width="100%"/><br/>
      <sub><strong>Features</strong> — display helpers, lyric options, and smart playback controls</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="assets/window-size.png" alt="Sonic Studio Appearance editor with typeface, scale, colour sync, and flow" width="100%"/><br/>
      <sub><strong>Appearance</strong> — typeface picker, uniform scaling, artwork-synced colours, flow &amp; placement</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/window-music.png" alt="Sonic Studio Players & Sync view with Spotify, Apple Music, YouTube, and timing controls" width="100%"/><br/>
      <sub><strong>Players &amp; Sync</strong> — Spotify, Apple Music, and YouTube status cards plus global lyric sync</sub>
    </td>
  </tr>
</table>

<p align="center">
  <img src="assets/menubar.png" alt="Minimal 280px Liquid Glass Menu Bar Popover" width="340"/><br/>
  <sub><strong>Menu Bar Popover (280px)</strong> — Show Lyrics switch, effect switcher, Drag/Reset, Copy/Export, Sleep Timer, Backdrop / Ambient / Particles pills, and inline Size / Sync steppers</sub>
</p>

---

## All 24 Styles

Every style ships with its own animation language, timing behaviour, and visual identity. Browse the complete shelf below or dive into the technical breakdown in [docs/STYLES.md](docs/STYLES.md).

<p align="center">
  <img src="assets/shelf.png" alt="All 24 Sonic lyric styles in the app shelf" width="100%"/>
</p>

### Kinetic type (9)

<table>
  <tr>
    <td width="33%" align="center"><img src="assets/style-ship.png" width="100%" alt="Ship"/><br/><sub><strong>Ship</strong> — 3D swaying word wall</sub></td>
    <td width="33%" align="center"><img src="assets/style-fisheye.png" width="100%" alt="Fisheye"/><br/><sub><strong>Fisheye</strong> — glass-lens stacked words</sub></td>
    <td width="33%" align="center"><img src="assets/style-visual.png" width="100%" alt="Visual"/><br/><sub><strong>Visual</strong> — centred column with word icons</sub></td>
  </tr>
  <tr>
    <td width="33%" align="center"><img src="assets/style-fisheyevisual.png" width="100%" alt="Fisheye Visual"/><br/><sub><strong>Fisheye Visual</strong> — lens stack + icons</sub></td>
    <td width="33%" align="center"><img src="assets/style-aeroplane.png" width="100%" alt="Aeroplane"/><br/><sub><strong>Aeroplane</strong> — gliding drift synced to the beat</sub></td>
    <td width="33%" align="center"><img src="assets/style-stretch.png" width="100%" alt="Stretch"/><br/><sub><strong>Stretch</strong> — held notes expand letter by letter</sub></td>
  </tr>
  <tr>
    <td width="33%" align="center"><img src="assets/style-ransomnote.png" width="100%" alt="Ransom Note"/><br/><sub><strong>Ransom Note</strong> — cut-out magazine scraps</sub></td>
    <td width="33%" align="center"><img src="assets/style-ink.png" width="100%" alt="Ink"/><br/><sub><strong>Ink</strong> — pen-drawn strokes that soak in</sub></td>
    <td width="33%" align="center"><img src="assets/style-liquid.png" width="100%" alt="Liquid"/><br/><sub><strong>Liquid</strong> — fluid words that melt away</sub></td>
  </tr>
</table>

### Motion scenes (9)

<table>
  <tr>
    <td width="33%" align="center"><img src="assets/style-codestyle.png" width="100%" alt="Codestyle"/><br/><sub><strong>Codestyle</strong> — typed source code with live cursor</sub></td>
    <td width="33%" align="center"><img src="assets/style-codestylevisual.png" width="100%" alt="Codestyle Visual"/><br/><sub><strong>Codestyle Visual</strong> — source code + icons</sub></td>
    <td width="33%" align="center"><img src="assets/style-branches.png" width="100%" alt="Branches"/><br/><sub><strong>Branches</strong> — growing node graph across the screen</sub></td>
  </tr>
  <tr>
    <td width="33%" align="center"><img src="assets/style-web.png" width="100%" alt="Web"/><br/><sub><strong>Web</strong> — spider-web thread per word</sub></td>
    <td width="33%" align="center"><img src="assets/style-constellation.png" width="100%" alt="Constellation"/><br/><sub><strong>Constellation</strong> — star pattern per lyric line</sub></td>
    <td width="33%" align="center"><img src="assets/style-departureboard.png" width="100%" alt="Departure Board"/><br/><sub><strong>Departure Board</strong> — split-flap mechanical clatter</sub></td>
  </tr>
  <tr>
    <td width="33%" align="center"><img src="assets/style-score.png" width="100%" alt="Score"/><br/><sub><strong>Score</strong> — musical staff sized by duration</sub></td>
    <td width="33%" align="center"><img src="assets/style-highlighter.png" width="100%" alt="Highlighter"/><br/><sub><strong>Highlighter</strong> — marker swipe across a printed card</sub></td>
    <td width="33%" align="center"><img src="assets/style-receipt.png" width="100%" alt="Receipt"/><br/><sub><strong>Receipt</strong> — curling thermal till printout</sub></td>
  </tr>
</table>

### Phone screens (6)

<table>
  <tr>
    <td width="33%" align="center"><img src="assets/style-messages.png" width="100%" alt="Messages"/><br/><sub><strong>Messages</strong> — live chat thread bubbles</sub></td>
    <td width="33%" align="center"><img src="assets/style-money.png" width="100%" alt="Money"/><br/><sub><strong>Money</strong> — card & payment alert stream</sub></td>
    <td width="33%" align="center"><img src="assets/style-notifications.png" width="100%" alt="Notifications"/><br/><sub><strong>Notifications</strong> — lock-screen alert stacks</sub></td>
  </tr>
  <tr>
    <td width="33%" align="center"><img src="assets/style-map.png" width="100%" alt="Map"/><br/><sub><strong>Map</strong> — turn-by-turn MapKit walk dropping pins</sub></td>
    <td width="33%" align="center"><img src="assets/style-calendar.png" width="100%" alt="Calendar"/><br/><sub><strong>Calendar</strong> — day planner filled by each line</sub></td>
    <td width="33%" align="center"><img src="assets/style-voicememo.png" width="100%" alt="Voice Memo"/><br/><sub><strong>Voice Memo</strong> — live waveform recording view</sub></td>
  </tr>
</table>

---

## Install

Download prebuilt releases directly from **[GitHub Releases](https://github.com/rajadityaaa23/sonic-app/releases/latest)**:

| Platform | Download | Notes |
| :--- | :--- | :--- |
| **macOS 27+ (Universal)** | **[Download `Sonic-macOS.dmg`](https://github.com/rajadityaaa23/sonic-app/releases/latest/download/Sonic-macOS.dmg)** | Universal (`arm64` + `x86_64`) Liquid Glass build. Drag `Sonic.app` into `Applications`. First launch: right-click → Open or **System Settings → Privacy & Security → Open Anyway**. |
| **Windows 10/11 (x64)** | **[Download `Sonic-Windows-x64.exe`](https://github.com/rajadityaaa23/sonic-app/releases/latest/download/Sonic-Windows-x64.exe)** | Standalone native Rust + Win32 + Direct2D lyrics overlay with SMTC detection, LRCLIB synced lyrics, blurred album backdrop, and system tray controls. See [Code signing policy](#code-signing-policy). *(Current releases are unsigned: SmartScreen → **More info → Run anyway**.)* |
| **Both Devices (Install Guide)** | **[Download `Sonic-Install-Guide.zip`](https://github.com/rajadityaaa23/sonic-app/releases/latest/download/Sonic-Install-Guide.zip)** | Zip archive containing full step-by-step installation instructions for both macOS and Windows ([`docs/INSTALL.md`](docs/INSTALL.md)). |

### macOS (27+)

**Build from source (macOS 27+ — pass `SONIC_UNIVERSAL=1` for `arm64` + `x86_64`):**

```bash
git clone https://github.com/rajadityaaa23/sonic-app.git
cd sonic-app
./build.sh
open build/Sonic.app
```

`./build.sh` automatically fetches Sparkle 2.10.1 (SHA-256 verified), compiles `Sources/*.swift` with `swiftc`, bundles the **Sonic** icon, menu-bar mark, and release notes, signs the app bundle, and runs `Sonic --self-check` to confirm everything passes before finishing.

### Windows Overlay (Rust + Win32 + Direct2D/DirectWrite)

Sonic for Windows is a working, ultra-low-RAM desktop lyrics overlay in [`windows/`](windows/README.md) featuring:

- **Automatic media detection** via Windows SMTC (Spotify, Apple Music, browsers, and any SMTC-compatible player)
- **Time-synced lyrics** fetched over HTTPS from LRCLIB (preferring `syncedLyrics`, falling back to `plainLyrics`) with a bounded LRU + negative cache
- **Blurred, foggy album-cover backdrop** decoded with WIC, downscaled (`≤256 px`), and rendered with Direct2D/DirectWrite
- **Click-through always-on-top overlay** with Desktop Overlay & Ambient Fullscreen modes, smooth crossfades, and ~0% CPU when paused/idle
- **System tray icon** with Show/Hide Overlay, Ambient Fullscreen mode switch, Album Cover Backdrop toggle, Reset Position, and Quit

Build from source:

```powershell
cd windows
cargo test --release
cargo build --release
.\target\release\sonic.exe --self-check
```

> **Note:** On Windows, the secure `Winlogon` lock-screen desktop isolates system UI from third-party windows. Sonic for Windows runs as a click-through always-on-top desktop overlay.

### Uninstallation

- **macOS:** Quit **Sonic** from the menu bar and move `Sonic.app` from **Applications** to the Trash.
- **Windows:** Right-click the **Sonic** system tray icon → **Quit**, then delete `Sonic-Windows-x64.exe` (and optionally remove `%LOCALAPPDATA%\Sonic\` to clear saved preferences and logs).

---

## Walkthrough Guide

Follow this step-by-step guide to go from download to live, word-by-word synced lyrics with **Spotify**, **Apple Music**, or **YouTube / YouTube Music** in Google Chrome (no browser extension required).

### Step 1 — Install & Launch Sonic

1. Download **`Sonic-macOS.dmg`** from [GitHub Releases](https://github.com/rajadityaaa23/sonic-app/releases/latest/download/Sonic-macOS.dmg) (or build from source with `./build.sh`).
2. Drag **`Sonic.app`** into your **Applications** folder.
3. On first launch, right-click **`Sonic.app` → Open** (or allow it under **System Settings → Privacy & Security → Open Anyway**).
4. Sonic appears in your menu bar and opens the **Sonic Studio** window.

<p align="center">
  <img src="assets/window.png" alt="Step 1 — Sonic Studio main window showing the Liquid Glass Effects view" width="100%"/>
</p>

### Step 2 — Connect Your Music Player

Open **Players & Sync** in the floating Liquid Glass sidebar. You'll see live status cards for **Spotify**, **Apple Music**, and **YouTube** (Google Chrome), plus the global **Timing & Sync** slider and the dedicated **YouTube Setup** section.

- **Spotify / Apple Music:** Open the app, click **Allow** when macOS asks for Automation permission, and play a song.
- **YouTube / YouTube Music (Google Chrome):** No browser extension needed — continue to **Step 3** below.

<p align="center">
  <img src="assets/guide-connections.png" alt="Step 2 — Players & Sync page with Spotify, Apple Music, YouTube cards, Timing & Sync, and YouTube Setup" width="100%"/>
</p>

### Step 3 — Set Up & Verify YouTube (Google Chrome)

Switch to the **YouTube** section inside **Players & Sync**.

1. **Open Google Chrome** (Sonic uses native macOS AppleScript — no extension required).
2. In Chrome's top macOS menu bar, enable:
   **View › Developer › Allow JavaScript from Apple Events** *(one-time toggle — Chrome remembers it)*.
3. When macOS prompts for Automation permission, click **Allow** (or enable **Google Chrome** under **Sonic** in **System Settings › Privacy & Security › Automation**).
4. Open a track on **`https://music.youtube.com`** or a regular **`https://www.youtube.com/watch?v=…`** video.
5. Click **Verify Now** inside Sonic to run the live 5-step verification check.

<p align="center">
  <img src="assets/guide-youtube-setup.png" alt="Step 3 — In-app YouTube Setup & Live Verification screen showing the 5-step diagnostic checklist and raw diagnostic details" width="100%"/>
</p>

| Check | What it verifies | Common fix |
| :--- | :--- | :--- |
| **1. Google Chrome installed** | Confirms `com.google.Chrome` exists on your Mac | Install Google Chrome |
| **2. Google Chrome running** | Confirms Chrome is currently open | Click **Chrome** |
| **3. macOS Automation permission** | Confirms Sonic can send Apple Events to Chrome | Allow prompt or toggle ON in **Privacy & Security › Automation** (`-1743` = denied, `-1744` = not asked yet) |
| **4. Allow JavaScript from Apple Events** | Verifies Chrome allows AppleScript JS on a real open tab | Enable **View › Developer › Allow JavaScript from Apple Events** (fixes error `12`) |
| **5. YouTube / YouTube Music playback** | Reads live track title, artist, duration, and playback position | Open `music.youtube.com` or `youtube.com/watch?v=…` (Shorts and active ads are skipped automatically) |

> **Player priority rule:** Sonic follows whichever player is currently playing. If multiple players are playing at the same time, priority is **Spotify → Apple Music → YouTube**.

### Step 4 — Pick a Style, Customize Lock Screen & Typography

Once your player is connected, customize how lyrics appear:

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/window-clock.png" alt="Lock Screen settings with album cover backdrop, particles, and 10 clocks" width="100%"/><br/>
      <sub><strong>Lock Screen</strong> — toggle the Album Cover Backdrop, tune visibility, blur &amp; particles, and choose from 10 clocks.</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/window-size.png" alt="Appearance settings with typeface, scale, colour sync, and flow" width="100%"/><br/>
      <sub><strong>Appearance</strong> — pick a typeface, adjust scale, sync colours from album art, and configure lyric flow.</sub>
    </td>
  </tr>
</table>

### Step 5 — Quick Troubleshooting

- **Error `12` in YouTube Setup:** Chrome's **View › Developer › Allow JavaScript from Apple Events** toggle is off. Turn it on once and click **Verify Now**.
- **Error `-1743` (Automation denied):** Open **System Settings › Privacy & Security › Automation** and enable **Google Chrome** (or Spotify / Apple Music) under **Sonic**.
- **Error `-1744` (needs consent):** Click **Reset Permission** in **YouTube Setup** so macOS prompts again.
- **No lyrics on a YouTube Short or ad:** Sonic intentionally ignores `/shorts/` URLs, home/browse pages, and active ads (`.ad-showing` / `.ad-interrupting`).
- **0 open Chrome windows:** Open a Chrome window with a YouTube tab so Sonic can verify JavaScript execution accurately.

---

## Developer Tools & CLI

Sonic includes headless diagnostic commands built right into the app binary — ideal for testing lyrics, inspecting styles, or regenerating screenshots without playing music:

```bash
# Run the built-in self-check suite
build/Sonic.app/Contents/MacOS/Sonic --self-check

# Look up synced lyrics for any track
build/Sonic.app/Contents/MacOS/Sonic --lyrics "Artist" "Song Title" 210

# Render a single style frame at a specific timestamp (seconds)
build/Sonic.app/Contents/MacOS/Sonic --render "Departure Board" out.png 11.4

# Render the gallery window or popover offscreen (views: effects, appearance, lockscreen, players, features, settings, menubar, whatsnew, onboarding*)
build/Sonic.app/Contents/MacOS/Sonic --render-gallery out.png lockscreen

# Render a single shelf tile
build/Sonic.app/Contents/MacOS/Sonic --render-tile "Aeroplane" tile.png
```

Regenerate brand assets from the repository root:

```bash
# README banner (1600×640) & GitHub social preview (1280×640)
swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 design/banner/banner.swift -o /tmp/sonic-banner
/tmp/sonic-banner && rm -f /tmp/sonic-banner

# macOS DMG installer background
swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 design/dmg/dmg_background.swift -o /tmp/sonic-dmg-bg
/tmp/sonic-dmg-bg && tiffutil -cathidpicheck /tmp/dmg-bg.png /tmp/dmg-bg@2x.png -out Resources/DMGBackground.tiff
rm -f /tmp/sonic-dmg-bg /tmp/dmg-bg.png /tmp/dmg-bg@2x.png
```

---

## Architecture at a Glance

<p align="center">
  <img src="assets/diagrams/architecture.svg" alt="Sonic architecture diagram" width="100%"/>
</p>

## Brand Identity

<p align="center">
  <img src="assets/diagrams/palette.svg" alt="Sonic frosted liquid-glass palette" width="100%"/>
</p>

---

## Documentation

- **[docs/STYLES.md](docs/STYLES.md)** — Detailed breakdown of all 24 lyric styles, categories, footprints, and demo timing.
- **[docs/DESIGN.md](docs/DESIGN.md)** — Sonic visual identity: frosted-S liquid glass, Obsidian/Aurora palette, typography, Album Cover Backdrop, and 10 Clock Styles.
- **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** — Deep dive into the macOS SwiftUI engine, lock-screen rendering, lyrics pipeline, artwork colour sync, and Windows Rust companion.
- **[windows/README.md](windows/README.md)** — Build instructions and design goals for Sonic on Windows.
- **[CHANGELOG.md](CHANGELOG.md)** — Release history and changelog.

---

## Code signing policy

Free code signing provided by [SignPath.io](https://signpath.io/), certificate by [SignPath Foundation](https://signpath.org/). *(Application pending; current releases are unsigned.)*

### Team roles

- Committers and reviewers: [rajadityaaa23](https://github.com/rajadityaaa23) (sole maintainer)
- Approvers: [rajadityaaa23](https://github.com/rajadityaaa23)

### Privacy policy

Sonic has no user accounts, no cookies, no analytics, and no telemetry. All lyric animations, album-cover processing, and clock rendering run locally on your device. For the full list of outbound HTTPS endpoints and what data is sent, see [Privacy & Security](#privacy--security).

---

## Privacy & Security

- **Local-first rendering:** All lyrics animations, album-cover blurring, and clock rendering run 100% locally on your GPU/CPU.
- **No accounts, cookies, or telemetry:** Sonic has no analytics SDK, no tracking, no cookies, and no sign-in requirement.
- **Outbound network requests (HTTPS only):**
  - **Windows (`windows/src/`):**
    - **LRCLIB** (`https://lrclib.net/api/get`, `https://lrclib.net/api/search`) — sends the current track's title, artist, and duration to fetch time-synced lyrics.
    - **GitHub Releases API** (`https://api.github.com/`) — checks for newer releases of `rajadityaaa23/sonic-app`.
  - **macOS (`Sources/`):**
    - **NetEase Cloud Music** (`https://music.163.com/api/search/get`, `https://music.163.com/api/song/lyric/v1`) — sends the current track's title, artist, and duration to fetch time-synced lyrics.
    - **LRCLIB** (`https://lrclib.net/api/search`) — fallback lyric search using the current track's title, artist, and duration.
    - **Player-provided album artwork URLs (HTTPS only)** — fetched via an ephemeral `URLSession` (e.g., Spotify CDN hosts) to extract palette colours and render the blurred backdrop.
    - **GitHub Releases** (`https://github.com/rajadityaaa23/sonic-app/releases/latest/download/appcast.xml`) — checked at runtime by Sparkle for app updates.
- **Build-time dependency verification & runtime updates:** At **build time**, `build.sh` verifies the Sparkle 2.10.1 framework download against its pinned SHA-256 checksum. At **runtime**, macOS update checks use Sparkle with EdDSA signature verification (`SUPublicEDKey` in `Info.plist`), while Windows only checks GitHub Releases for a newer version link and never auto-downloads or auto-executes binaries.
- **Minimal permissions:** On macOS, requests Automation permission only for the music player you choose (Spotify, Apple Music, or Google Chrome for YouTube / YouTube Music).

---

## License & Inspiration

Sonic is released under the **[MIT License](LICENSE)**.

Sonic is a **free and open-source alternative inspired by the Needle app**, reimagined with a frosted liquid-glass identity, 24 kinetic lyric styles, full-bleed album-cover lock-screen backdrops, 10 live clocks, and a lightweight Rust companion for Windows.
