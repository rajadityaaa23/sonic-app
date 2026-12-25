# Sonic — Installation Guide (macOS & Windows)

Sonic brings word-by-word, time-synced lyrics and atmospheric album-cover visuals to **macOS** and **Windows**.

All official downloads are published separately on GitHub Releases:
https://github.com/rajadityaaa23/sonic-app/releases/latest

| Platform | Download File | Description |
| :--- | :--- | :--- |
| **macOS 27+ (Universal: Apple Silicon & Intel)** | `Sonic-<version>.dmg` | Drag-and-drop macOS installer disk image |
| **Windows 10/11 (x64)** | `Sonic-Windows-x64.exe` | Standalone native Rust + Win32 + Direct2D executable |
| **Both Devices (Guide Archive)** | `Sonic-Install-Guide.zip` | This installation guide for both macOS and Windows |

---

## 1. Install on macOS (macOS 27+ / Universal: Apple Silicon & Intel)

### Steps

1. Go to https://github.com/rajadityaaa23/sonic-app/releases/latest and download **`Sonic-<version>.dmg`**.
2. Double-click the downloaded `.dmg` file to open it.
3. Drag **`Sonic.app`** into the **`Applications`** folder shortcut inside the disk image window.
4. Eject the Sonic disk image and open **Sonic** from **Applications** (or Spotlight).

### First-Launch Gatekeeper Notice (Important)

Because this community build is self-signed (not notarized with a paid Apple Developer certificate), macOS may say:

> *"Sonic" cannot be opened because Apple cannot check it for malicious software.*

To allow it once:

1. Click **Done** (or **OK**).
2. Open **System Settings → Privacy & Security**.
3. Scroll down to the Security section and click **Open Anyway** next to **Sonic**.
4. Confirm by clicking **Open**.

Alternatively, run this once in Terminal after moving `Sonic.app` to `/Applications`:

```bash
xattr -cr /Applications/Sonic.app
open /Applications/Sonic.app
```

### Music Player Permissions (macOS)

When prompted, allow **Sonic** to control **Spotify** and/or **Apple Music** under **System Settings → Privacy & Security → Automation**. Sonic only reads the current track and playback timestamp to sync lyrics locally.

### Build from Source (macOS)

```bash
git clone https://github.com/rajadityaaa23/sonic-app.git
cd sonic-app
./build.sh
open build/Sonic.app
```

---

## 2. Install on Windows (Windows 10 / 11, x64)

### Features

- **Windows SMTC integration** — automatically detects track, artist, playback state, position, and album artwork from Spotify, Apple Music, or browsers.
- **Time-synced lyrics** — fetched from LRCLIB over HTTPS (preferring `syncedLyrics`, falling back to `plainLyrics`) with multi-timestamp LRC support, `[offset]` handling, and a bounded 8-track LRU + negative cache.
- **Blurred, foggy album-cover backdrop** — decoded via WIC, downscaled to `≤256 px`, and composited smoothly via Direct2D/DirectWrite onto a click-through always-on-top layered window.
- **System tray controls** — left-click to show/hide the overlay; right-click for **Hide/Show Overlay**, **Ambient Fullscreen**, **Album Cover Backdrop**, **Reset Position**, and **Quit**.
- **Low RAM & ~0% idle CPU** — animation timer runs only while playing or fading and stops completely when paused or hidden.

### Steps

