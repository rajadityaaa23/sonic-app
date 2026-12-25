use std::cell::RefCell;
use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use std::time::Instant;

use windows::core::{w, PCWSTR, Result};
use windows::Win32::Foundation::{COLORREF, HWND, LPARAM, LRESULT, POINT, RECT, SIZE, WPARAM};
use windows::Win32::Graphics::Direct2D::Common::{
    D2D1_ALPHA_MODE_PREMULTIPLIED, D2D1_COLOR_F, D2D1_GRADIENT_STOP, D2D1_PIXEL_FORMAT,
    D2D_POINT_2F, D2D_RECT_F, D2D_SIZE_U,
};
use windows::Win32::Graphics::Direct2D::{
    D2D1CreateFactory, ID2D1Bitmap, ID2D1DCRenderTarget, ID2D1Factory, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR,
    D2D1_BITMAP_PROPERTIES, D2D1_DRAW_TEXT_OPTIONS_CLIP, D2D1_EXTEND_MODE_CLAMP,
    D2D1_FACTORY_TYPE_SINGLE_THREADED, D2D1_FEATURE_LEVEL_DEFAULT, D2D1_GAMMA_2_2,
    D2D1_LINEAR_GRADIENT_BRUSH_PROPERTIES, D2D1_RADIAL_GRADIENT_BRUSH_PROPERTIES,
    D2D1_RENDER_TARGET_PROPERTIES, D2D1_RENDER_TARGET_TYPE_DEFAULT, D2D1_RENDER_TARGET_USAGE_NONE,
    D2D1_ROUNDED_RECT,
};
use windows::Win32::Graphics::DirectWrite::{
    DWriteCreateFactory, IDWriteFactory, IDWriteTextFormat, DWRITE_FACTORY_TYPE_SHARED,
    DWRITE_FONT_STRETCH_NORMAL, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_WEIGHT_BOLD,
    DWRITE_FONT_WEIGHT_MEDIUM, DWRITE_FONT_WEIGHT_SEMI_BOLD, DWRITE_MEASURING_MODE_NATURAL,
    DWRITE_PARAGRAPH_ALIGNMENT_CENTER, DWRITE_TEXT_ALIGNMENT_CENTER, DWRITE_WORD_WRAPPING_WRAP,
};
use windows::Win32::Graphics::Dxgi::Common::DXGI_FORMAT_B8G8R8A8_UNORM;
use windows::Win32::Graphics::Gdi::{
    CreateCompatibleDC, CreateDIBSection, DeleteDC, DeleteObject, GetDC, GetMonitorInfoW,
    MonitorFromPoint, ReleaseDC, SelectObject, AC_SRC_ALPHA, AC_SRC_OVER, BITMAPINFO,
    BITMAPINFOHEADER, BI_RGB, BLENDFUNCTION, DIB_RGB_COLORS, HBITMAP, HDC, HGDIOBJ, MONITORINFO,
    MONITOR_DEFAULTTOPRIMARY,
};
use windows::Win32::System::Com::{CoInitializeEx, CoUninitialize, COINIT_APARTMENTTHREADED};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::UI::HiDpi::{
    GetDpiForWindow, SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2,
};
use windows::Win32::UI::Shell::{
    Shell_NotifyIconW, NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE, NOTIFYICONDATAW,
};
use windows::Win32::UI::WindowsAndMessaging::{
    AppendMenuW, CreateIconFromResourceEx, CreatePopupMenu, CreateWindowExW, DefWindowProcW,
    DestroyMenu, DestroyWindow, DispatchMessageW, GetCursorPos, GetMessageW, GetWindowLongW,
    GetWindowRect, KillTimer, LoadIconW, PostQuitMessage, RegisterClassW, RegisterWindowMessageW,
    SetForegroundWindow, SetTimer, SetWindowLongW, SetWindowPos, ShowWindow, TrackPopupMenu,
    TranslateMessage, UpdateLayeredWindow, GWL_EXSTYLE, HICON, HTCAPTION, HWND_TOPMOST,
    IDI_APPLICATION, MF_CHECKED, MF_SEPARATOR, MF_STRING, MF_UNCHECKED, MSG, SWP_FRAMECHANGED,
    SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, SWP_NOZORDER, SWP_SHOWWINDOW, SW_HIDE,
    SW_SHOWNOACTIVATE, TPM_BOTTOMALIGN, TPM_LEFTALIGN, TPM_RIGHTBUTTON, ULW_ALPHA, WM_APP,
    WM_COMMAND, WM_CONTEXTMENU, WM_DESTROY, WM_DISPLAYCHANGE, WM_DPICHANGED, WM_EXITSIZEMOVE,
    WM_LBUTTONUP, WM_NCHITTEST, WM_RBUTTONUP, WM_TIMER, WNDCLASSW, WS_EX_LAYERED,
    WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_TRANSPARENT, WS_POPUP,
};

use crate::config::AppConfig;
use crate::lyrics::{self, LyricLine};
use crate::media::{smtc, LyricsUpdate, MediaSnapshot, TrackInfo};
use crate::updater;

const WM_APP_MEDIA_UPDATE: u32 = WM_APP + 1;
const WM_APP_TRAY: u32 = WM_APP + 2;
const WM_APP_UPDATE_AVAILABLE: u32 = WM_APP + 3;

const TIMER_FRAME: usize = 1;
const TIMER_IDLE_FADE: usize = 2;

const FRAME_INTERVAL_MS: u32 = 33; // ~30 fps only while actively playing or fading
const TRAY_ICON_ID: u32 = 1;

const MENU_UPDATE_AVAILABLE: usize = 1000;
const MENU_TOGGLE_VISIBLE: usize = 1001;
const MENU_TOGGLE_FULLSCREEN: usize = 1002;
const MENU_TOGGLE_BACKDROP: usize = 1003;
const MENU_TOGGLE_REPOSITION: usize = 1006;
const MENU_RESET_POSITION: usize = 1004;
const MENU_QUIT: usize = 1005;

const CARD_RADIUS: f32 = 24.0;
const SONIC_ICO: &[u8] = include_bytes!("../Sonic.ico");

/// Extracts the best matching PNG-in-ICO entry (`target_px` square) and builds an `HICON`.
unsafe fn load_embedded_icon(target_px: u8) -> Option<HICON> {
    if SONIC_ICO.len() < 6 {
        return None;
    }
    let count = u16::from_le_bytes([SONIC_ICO[4], SONIC_ICO[5]]) as usize;
    if SONIC_ICO.len() < 6 + count * 16 || count == 0 {
        return None;
    }
    let mut best: Option<(usize, usize, i32)> = None;
    for i in 0..count {
        let e = 6 + i * 16;
        let w = if SONIC_ICO[e] == 0 { 256i32 } else { SONIC_ICO[e] as i32 };
        let size = u32::from_le_bytes([SONIC_ICO[e + 8], SONIC_ICO[e + 9], SONIC_ICO[e + 10], SONIC_ICO[e + 11]]) as usize;
        let offset = u32::from_le_bytes([SONIC_ICO[e + 12], SONIC_ICO[e + 13], SONIC_ICO[e + 14], SONIC_ICO[e + 15]]) as usize;
        if offset.saturating_add(size) > SONIC_ICO.len() || size == 0 {
            continue;
        }
        let dist = (w - target_px as i32).abs();
        if best.map(|b| dist < b.2).unwrap_or(true) {
            best = Some((offset, size, dist));
        }
    }
    let (offset, size, _) = best?;
    let slice = &SONIC_ICO[offset..offset + size];
    CreateIconFromResourceEx(
        slice,
        true,
        0x00030000,
        target_px as i32,
        target_px as i32,
        Default::default(),
    )
    .ok()
}

