# Sonic for Windows

Native, ultra-low-RAM Windows lyrics overlay written in Rust + Win32 + Direct2D/DirectWrite + WIC + WinHTTP + SMTC (zero Chromium/Electron overhead, zero extra Rust crates).

## Features

- **Windows SMTC detection:** Reads track title, artist, album, playback state, timeline (`position`, `duration`, `LastUpdatedTime`), and album artwork from Spotify, Apple Music, or browsers on a dedicated MTA background thread.
- **LRCLIB synced lyrics:** Fetches time-synced LRC lyrics over HTTPS via native WinHTTP (`/api/get` with `/api/search` fallback, preferring `syncedLyrics` and falling back to `plainLyrics`), supports multiple timestamps per line and `[offset:+/-ms]`, and uses a bounded 8-track LRU cache with negative-cache TTL.
- **Blurred, foggy album-cover backdrop:** Decodes artwork off the UI thread via WIC, downscales to at most `256px` on its longest edge (`~256 KB`), applies clamped separable blur, converts to premultiplied BGRA, and renders with smooth crossfade and foggy liquid-glass gradients.
- **Click-through always-on-top overlay:** Layered `WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE` window rendered via `ID2D1DCRenderTarget` + 32-bit DIB section + `UpdateLayeredWindow`, supporting both Desktop Overlay and Ambient Fullscreen modes.
- **System tray controls:** Left-click toggles overlay visibility; right-click opens a menu with **Show/Hide Overlay**, **Ambient Fullscreen** mode switch, **Album Cover Backdrop** toggle, **Reset Position**, and **Quit**.
- **~0% idle CPU:** Animation timer runs only while playing or fading and stops immediately when paused or hidden.

## Build & Self-Check

On **Windows**:
```powershell
cd windows
cargo test --release
cargo build --release
$p = Start-Process -FilePath ".\target\release\sonic.exe" -ArgumentList "--self-check" -Wait -PassThru -NoNewWindow
if ($p.ExitCode -ne 0) { throw "self-check failed" }
```

On **macOS / Linux** (runs cross-platform core tests and self-check without Win32):
```bash
cd windows
cargo test
cargo run -- --self-check
```

## Notes

- **Windows lock-screen note:** Windows isolates its real lock screen on the secure `Winlogon` desktop, so third-party apps cannot draw transparently over it like macOS SkyLight. Sonic for Windows runs as a click-through always-on-top desktop overlay.