1. Go to https://github.com/rajadityaaa23/sonic-app/releases/latest and download **`Sonic-Windows-x64.exe`**.
2. Save it to a folder of your choice (for example, `C:\Program Files\Sonic\` or your Desktop).
3. Double-click **`Sonic-Windows-x64.exe`** to launch it — no console window will appear, and the Sonic icon will appear in your system tray.

> **Optional verification (PowerShell):**
> ```powershell
> $p = Start-Process -FilePath ".\Sonic-Windows-x64.exe" -ArgumentList "--self-check" -Wait -PassThru -NoNewWindow
> $p.ExitCode  # 0 means passed
> ```

### First-Launch SmartScreen Notice (Important)

Because the Windows binary is not code-signed with a paid EV certificate, Windows Defender SmartScreen may display *"Windows protected your PC"*:

1. Click **More info**.
2. Click **Run anyway**.

### Windows Lock-Screen Note

Windows isolates its secure lock screen on the `Winlogon` desktop, so third-party apps cannot draw transparently over it like macOS does. On Windows, Sonic runs as a **click-through always-on-top desktop overlay**, driven by Windows **SMTC** (System Media Transport Controls), **Direct2D/DirectWrite**, and **WinHTTP** for low RAM and ~0% idle CPU.

### Build from Source (Windows)

Requires Rust (`https://rustup.rs`):

```powershell
git clone https://github.com/rajadityaaa23/sonic-app.git
cd sonic-app\windows
cargo test --release
cargo build --release --target x86_64-pc-windows-msvc
.\target\x86_64-pc-windows-msvc\release\sonic.exe --self-check
```

---

## 3. Uninstallation

- **macOS:** Quit **Sonic** from the menu bar, then drag **`Sonic.app`** from **`Applications`** to the Trash.
- **Windows:** Right-click the **Sonic** icon in the system tray and choose **Quit**, then delete **`Sonic-Windows-x64.exe`**. Optionally delete `%LOCALAPPDATA%\Sonic\` to remove saved preferences (`config.json`) and logs (`sonic.log`).

---

## 4. Troubleshooting

- **macOS says the app is damaged or cannot be opened:** Run `xattr -cr /Applications/Sonic.app` in Terminal and open it again.
- **No lyrics appearing:** Make sure a song is actively playing in Spotify or Apple Music (macOS) or any SMTC-compatible media player (Windows). Check Automation permissions on macOS.
- **Windows startup / missing runtime:** `Sonic-Windows-x64.exe` statically links the MSVC C runtime, so no separate Visual C++ Redistributable is needed. On launch (or when clicking the system tray icon with no music playing), Sonic briefly shows a **SONIC • READY** card. If startup fails, Sonic displays an error popup and writes details to `%LOCALAPPDATA%\Sonic\sonic.log`.
- **Windows settings & updates:** Preferences (`config.json`, including saved drag position offset) are stored in `%LOCALAPPDATA%\Sonic\`. Right-click the Sonic tray icon to toggle modes, use **Drag Position** / **Lock Position** to move the overlay anywhere, or open an available update when a newer GitHub Release is published.
- **Check file integrity:** Compare your download's SHA-256 hash against `SHA256SUMS.txt` on the GitHub Release page:
  - macOS: `shasum -a 256 Sonic-<version>.dmg`
  - Windows (PowerShell): `Get-FileHash Sonic-Windows-x64.exe -Algorithm SHA256`

---

## 5. Code signing policy

Free code signing provided by [SignPath.io](https://signpath.io/), certificate by [SignPath Foundation](https://signpath.org/). *(Application pending; current releases are unsigned.)*

### Team roles

- Committers and reviewers: [rajadityaaa23](https://github.com/rajadityaaa23) (sole maintainer)
- Approvers: [rajadityaaa23](https://github.com/rajadityaaa23)

### Privacy policy

Sonic has no user accounts, no cookies, no analytics, and no telemetry. All lyric animations, album-cover processing, and clock rendering run locally on your device. Sonic only makes the following outbound HTTPS requests to provide core functionality:

- **Windows (`windows/src/`):**
  - **LRCLIB** (`https://lrclib.net/`) — sends the current track's title, artist, and duration to `/api/get` and `/api/search` to fetch time-synced lyrics.
  - **GitHub Releases API** (`https://api.github.com/`) — checks for newer releases of `rajadityaaa23/sonic-app`.
- **macOS (`Sources/`):**
  - **NetEase Cloud Music** (`https://music.163.com/`) — sends the current track's title, artist, and duration to `/api/search/get` and `/api/song/lyric/v1` to fetch time-synced lyrics.
  - **LRCLIB** (`https://lrclib.net/`) — fallback lyric search (`/api/search`) using the current track's title, artist, and duration.
  - **Player-provided album artwork URLs (HTTPS only)** — fetched via an ephemeral `URLSession` (e.g., Spotify CDN hosts) to extract palette colours and render the blurred backdrop.
  - **GitHub Releases** (`https://github.com/rajadityaaa23/sonic-app/releases/latest/download/appcast.xml`) — checked by Sparkle for app updates.

---

## 6. License & Links

- Repository: https://github.com/rajadityaaa23/sonic-app
- Releases: https://github.com/rajadityaaa23/sonic-app/releases/latest
- License: MIT (see `LICENSE`)