/// Computes normalized progress `[0.0, 1.0]` across the active lyric line using per-word timings.
fn active_line_progress(line: &LyricLine, pos_secs: f64) -> f32 {
    if let (Some(first), Some(last)) = (line.words.first(), line.words.last()) {
        let start = first.start_secs;
        let end = (last.start_secs + last.duration_secs.max(0.08)).max(start + 0.15);
        return ((pos_secs - start) / (end - start)).clamp(0.0, 1.0) as f32;
    }
    let dur = (line.end_secs - line.start_secs).max(0.25);
    ((pos_secs - line.start_secs) / dur).clamp(0.0, 1.0) as f32
}

struct DibSurface {
    mem_dc: HDC,
    bitmap: HBITMAP,
    old_obj: HGDIOBJ,
    width: i32,
    height: i32,
}

impl DibSurface {
    unsafe fn new(screen_dc: HDC, width: i32, height: i32) -> Result<Self> {
        let mem_dc = CreateCompatibleDC(screen_dc);
        let bmi = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: core::mem::size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: width,
                // Negative height produces a top-down 32-bit DIB matching Direct2D layout.
                biHeight: -height,
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let mut bits: *mut core::ffi::c_void = core::ptr::null_mut();
        let bitmap = CreateDIBSection(screen_dc, &bmi, DIB_RGB_COLORS, &mut bits, None, 0)?;
        let old_obj = SelectObject(mem_dc, bitmap);
        Ok(Self {
            mem_dc,
            bitmap,
            old_obj,
            width,
            height,
        })
    }
}

impl Drop for DibSurface {
    fn drop(&mut self) {
        unsafe {
            if !self.mem_dc.is_invalid() {
                if !self.old_obj.is_invalid() {
                    let _ = SelectObject(self.mem_dc, self.old_obj);
                }
                if !self.bitmap.is_invalid() {
                    let _ = DeleteObject(self.bitmap);
                }
                let _ = DeleteDC(self.mem_dc);
            }
        }
    }
}

struct BackdropImage {
    width: usize,
    height: usize,
    bgra: Vec<u8>,
    bitmap: Option<ID2D1Bitmap>,
}

struct AppState {
    hwnd: HWND,
    config: AppConfig,
    visible: bool,
    fullscreen: bool,
    repositioning: bool,

    // Placement & DPI
    dpi_scale: f32,
    win_x: i32,
    win_y: i32,
    win_w: i32,
    win_h: i32,

    // Media & lyrics state
    track: Option<TrackInfo>,
    lines: Vec<LyricLine>,
    lyrics_none_found: bool,

    // Animation & power state
    overlay_alpha: f32,
    target_alpha: f32,
    backdrop_fade: f32,
    frame_timer_active: bool,
    idle_timer_active: bool,
    last_frame_time: Instant,

    // Incoming worker queue & available update version
    queue: Arc<Mutex<VecDeque<MediaSnapshot>>>,
    update_available: Arc<Mutex<Option<String>>>,

    // Direct2D / DirectWrite / GDI resources
    _d2d_factory: ID2D1Factory,
    _dwrite_factory: IDWriteFactory,
    rt: ID2D1DCRenderTarget,
    surface: DibSurface,
    fmt_active: IDWriteTextFormat,
    fmt_side: IDWriteTextFormat,
    fmt_meta: IDWriteTextFormat,

    // Current & previous blurred backdrops (for smooth crossfade)
    source_artwork: Option<(usize, usize, Vec<u8>)>,
    current_backdrop: Option<BackdropImage>,
    prev_backdrop: Option<BackdropImage>,
}

thread_local! {
    static APP_STATE: RefCell<Option<AppState>> = const { RefCell::new(None) };
    static TASKBAR_CREATED_MSG: RefCell<u32> = const { RefCell::new(0) };
}

fn log_note(msg: &str) {
    if let Ok(base) = std::env::var("LOCALAPPDATA") {
        use std::io::Write;
        let dir = std::path::PathBuf::from(base).join("Sonic");
        let _ = std::fs::create_dir_all(&dir);
        if let Ok(mut f) = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(dir.join("sonic.log"))
        {
            let _ = writeln!(f, "{msg}");
        }
    }
}

fn to_wide_null(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

fn color(r: f32, g: f32, b: f32, a: f32) -> D2D1_COLOR_F {
    D2D1_COLOR_F { r, g, b, a }
}

fn rect_f(left: f32, top: f32, right: f32, bottom: f32) -> D2D_RECT_F {
    D2D_RECT_F {
        left,
        top,
        right,
        bottom,
    }
}

fn to_wide(s: &str) -> Vec<u16> {
    s.encode_utf16().collect()
}

fn compute_overlay_rect(pt: POINT, fullscreen: bool, dpi_scale: f32) -> (i32, i32, i32, i32) {
    unsafe {
        let monitor = MonitorFromPoint(pt, MONITOR_DEFAULTTOPRIMARY);
        let mut mi = MONITORINFO {
            cbSize: core::mem::size_of::<MONITORINFO>() as u32,
            ..Default::default()
        };
        let (work, full) = if GetMonitorInfoW(monitor, &mut mi).as_bool() {
            (mi.rcWork, mi.rcMonitor)
        } else {
            let r = RECT {
                left: 0,
                top: 0,
                right: 1920,
                bottom: 1080,
            };
            (r, r)
        };
        if fullscreen {
            let w = (full.right - full.left).max(400);
            let h = (full.bottom - full.top).max(300);
            return (full.left, full.top, w, h);
        }
        let s = dpi_scale.clamp(1.0, 3.0);
        let work_w = (work.right - work.left).max(400);
        let work_h = (work.bottom - work.top).max(300);

        let min_w = (480.0 * s).round() as i32;
        let max_w = (960.0 * s).round() as i32;
        let margin_x = (64.0 * s).round() as i32;
        let min_h = (176.0 * s).round() as i32;
        let max_h = (232.0 * s).round() as i32;
        let margin_bottom = (28.0 * s).round() as i32;

        let w = (work_w - margin_x).min(max_w).max(min_w.min(work_w));
        let h = (work_h / 5).min(max_h).max(min_h.min(work_h));
        let x = work.left + (work_w - w) / 2;
        let y = work.bottom - h - margin_bottom;
        (x, y, w, h)
    }
}

/// Applies anti-aliased rounded-corner masking directly to a premultiplied BGRA bitmap
/// (cover-scaled to match card aspect ratio) so Direct2D can draw rounded blurred covers
/// without `PushLayer` overhead.
fn prepare_rounded_backdrop_bgra(
    src_w: usize,
    src_h: usize,
    src_bgra: &[u8],
    card_w: i32,
    card_h: i32,
    radius_px: f32,
) -> (usize, usize, Vec<u8>) {
    let dst_w = (card_w.max(64) as usize).min(512);
    let aspect = (card_h as f32 / card_w.max(1) as f32).clamp(0.15, 2.0);
    let dst_h = ((dst_w as f32 * aspect).round() as usize).max(32);

    let src_aspect = src_w as f32 / src_h.max(1) as f32;
    let dst_aspect = dst_w as f32 / dst_h.max(1) as f32;

    // Cover-crop rectangle inside source image.
    let (crop_x, crop_y, crop_w, crop_h) = if src_aspect > dst_aspect {
        let cw = (src_h as f32 * dst_aspect).min(src_w as f32);
        ((src_w as f32 - cw) * 0.5, 0.0, cw, src_h as f32)
    } else {
        let ch = (src_w as f32 / dst_aspect).min(src_h as f32);
        (0.0, (src_h as f32 - ch) * 0.5, src_w as f32, ch)
    };

    let scale = dst_w as f32 / card_w.max(1) as f32;
    let r = (radius_px * scale).clamp(0.0, (dst_w.min(dst_h) as f32) * 0.5);
    let half_w = dst_w as f32 * 0.5;
    let half_h = dst_h as f32 * 0.5;

    let mut out = vec![0u8; dst_w * dst_h * 4];
    for y in 0..dst_h {
        let py = y as f32 + 0.5;
        let sy = (crop_y + (py / dst_h as f32) * crop_h)
            .clamp(0.0, (src_h.saturating_sub(1)) as f32);
        let y0 = sy.floor() as usize;
        let y1 = (y0 + 1).min(src_h.saturating_sub(1));
        let wy = sy - y0 as f32;

        let dy_sdf = (py - half_h).abs() - (half_h - r);
        for x in 0..dst_w {
            let px = x as f32 + 0.5;
            let dx_sdf = (px - half_w).abs() - (half_w - r);
            let outside_x = dx_sdf.max(0.0);
            let outside_y = dy_sdf.max(0.0);
            let inside = dx_sdf.max(dy_sdf).min(0.0);
            let sdf = (outside_x * outside_x + outside_y * outside_y).sqrt() + inside - r;
            let mask = (0.5 - sdf).clamp(0.0, 1.0);

            let di = (y * dst_w + x) * 4;
            if mask <= 0.001 {
                continue;
            }

            let sx = (crop_x + (px / dst_w as f32) * crop_w)
                .clamp(0.0, (src_w.saturating_sub(1)) as f32);
            let x0 = sx.floor() as usize;
            let x1 = (x0 + 1).min(src_w.saturating_sub(1));
            let wx = sx - x0 as f32;

            for c in 0..4 {
                let p00 = src_bgra[(y0 * src_w + x0) * 4 + c] as f32;
                let p10 = src_bgra[(y0 * src_w + x1) * 4 + c] as f32;
                let p01 = src_bgra[(y1 * src_w + x0) * 4 + c] as f32;
                let p11 = src_bgra[(y1 * src_w + x1) * 4 + c] as f32;
                let top = p00 + (p10 - p00) * wx;
                let bot = p01 + (p11 - p01) * wx;
                let v = top + (bot - top) * wy;
                out[di + c] = (v * mask).round().clamp(0.0, 255.0) as u8;
            }
        }
    }

    (dst_w, dst_h, out)
}

impl AppState {
    unsafe fn upload_bitmap(&self, img: &mut BackdropImage) {
        if img.bitmap.is_some() || img.width == 0 || img.height == 0 {
            return;
        }
        let props = D2D1_BITMAP_PROPERTIES {
            pixelFormat: D2D1_PIXEL_FORMAT {
                format: DXGI_FORMAT_B8G8R8A8_UNORM,
                alphaMode: D2D1_ALPHA_MODE_PREMULTIPLIED,
            },
            dpiX: 96.0,
            dpiY: 96.0,
        };
        let size = D2D_SIZE_U {
            width: img.width as u32,
            height: img.height as u32,
        };
        let pitch = (img.width * 4) as u32;
        if let Ok(bmp) = self
            .rt
            .CreateBitmap(size, Some(img.bgra.as_ptr().cast()), pitch, &props)
        {
            img.bitmap = Some(bmp);
        }
    }

    unsafe fn apply_snapshot(&mut self, snap: MediaSnapshot) {
        let was_playing = self.track.as_ref().map(|t| t.is_playing).unwrap_or(false);
        self.track = snap.track;
        let is_playing = self.track.as_ref().map(|t| t.is_playing).unwrap_or(false);

        if snap.artwork_changed {
            self.prev_backdrop = self.current_backdrop.take();
            let radius = if self.fullscreen { 0.0 } else { CARD_RADIUS * self.dpi_scale };
            self.source_artwork = snap.artwork_bgra;
            self.current_backdrop = self.source_artwork.as_ref().map(|(w, h, bgra)| {
                let (rw, rh, rounded) =
                    prepare_rounded_backdrop_bgra(*w, *h, bgra, self.win_w, self.win_h, radius);
                BackdropImage {
                    width: rw,
                    height: rh,
                    bgra: rounded,
                    bitmap: None,
                }
            });
            self.backdrop_fade = if self.config.reduce_motion { 1.0 } else { 0.0 };
        }

        match snap.lyrics_update {
            LyricsUpdate::Unchanged => {}
            LyricsUpdate::Loaded(lines) => {
                self.lines = lines;
                self.lyrics_none_found = false;
            }
            LyricsUpdate::NoneFound => {
                self.lines.clear();
                self.lyrics_none_found = true;
            }
        }

        if self.track.is_none() {
            self.target_alpha = 0.0;
            self.kill_idle_timer();
            self.ensure_frame_timer();
        } else if is_playing {
            self.kill_idle_timer();
            if self.visible {
                self.target_alpha = 1.0;
                let _ = ShowWindow(self.hwnd, SW_SHOWNOACTIVATE);
                self.ensure_frame_timer();
            }
        } else if was_playing && !is_playing {
            self.start_idle_timer();
            if self.visible {
                self.render();
            }
        } else if self.visible && self.overlay_alpha > 0.01 {
            self.render();
        }

        self.sync_timers_with_state();
    }

    unsafe fn ensure_frame_timer(&mut self) {
        if !self.frame_timer_active && self.visible {
            let _ = SetTimer(self.hwnd, TIMER_FRAME, FRAME_INTERVAL_MS, None);
            self.frame_timer_active = true;
            self.last_frame_time = Instant::now();
        }
    }

    unsafe fn kill_frame_timer(&mut self) {
        if self.frame_timer_active {
            let _ = KillTimer(self.hwnd, TIMER_FRAME);
            self.frame_timer_active = false;
        }
    }

    unsafe fn start_idle_timer(&mut self) {
        self.kill_idle_timer();
        let ms = (self.config.idle_fade_seconds.max(0.5) * 1000.0) as u32;
        let _ = SetTimer(self.hwnd, TIMER_IDLE_FADE, ms, None);
        self.idle_timer_active = true;
    }

    unsafe fn kill_idle_timer(&mut self) {
        if self.idle_timer_active {
            let _ = KillTimer(self.hwnd, TIMER_IDLE_FADE);
            self.idle_timer_active = false;
        }
    }

    unsafe fn sync_timers_with_state(&mut self) {
        if !self.visible {
            self.kill_frame_timer();
            self.kill_idle_timer();
            return;
        }
        if self.repositioning {
            self.kill_idle_timer();
            return;
        }
        let is_playing = self.track.as_ref().map(|t| t.is_playing).unwrap_or(false);
        let animating_alpha = (self.overlay_alpha - self.target_alpha).abs() > 0.005;
        let animating_backdrop = self.backdrop_fade < 0.999;

        if is_playing || animating_alpha || animating_backdrop {
            self.ensure_frame_timer();
        } else {
            self.kill_frame_timer();
            if self.overlay_alpha <= 0.005 {
                let _ = ShowWindow(self.hwnd, SW_HIDE);
            }
        }
    }

    unsafe fn on_frame_tick(&mut self) {
        let now = Instant::now();
        let dt = now
            .saturating_duration_since(self.last_frame_time)
            .as_secs_f32()
            .clamp(0.0, 0.25);
        self.last_frame_time = now;

        let alpha_speed = if self.config.reduce_motion { 10.0 } else { 4.2 };
        if self.overlay_alpha < self.target_alpha {
            self.overlay_alpha = (self.overlay_alpha + dt * alpha_speed).min(self.target_alpha);
        } else if self.overlay_alpha > self.target_alpha {
            self.overlay_alpha = (self.overlay_alpha - dt * alpha_speed).max(self.target_alpha);
        }

        if self.backdrop_fade < 1.0 {
            let fade_speed = if self.config.reduce_motion { 10.0 } else { 2.4 };
            self.backdrop_fade = (self.backdrop_fade + dt * fade_speed).min(1.0);
            if self.backdrop_fade >= 1.0 {
                self.prev_backdrop = None;
            }
        }

        self.render();
        self.sync_timers_with_state();
    }

    unsafe fn update_dpi_scale(&mut self, new_dpi: u32) {
        let new_scale = (new_dpi.max(96) as f32 / 96.0).clamp(1.0, 3.0);
        if (new_scale - self.dpi_scale).abs() < 0.01 {
            return;
        }
        self.dpi_scale = new_scale;
        if let Ok(fmt) = create_text_format(&self._dwrite_factory, 26.0 * new_scale, DWRITE_FONT_WEIGHT_BOLD) {
            self.fmt_active = fmt;
        }
        if let Ok(fmt) = create_text_format(&self._dwrite_factory, 16.5 * new_scale, DWRITE_FONT_WEIGHT_MEDIUM) {
            self.fmt_side = fmt;
        }
        if let Ok(fmt) = create_text_format(&self._dwrite_factory, 12.0 * new_scale, DWRITE_FONT_WEIGHT_SEMI_BOLD) {
            self.fmt_meta = fmt;
        }
        self.reset_position();
    }

    unsafe fn set_repositioning(&mut self, enabled: bool) {
        self.repositioning = enabled;
        let ex = GetWindowLongW(self.hwnd, GWL_EXSTYLE) as u32;
        let updated = if enabled {
            ex & !WS_EX_TRANSPARENT.0
        } else {
            ex | WS_EX_TRANSPARENT.0
        };
        SetWindowLongW(self.hwnd, GWL_EXSTYLE, updated as i32);
        let _ = SetWindowPos(
            self.hwnd,
            HWND_TOPMOST,
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED,
        );
        if enabled {
            self.visible = true;
            self.fullscreen = false;
            self.overlay_alpha = 1.0;
            self.target_alpha = 1.0;
            self.kill_idle_timer();
            let _ = ShowWindow(self.hwnd, SW_SHOWNOACTIVATE);
            self.render();
        } else {
            self.save_position_offset();
            if self.track.as_ref().map(|t| t.is_playing).unwrap_or(false) {
                self.kill_idle_timer();
            } else {
                self.start_idle_timer();
            }
            if self.visible {
                self.render();
            }
        }
        self.sync_timers_with_state();
    }

    unsafe fn save_position_offset(&mut self) {
        if self.fullscreen {
            return;
        }
        let mut rc = RECT::default();
        if GetWindowRect(self.hwnd, &mut rc).is_ok() {
            let cur_pt = POINT {
                x: (rc.left + rc.right) / 2,
                y: (rc.top + rc.bottom) / 2,
            };
            let (base_x, base_y, _, _) = compute_overlay_rect(cur_pt, false, self.dpi_scale);
            self.win_x = rc.left;
            self.win_y = rc.top;
            self.config.offset_x = rc.left - base_x;
            self.config.offset_y = rc.top - base_y;
            self.config.save();
        }
    }

    unsafe fn reset_position(&mut self) {
        let mut cursor = POINT::default();
        let _ = GetCursorPos(&mut cursor);
        let (base_x, base_y, w, h) = compute_overlay_rect(cursor, self.fullscreen, self.dpi_scale);
        let (x, y) = if self.fullscreen {
            (base_x, base_y)
        } else {
            (base_x + self.config.offset_x, base_y + self.config.offset_y)
        };

        let size_changed = w != self.win_w || h != self.win_h;
        if size_changed {
            let screen_dc = GetDC(None);
            let new_surface = DibSurface::new(screen_dc, w, h);
            let _ = ReleaseDC(None, screen_dc);
            let Ok(new_surface) = new_surface else {
                return;
            };
            self.surface = new_surface;
        }

        self.win_x = x;
        self.win_y = y;
        self.win_w = w;
        self.win_h = h;

        if size_changed {
            let radius = if self.fullscreen { 0.0 } else { CARD_RADIUS * self.dpi_scale };
            self.prev_backdrop = None;
            self.backdrop_fade = 1.0;
            self.current_backdrop = self.source_artwork.as_ref().map(|(sw, sh, bgra)| {
                let (rw, rh, prepared) =
                    prepare_rounded_backdrop_bgra(*sw, *sh, bgra, w, h, radius);
                BackdropImage {
                    width: rw,
                    height: rh,
                    bgra: prepared,
                    bitmap: None,
                }
            });
        }

        let _ = SetWindowPos(
            self.hwnd,
            HWND_TOPMOST,
            x,
            y,
            w,
            h,
            SWP_NOACTIVATE | if self.visible { SWP_SHOWWINDOW } else { Default::default() },
        );
        if self.visible {
            self.render();
        }
    }

    unsafe fn render(&mut self) {
        let bind_rect = RECT {
            left: 0,
            top: 0,
            right: self.win_w,
            bottom: self.win_h,
        };
        if self.rt.BindDC(self.surface.mem_dc, &bind_rect).is_err() {
            return;
        }

        let w = self.win_w as f32;
        let h = self.win_h as f32;
        let alpha = self.overlay_alpha.clamp(0.0, 1.0);

        self.rt.BeginDraw();
        self.rt.Clear(Some(&color(0.0, 0.0, 0.0, 0.0)));

        if alpha > 0.005 {
            let (card_rect, radius) = if self.fullscreen {
                (rect_f(0.0, 0.0, w, h), 0.0)
            } else {
                (rect_f(1.0, 1.0, w - 1.0, h - 1.0), CARD_RADIUS * self.dpi_scale)
            };
            let rounded = D2D1_ROUNDED_RECT {
                rect: card_rect,
                radiusX: radius,
                radiusY: radius,
            };

            // 1. Base translucent Obsidian card
            if let Ok(bg_brush) = self
                .rt
                .CreateSolidColorBrush(&color(0.06, 0.06, 0.11, 0.72 * alpha), None)
            {
                self.rt.FillRoundedRectangle(&rounded, &bg_brush);
            }

            // 2. Blurred album-cover backdrop (with crossfade)
            if self.config.album_backdrop {
                let bmp_opacity = (self.config.backdrop_opacity * 1.45).clamp(0.0, 0.92) * alpha;
                if self.backdrop_fade < 1.0 {
                    if let Some(mut prev) = self.prev_backdrop.take() {
                        self.upload_bitmap(&mut prev);
                        if let Some(ref bmp) = prev.bitmap {
                            self.rt.DrawBitmap(
                                bmp,
                                Some(&card_rect),
                                bmp_opacity * (1.0 - self.backdrop_fade),
                                D2D1_BITMAP_INTERPOLATION_MODE_LINEAR,
                                None,
                            );
                        }
                        self.prev_backdrop = Some(prev);
                    }
                }
                if let Some(mut cur) = self.current_backdrop.take() {
                    self.upload_bitmap(&mut cur);
                    if let Some(ref bmp) = cur.bitmap {
                        self.rt.DrawBitmap(
                            bmp,
                            Some(&card_rect),
                            bmp_opacity * self.backdrop_fade,
                            D2D1_BITMAP_INTERPOLATION_MODE_LINEAR,
                            None,
                        );
                    }
                    self.current_backdrop = Some(cur);
                }
            }

            // 3. Soft dark scrim + vertical fog gradient for crisp lyric legibility
            let fog_stops = [
                D2D1_GRADIENT_STOP {
                    position: 0.0,
                    color: color(0.06, 0.07, 0.13, 0.56 * alpha),
                },
                D2D1_GRADIENT_STOP {
                    position: 0.5,
                    color: color(0.05, 0.05, 0.10, 0.36 * alpha),
                },
                D2D1_GRADIENT_STOP {
                    position: 1.0,
                    color: color(0.04, 0.04, 0.09, 0.62 * alpha),
                },
            ];
            if let Ok(stops) = self.rt.CreateGradientStopCollection(
                &fog_stops,
                D2D1_GAMMA_2_2,
                D2D1_EXTEND_MODE_CLAMP,
            ) {
                let props = D2D1_LINEAR_GRADIENT_BRUSH_PROPERTIES {
                    startPoint: D2D_POINT_2F { x: 0.0, y: 0.0 },
                    endPoint: D2D_POINT_2F { x: 0.0, y: h },
                };
                if let Ok(brush) = self.rt.CreateLinearGradientBrush(&props, None, &stops) {
                    self.rt.FillRoundedRectangle(&rounded, &brush);
                }
            }

            // 4. Subtle misty radial highlight wisps
            let mist_stops = [
                D2D1_GRADIENT_STOP {
                    position: 0.0,
                    color: color(0.86, 0.90, 1.0, 0.14 * alpha),
                },
                D2D1_GRADIENT_STOP {
                    position: 1.0,
                    color: color(0.86, 0.90, 1.0, 0.0),
                },
            ];
            if let Ok(stops) = self.rt.CreateGradientStopCollection(
                &mist_stops,
                D2D1_GAMMA_2_2,
                D2D1_EXTEND_MODE_CLAMP,
            ) {
                let props = D2D1_RADIAL_GRADIENT_BRUSH_PROPERTIES {
                    center: D2D_POINT_2F {
                        x: w * 0.25,
                        y: h * 0.2,
                    },
                    gradientOriginOffset: D2D_POINT_2F { x: 0.0, y: 0.0 },
                    radiusX: w * 0.42,
                    radiusY: h * 0.85,
                };
                if let Ok(brush) = self.rt.CreateRadialGradientBrush(&props, None, &stops) {
                    self.rt.FillRoundedRectangle(&rounded, &brush);
                }
            }

            // 5. Hairline frosted glass border (desktop overlay mode only)
            if !self.fullscreen {
                if let Ok(border_brush) = self
                    .rt
                    .CreateSolidColorBrush(&color(1.0, 1.0, 1.0, 0.18 * alpha), None)
                {
                    self.rt.DrawRoundedRectangle(&rounded, &border_brush, 1.2, None);
                }
            }

            // 6. Lyrics & track metadata text
            self.render_text(w, h, alpha);
        }

        let _ = self.rt.EndDraw(None, None);

        // Present via UpdateLayeredWindow (ULW_ALPHA)
        let screen_dc = GetDC(None);
        let dst_pt = POINT {
            x: self.win_x,
            y: self.win_y,
        };
        let src_pt = POINT { x: 0, y: 0 };
        let size = SIZE {
            cx: self.win_w,
            cy: self.win_h,
        };
        let blend = BLENDFUNCTION {
            BlendOp: AC_SRC_OVER as u8,
            BlendFlags: 0,
            SourceConstantAlpha: 255,
            AlphaFormat: AC_SRC_ALPHA as u8,
        };
        let _ = UpdateLayeredWindow(
            self.hwnd,
            screen_dc,
            Some(&dst_pt),
            Some(&size),
            self.surface.mem_dc,
            Some(&src_pt),
            COLORREF(0),
            Some(&blend),
            ULW_ALPHA,
        );
        let _ = ReleaseDC(None, screen_dc);
    }

    unsafe fn render_text(&self, w: f32, h: f32, alpha: f32) {
        let s = self.dpi_scale;
        let pad_x = 34.0 * s;

        let Ok(brush_white) = self
            .rt
            .CreateSolidColorBrush(&color(0.97, 0.98, 1.0, 0.98 * alpha), None)
        else {
            return;
        };
        let Ok(brush_dim) = self
            .rt
            .CreateSolidColorBrush(&color(0.84, 0.87, 0.95, 0.56 * alpha), None)
        else {
            return;
        };
        let Ok(brush_meta) = self
            .rt
            .CreateSolidColorBrush(&color(0.82, 0.85, 0.94, 0.52 * alpha), None)
        else {
            return;
        };
        let Ok(brush_shadow) = self
            .rt
            .CreateSolidColorBrush(&color(0.0, 0.0, 0.0, 0.45 * alpha), None)
        else {
            return;
        };

        if self.repositioning {
            let meta_w = to_wide("DRAG TO MOVE  •  RIGHT-CLICK TRAY TO LOCK");
            self.rt.DrawText(
                &meta_w,
                &self.fmt_meta,
                &rect_f(pad_x, 12.0 * s, w - pad_x, 34.0 * s),
                &brush_meta,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
            let title_w = to_wide("Position Sonic");
            let title_rect = rect_f(pad_x, h * 0.28, w - pad_x, h * 0.64);
            self.rt.DrawText(
                &title_w,
                &self.fmt_active,
                &title_rect,
                &brush_white,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
            let sub_w = to_wide("Drag anywhere on this card, then choose Lock Position in the tray");
            self.rt.DrawText(
                &sub_w,
                &self.fmt_side,
                &rect_f(pad_x, h * 0.62, w - pad_x, h - 18.0 * s),
                &brush_dim,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
            return;
        }

        let Some(ref track) = self.track else {
            let meta_w = to_wide("SONIC  •  READY");
            self.rt.DrawText(
                &meta_w,
                &self.fmt_meta,
                &rect_f(pad_x, 12.0 * s, w - pad_x, 34.0 * s),
                &brush_meta,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
            let title_w = to_wide("Sonic");
            let title_rect = rect_f(pad_x, h * 0.28, w - pad_x, h * 0.64);
            self.rt.DrawText(
                &title_w,
                &self.fmt_active,
                &rect_f(
                    title_rect.left + 1.5 * s,
                    title_rect.top + 1.5 * s,
                    title_rect.right + 1.5 * s,
                    title_rect.bottom + 1.5 * s,
                ),
                &brush_shadow,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
            self.rt.DrawText(
                &title_w,
                &self.fmt_active,
                &title_rect,
                &brush_white,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
            let sub_w = to_wide("Play music in Spotify, Apple Music, or your browser");
            self.rt.DrawText(
                &sub_w,
                &self.fmt_side,
                &rect_f(pad_x, h * 0.62, w - pad_x, h - 18.0 * s),
                &brush_dim,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
            return;
        };

        let pos = track.extrapolated_position(Instant::now());
        let active_idx = lyrics::active_line_index(&self.lines, pos);

        // Top subtle track / artist eyebrow
        let meta = if track.artist.trim().is_empty() {
            track.title.clone()
        } else {
            format!("{}  •  {}", track.title, track.artist)
        };
        let meta_w = to_wide(&meta);
        self.rt.DrawText(
            &meta_w,
            &self.fmt_meta,
            &rect_f(pad_x, 12.0 * s, w - pad_x, 34.0 * s),
            &brush_meta,
            D2D1_DRAW_TEXT_OPTIONS_CLIP,
            DWRITE_MEASURING_MODE_NATURAL,
        );

        if self.lines.is_empty() {
            // Centered track title + artist fallback (instrumental / no synced lyrics / loading)
            let title_w = to_wide(&track.title);
            let title_rect = rect_f(pad_x, h * 0.30, w - pad_x, h * 0.66);
            self.rt.DrawText(
                &title_w,
                &self.fmt_active,
                &rect_f(
                    title_rect.left + 1.5 * s,
                    title_rect.top + 1.5 * s,
                    title_rect.right + 1.5 * s,
                    title_rect.bottom + 1.5 * s,
                ),
                &brush_shadow,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
            self.rt.DrawText(
                &title_w,
                &self.fmt_active,
                &title_rect,
                &brush_white,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );

            let sub = if self.lyrics_none_found {
                track.artist.as_str()
            } else {
                "Fetching synced lyrics…"
            };
            if !sub.is_empty() {
                let sub_w = to_wide(sub);
                self.rt.DrawText(
                    &sub_w,
                    &self.fmt_side,
                    &rect_f(pad_x, h * 0.64, w - pad_x, h - 18.0 * s),
                    &brush_dim,
                    D2D1_DRAW_TEXT_OPTIONS_CLIP,
                    DWRITE_MEASURING_MODE_NATURAL,
                );
            }
            return;
        }

        let (prev_text, cur_text, next_text) = match active_idx {
            None => (
                None,
                Some(self.lines[0].text.as_str()),
                self.lines.get(1).map(|l| l.text.as_str()),
            ),
            Some(i) => (
                i.checked_sub(1).and_then(|pi| self.lines.get(pi)).map(|l| l.text.as_str()),
                Some(self.lines[i].text.as_str()),
                self.lines.get(i + 1).map(|l| l.text.as_str()),
            ),
        };

        if let Some(prev) = prev_text {
            let pw = to_wide(prev);
            self.rt.DrawText(
                &pw,
                &self.fmt_side,
                &rect_f(pad_x, 38.0 * s, w - pad_x, h * 0.38),
                &brush_dim,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
        }

        if let Some(cur) = cur_text {
            let cw = to_wide(cur);
            let cur_rect = rect_f(pad_x, h * 0.33, w - pad_x, h * 0.72);
            self.rt.DrawText(
                &cw,
                &self.fmt_active,
                &rect_f(
                    cur_rect.left + 1.5 * s,
                    cur_rect.top + 1.5 * s,
                    cur_rect.right + 1.5 * s,
                    cur_rect.bottom + 1.5 * s,
                ),
                &brush_shadow,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );

            // Smooth word-by-word highlight sweep across the active lyric line.
            let progress = active_idx
                .and_then(|i| self.lines.get(i))
                .map(|line| active_line_progress(line, pos))
                .unwrap_or(0.0);
            let lead = (progress * 0.90 + 0.08).clamp(0.0, 1.0);
            let edge = (lead + 0.14).clamp(0.0, 1.0);
            let sweep_stops = [
                D2D1_GRADIENT_STOP {
                    position: 0.0,
                    color: color(1.0, 0.98, 0.97, 1.0 * alpha),
                },
                D2D1_GRADIENT_STOP {
                    position: lead,
                    color: color(1.0, 0.76, 0.56, 1.0 * alpha),
                },
                D2D1_GRADIENT_STOP {
                    position: edge,
                    color: color(0.88, 0.90, 0.98, 0.62 * alpha),
                },
                D2D1_GRADIENT_STOP {
                    position: 1.0,
                    color: color(0.84, 0.87, 0.95, 0.52 * alpha),
                },
            ];
            if let Ok(stops) = self.rt.CreateGradientStopCollection(
                &sweep_stops,
                D2D1_GAMMA_2_2,
                D2D1_EXTEND_MODE_CLAMP,
            ) {
                let props = D2D1_LINEAR_GRADIENT_BRUSH_PROPERTIES {
                    startPoint: D2D_POINT_2F { x: cur_rect.left, y: 0.0 },
                    endPoint: D2D_POINT_2F { x: cur_rect.right, y: 0.0 },
                };
                if let Ok(sweep_brush) = self.rt.CreateLinearGradientBrush(&props, None, &stops) {
                    self.rt.DrawText(
                        &cw,
                        &self.fmt_active,
                        &cur_rect,
                        &sweep_brush,
                        D2D1_DRAW_TEXT_OPTIONS_CLIP,
                        DWRITE_MEASURING_MODE_NATURAL,
                    );
                } else {
                    self.rt.DrawText(
                        &cw,
                        &self.fmt_active,
                        &cur_rect,
                        &brush_white,
                        D2D1_DRAW_TEXT_OPTIONS_CLIP,
                        DWRITE_MEASURING_MODE_NATURAL,
                    );
                }
            } else {
                self.rt.DrawText(
                    &cw,
                    &self.fmt_active,
                    &cur_rect,
                    &brush_white,
                    D2D1_DRAW_TEXT_OPTIONS_CLIP,
                    DWRITE_MEASURING_MODE_NATURAL,
                );
            }
        }

        if let Some(next) = next_text {
            let nw = to_wide(next);
            self.rt.DrawText(
                &nw,
                &self.fmt_side,
                &rect_f(pad_x, h * 0.68, w - pad_x, h - 14.0 * s),
                &brush_dim,
                D2D1_DRAW_TEXT_OPTIONS_CLIP,
                DWRITE_MEASURING_MODE_NATURAL,
            );
        }
    }
}

unsafe fn create_text_format(
    factory: &IDWriteFactory,
    size: f32,
    weight: windows::Win32::Graphics::DirectWrite::DWRITE_FONT_WEIGHT,
) -> Result<IDWriteTextFormat> {
    let fmt = factory.CreateTextFormat(
        w!("Segoe UI"),
        None,
        weight,
        DWRITE_FONT_STYLE_NORMAL,
        DWRITE_FONT_STRETCH_NORMAL,
        size,
        w!("en-us"),
    )?;
    let _ = fmt.SetTextAlignment(DWRITE_TEXT_ALIGNMENT_CENTER);
    let _ = fmt.SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_CENTER);
    let _ = fmt.SetWordWrapping(DWRITE_WORD_WRAPPING_WRAP);
    Ok(fmt)
}

unsafe fn add_tray_icon(hwnd: HWND) {
    let icon = load_embedded_icon(32)
        .or_else(|| LoadIconW(None, IDI_APPLICATION).ok())
        .unwrap_or_default();
    let mut nid = NOTIFYICONDATAW {
        cbSize: core::mem::size_of::<NOTIFYICONDATAW>() as u32,
        hWnd: hwnd,
        uID: TRAY_ICON_ID,
        uFlags: NIF_ICON | NIF_MESSAGE | NIF_TIP,
        uCallbackMessage: WM_APP_TRAY,
        hIcon: icon,
        ..Default::default()
    };
    let tip: Vec<u16> = "Sonic — Synced Lyrics".encode_utf16().collect();
    let copy_len = tip.len().min(nid.szTip.len() - 1);
    nid.szTip[..copy_len].copy_from_slice(&tip[..copy_len]);
    if !Shell_NotifyIconW(NIM_ADD, &nid).as_bool() {
        log_note("warning: Shell_NotifyIconW(NIM_ADD) returned FALSE");
    }
}

unsafe fn remove_tray_icon(hwnd: HWND) {
    let nid = NOTIFYICONDATAW {
        cbSize: core::mem::size_of::<NOTIFYICONDATAW>() as u32,
        hWnd: hwnd,
        uID: TRAY_ICON_ID,
        ..Default::default()
    };
    let _ = Shell_NotifyIconW(NIM_DELETE, &nid);
}

unsafe fn show_tray_menu(
    hwnd: HWND,
    visible: bool,
    fullscreen: bool,
    backdrop_on: bool,
    repositioning: bool,
    update_version: Option<&str>,
) {
    let Ok(menu) = CreatePopupMenu() else {
        return;
    };

    if let Some(ver) = update_version {
        let label = to_wide_null(&format!("Update to Sonic {ver}…"));
        let _ = AppendMenuW(menu, MF_STRING, MENU_UPDATE_AVAILABLE, PCWSTR(label.as_ptr()));
        let _ = AppendMenuW(menu, MF_SEPARATOR, 0, None);
    }

    let vis_label = if visible {
        w!("Hide Overlay")
    } else {
        w!("Show Overlay")
    };
    let _ = AppendMenuW(menu, MF_STRING, MENU_TOGGLE_VISIBLE, vis_label);

    let fs_flags = MF_STRING | if fullscreen { MF_CHECKED } else { MF_UNCHECKED };
    let _ = AppendMenuW(menu, fs_flags, MENU_TOGGLE_FULLSCREEN, w!("Ambient Fullscreen"));

    let bg_flags = MF_STRING | if backdrop_on { MF_CHECKED } else { MF_UNCHECKED };
    let _ = AppendMenuW(menu, bg_flags, MENU_TOGGLE_BACKDROP, w!("Album Cover Backdrop"));

    let drag_label = if repositioning {
        w!("Lock Position")
    } else {
        w!("Drag Position")
    };
    let drag_flags = MF_STRING | if repositioning { MF_CHECKED } else { MF_UNCHECKED };
    let _ = AppendMenuW(menu, drag_flags, MENU_TOGGLE_REPOSITION, drag_label);

    let _ = AppendMenuW(menu, MF_STRING, MENU_RESET_POSITION, w!("Reset Position"));
    let _ = AppendMenuW(menu, MF_SEPARATOR, 0, None);
    let _ = AppendMenuW(menu, MF_STRING, MENU_QUIT, w!("Quit"));

    let mut pt = POINT::default();
    let _ = GetCursorPos(&mut pt);
    // Required by Win32 so clicking outside the menu dismisses it cleanly.
    let _ = SetForegroundWindow(hwnd);
    let _ = TrackPopupMenu(
        menu,
        TPM_LEFTALIGN | TPM_BOTTOMALIGN | TPM_RIGHTBUTTON,
        pt.x,
        pt.y,
        0,
        hwnd,
        None,
    );
    let _ = DestroyMenu(menu);
}

extern "system" fn wnd_proc(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    unsafe {
        let taskbar_msg = TASKBAR_CREATED_MSG.with(|c| *c.borrow());
        if taskbar_msg != 0 && msg == taskbar_msg {
            add_tray_icon(hwnd);
            return LRESULT(0);
        }

        match msg {
            WM_APP_MEDIA_UPDATE => {
                APP_STATE.with(|cell| {
                    if let Some(state) = cell.borrow_mut().as_mut() {
                        let drained: Vec<MediaSnapshot> = match state.queue.lock() {
                            Ok(mut q) => q.drain(..).collect(),
                            Err(_) => Vec::new(),
                        };
                        for snap in drained {
                            state.apply_snapshot(snap);
                        }
                    }
                });
                LRESULT(0)
            }
            WM_NCHITTEST => {
                let dragging = APP_STATE.with(|cell| {
                    cell.borrow().as_ref().map(|s| s.repositioning).unwrap_or(false)
                });
                if dragging {
                    LRESULT(HTCAPTION as isize)
                } else {
                    DefWindowProcW(hwnd, msg, wparam, lparam)
                }
            }
            WM_EXITSIZEMOVE => {
                APP_STATE.with(|cell| {
                    if let Some(state) = cell.borrow_mut().as_mut() {
                        if state.repositioning {
                            state.save_position_offset();
                        }
                    }
                });
                LRESULT(0)
            }
            WM_APP_UPDATE_AVAILABLE => LRESULT(0),
            WM_DPICHANGED => {
                let new_dpi = (wparam.0 & 0xFFFF) as u32;
                APP_STATE.with(|cell| {
                    if let Some(state) = cell.borrow_mut().as_mut() {
                        state.update_dpi_scale(new_dpi);
                    }
                });
                LRESULT(0)
            }
            WM_DISPLAYCHANGE => {
                APP_STATE.with(|cell| {
                    if let Some(state) = cell.borrow_mut().as_mut() {
                        state.reset_position();
                    }
                });
                LRESULT(0)
            }
            WM_TIMER => {
                APP_STATE.with(|cell| {
                    if let Some(state) = cell.borrow_mut().as_mut() {
                        match wparam.0 {
                            TIMER_FRAME => state.on_frame_tick(),
                            TIMER_IDLE_FADE => {
                                state.kill_idle_timer();
                                state.target_alpha = 0.0;
                                state.ensure_frame_timer();
                            }
                            _ => {}
                        }
                    }
                });
                LRESULT(0)
            }
            WM_APP_TRAY => {
                let evt = (lparam.0 as u32) & 0xFFFF;
                if evt == WM_LBUTTONUP {
                    APP_STATE.with(|cell| {
                        if let Some(state) = cell.borrow_mut().as_mut() {
                            state.visible = !state.visible;
                            if state.visible {
                                state.target_alpha = 1.0;
                                state.overlay_alpha = 1.0;
                                let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
                                state.render();
                                if state.track.as_ref().map(|t| t.is_playing).unwrap_or(false) {
                                    state.kill_idle_timer();
                                } else {
                                    state.start_idle_timer();
                                }
                                state.sync_timers_with_state();
                            } else {
                                state.sync_timers_with_state();
                                let _ = ShowWindow(hwnd, SW_HIDE);
                            }
                        }
                    });
                } else if evt == WM_RBUTTONUP || evt == WM_CONTEXTMENU {
                    let (vis, fs, bg, rep, upd) = APP_STATE.with(|cell| {
                        cell.borrow()
                            .as_ref()
                            .map(|s| {
                                let ver = s.update_available.lock().ok().and_then(|g| g.clone());
                                (s.visible, s.fullscreen, s.config.album_backdrop, s.repositioning, ver)
                            })
                            .unwrap_or((true, false, true, false, None))
                    });
                    show_tray_menu(hwnd, vis, fs, bg, rep, upd.as_deref());
                }
                LRESULT(0)
            }
            WM_COMMAND => {
                let cmd = wparam.0 & 0xFFFF;
                match cmd {
                    MENU_UPDATE_AVAILABLE => {
                        updater::check::open_url(updater::RELEASES_LATEST_URL);
                    }
                    MENU_TOGGLE_VISIBLE => {
                        APP_STATE.with(|cell| {
                            if let Some(state) = cell.borrow_mut().as_mut() {
                                state.visible = !state.visible;
                                if state.visible {
                                    state.target_alpha = 1.0;
                                    state.overlay_alpha = 1.0;
                                    let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
                                    state.render();
                                    if state.track.as_ref().map(|t| t.is_playing).unwrap_or(false) {
                                        state.kill_idle_timer();
                                    } else {
                                        state.start_idle_timer();
                                    }
                                    state.sync_timers_with_state();
                                } else {
                                    state.sync_timers_with_state();
                                    let _ = ShowWindow(hwnd, SW_HIDE);
                                }
                            }
                        });
                    }
                    MENU_TOGGLE_FULLSCREEN => {
                        APP_STATE.with(|cell| {
                            if let Some(state) = cell.borrow_mut().as_mut() {
                                state.fullscreen = !state.fullscreen;
                                state.config.ambient_mode_fullscreen = state.fullscreen;
                                state.config.save();
                                state.reset_position();
                            }
                        });
                    }
                    MENU_TOGGLE_BACKDROP => {
                        APP_STATE.with(|cell| {
                            if let Some(state) = cell.borrow_mut().as_mut() {
                                state.config.album_backdrop = !state.config.album_backdrop;
                                state.config.save();
                                if state.visible {
                                    state.render();
                                }
                            }
                        });
                    }
                    MENU_TOGGLE_REPOSITION => {
                        APP_STATE.with(|cell| {
                            if let Some(state) = cell.borrow_mut().as_mut() {
                                let next = !state.repositioning;
                                state.set_repositioning(next);
                            }
                        });
                    }
                    MENU_RESET_POSITION => {
                        APP_STATE.with(|cell| {
                            if let Some(state) = cell.borrow_mut().as_mut() {
                                state.config.offset_x = 0;
                                state.config.offset_y = 0;
                                state.config.save();
                                state.reset_position();
                            }
                        });
                    }
                    MENU_QUIT => {
                        let _ = DestroyWindow(hwnd);
                    }
                    _ => {}
                }
                LRESULT(0)
            }
            WM_DESTROY => {
                remove_tray_icon(hwnd);
                APP_STATE.with(|cell| {
                    if let Some(mut state) = cell.borrow_mut().take() {
                        state.kill_frame_timer();
                        state.kill_idle_timer();
                    }
                });
                PostQuitMessage(0);
                LRESULT(0)
            }
            _ => DefWindowProcW(hwnd, msg, wparam, lparam),
        }
    }
}

/// Runs the native Win32 click-through lyric overlay message loop with Direct2D/DirectWrite
/// rendering, a system tray icon, and a dedicated SMTC/LRCLIB/WIC worker thread.
pub fn run_overlay() -> Result<()> {
    unsafe {
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        let com_ok = CoInitializeEx(None, COINIT_APARTMENTTHREADED).is_ok();

        let hinstance = GetModuleHandleW(None)?;
        let class_name = w!("SonicLyricsOverlay");
        let class_icon = load_embedded_icon(48)
            .or_else(|| LoadIconW(None, IDI_APPLICATION).ok())
            .unwrap_or_default();
        let wc = WNDCLASSW {
            lpfnWndProc: Some(wnd_proc),
            hInstance: hinstance.into(),
            hIcon: class_icon,
            lpszClassName: class_name,
            ..Default::default()
        };
        RegisterClassW(&wc);

        let taskbar_msg = RegisterWindowMessageW(w!("TaskbarCreated"));
        TASKBAR_CREATED_MSG.with(|c| *c.borrow_mut() = taskbar_msg);

        let config = AppConfig::load();
        let initial_fullscreen = config.ambient_mode_fullscreen;

        let (x, y, w, h) = compute_overlay_rect(POINT { x: 0, y: 0 }, initial_fullscreen, 1.0);
        let ex_style = WS_EX_LAYERED
            | WS_EX_TRANSPARENT
            | WS_EX_TOPMOST
            | WS_EX_TOOLWINDOW
            | WS_EX_NOACTIVATE;

        let hwnd = CreateWindowExW(
            ex_style,
            class_name,
            w!("Sonic"),
            WS_POPUP,
            x,
            y,
            w,
            h,
            None,
            None,
            hinstance,
            None,
        )?;
        let win_dpi = GetDpiForWindow(hwnd);
        let dpi_scale = (win_dpi.max(96) as f32 / 96.0).clamp(1.0, 3.0);
        let (base_x, base_y, w, h) = compute_overlay_rect(POINT { x: 0, y: 0 }, initial_fullscreen, dpi_scale);
        let (x, y) = if initial_fullscreen {
            (base_x, base_y)
        } else {
            (base_x + config.offset_x, base_y + config.offset_y)
        };
        let _ = SetWindowPos(hwnd, HWND_TOPMOST, x, y, w, h, SWP_NOACTIVATE);

        // Initialize Direct2D & DirectWrite
        let d2d_factory: ID2D1Factory =
            D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, None)?;
        let dwrite_factory: IDWriteFactory = DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED)?;

        let rt_props = D2D1_RENDER_TARGET_PROPERTIES {
            r#type: D2D1_RENDER_TARGET_TYPE_DEFAULT,
            pixelFormat: D2D1_PIXEL_FORMAT {
                format: DXGI_FORMAT_B8G8R8A8_UNORM,
                alphaMode: D2D1_ALPHA_MODE_PREMULTIPLIED,
            },
            dpiX: 96.0,
            dpiY: 96.0,
            usage: D2D1_RENDER_TARGET_USAGE_NONE,
            minLevel: D2D1_FEATURE_LEVEL_DEFAULT,
        };
        let rt = d2d_factory.CreateDCRenderTarget(&rt_props)?;

        let screen_dc = GetDC(None);
        let surface = DibSurface::new(screen_dc, w, h)?;
        let _ = ReleaseDC(None, screen_dc);

        let fmt_active = create_text_format(&dwrite_factory, 26.0 * dpi_scale, DWRITE_FONT_WEIGHT_BOLD)?;
        let fmt_side = create_text_format(&dwrite_factory, 16.5 * dpi_scale, DWRITE_FONT_WEIGHT_MEDIUM)?;
        let fmt_meta = create_text_format(&dwrite_factory, 12.0 * dpi_scale, DWRITE_FONT_WEIGHT_SEMI_BOLD)?;

        let blur_radius = config.backdrop_blur_radius;
        let queue = Arc::new(Mutex::new(VecDeque::new()));
        let update_available = Arc::new(Mutex::new(None));

        let state = AppState {
            hwnd,
            config,
            visible: true,
            fullscreen: initial_fullscreen,
            repositioning: false,
            dpi_scale,
            win_x: x,
            win_y: y,
            win_w: w,
            win_h: h,
            track: None,
            lines: Vec::new(),
            lyrics_none_found: false,
            overlay_alpha: 0.0,
            target_alpha: 0.0,
            backdrop_fade: 1.0,
            frame_timer_active: false,
            idle_timer_active: false,
            last_frame_time: Instant::now(),
            queue: Arc::clone(&queue),
            update_available: Arc::clone(&update_available),
            _d2d_factory: d2d_factory,
            _dwrite_factory: dwrite_factory,
            rt,
            surface,
            fmt_active,
            fmt_side,
            fmt_meta,
            source_artwork: None,
            current_backdrop: None,
            prev_backdrop: None,
        };

        APP_STATE.with(|cell| {
            *cell.borrow_mut() = Some(state);
        });

        add_tray_icon(hwnd);
        updater::check::spawn_update_check(
            hwnd.0 as isize,
            WM_APP_UPDATE_AVAILABLE,
            update_available,
        );

        // Briefly show a ready card on launch so the user immediately knows Sonic is running
        // even before Spotify, Apple Music, or a browser starts playing.
        APP_STATE.with(|cell| {
            if let Some(state) = cell.borrow_mut().as_mut() {
                state.overlay_alpha = 1.0;
                state.target_alpha = 1.0;
                let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
                state.render();
                state.start_idle_timer();
            }
        });

        let worker = smtc::spawn_worker(hwnd.0 as isize, WM_APP_MEDIA_UPDATE, blur_radius, queue);

        let mut msg = MSG::default();
        while GetMessageW(&mut msg, None, 0, 0).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        worker.stop();

        if com_ok {
            CoUninitialize();
        }
    }
    Ok(())
}
