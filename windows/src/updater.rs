//! Lightweight GitHub Releases update checker for Sonic on Windows.
//! Queries `/repos/rajadityaaa23/sonic-app/releases/latest` over native WinHTTP
//! on a background thread (zero extra crates) and notifies the UI thread if a newer
//! version is available.

pub const RELEASES_LATEST_URL: &str =
    "https://github.com/rajadityaaa23/sonic-app/releases/latest";

/// Strips a leading `v`/`V` and any suffix after whitespace or `-` (e.g. `"v0.5.1"` -> `"0.5.1"`).
pub fn normalize_version(tag: &str) -> String {
    let trimmed = tag.trim();
    let no_prefix = trimmed
        .strip_prefix('v')
        .or_else(|| trimmed.strip_prefix('V'))
        .unwrap_or(trimmed);
    no_prefix
        .split([' ', '-', '+'])
        .next()
        .unwrap_or(no_prefix)
        .to_string()
}

/// Returns `true` when dotted version `latest` is strictly newer than `current`
/// (e.g. `"0.5.10"` > `"0.5.9"`).
pub fn is_newer_version(latest: &str, current: &str) -> bool {
    let parse_parts = |s: &str| -> Vec<u64> {
        normalize_version(s)
            .split('.')
            .map(|p| p.parse::<u64>().unwrap_or(0))
            .collect()
    };
    let a = parse_parts(latest);
    let b = parse_parts(current);
    let n = a.len().max(b.len());
    for i in 0..n {
        let x = *a.get(i).unwrap_or(&0);
        let y = *b.get(i).unwrap_or(&0);
        if x != y {
            return x > y;
        }
    }
    false
}

/// Extracts `"tag_name"` from GitHub's `/releases/latest` JSON payload without extra crates.
pub fn parse_latest_release_tag(json: &str) -> Option<String> {
    let needle = "\"tag_name\"";
    let pos = json.find(needle)?;
    let after_key = &json[pos + needle.len()..];
    let colon = after_key.find(':')?;
    let val = after_key[colon + 1..].trim_start();
    let rest = val.strip_prefix('"')?;
    let end = rest.find('"')?;
    let tag = rest[..end].trim();
    if tag.is_empty() {
        None
    } else {
        Some(tag.to_string())
    }
}

#[cfg(windows)]
pub mod check {
    use std::sync::{Arc, Mutex};
    use std::thread;

    use windows::core::{w, PCWSTR};
    use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
    use windows::Win32::Networking::WinHttp::{
        WinHttpCloseHandle, WinHttpConnect, WinHttpOpen, WinHttpOpenRequest,
        WinHttpQueryDataAvailable, WinHttpQueryHeaders, WinHttpReadData, WinHttpReceiveResponse,
        WinHttpSendRequest, WinHttpSetTimeouts, WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
        WINHTTP_FLAG_SECURE, WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_QUERY_STATUS_CODE,
    };
    use windows::Win32::UI::Shell::ShellExecuteW;
    use windows::Win32::UI::WindowsAndMessaging::{PostMessageW, SW_SHOWNORMAL};

    use super::{is_newer_version, normalize_version, parse_latest_release_tag};

    const MAX_BODY_BYTES: usize = 256 * 1024;

    struct HandleGuard(*mut core::ffi::c_void);
    impl Drop for HandleGuard {
        fn drop(&mut self) {
            if !self.0.is_null() {
                unsafe {
                    let _ = WinHttpCloseHandle(self.0);
                }
            }
        }
    }

    fn to_wide_null(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }

    /// Checks GitHub Releases once in the background. When a version newer than
    /// `CARGO_PKG_VERSION` exists, writes it into `available` and posts `msg_id` to `hwnd`.
    pub fn spawn_update_check(
        hwnd_raw: isize,
        msg_id: u32,
        available: Arc<Mutex<Option<String>>>,
    ) {
        let _ = thread::Builder::new()
            .name("sonic-update-check".into())
            .spawn(move || {
                let Some(body) = fetch_latest_release_json() else {
                    return;
                };
                let Some(tag) = parse_latest_release_tag(&body) else {
                    return;
                };
                let current = env!("CARGO_PKG_VERSION");
                if is_newer_version(&tag, current) {
                    if let Ok(mut slot) = available.lock() {
                        *slot = Some(normalize_version(&tag));
                    }
                    unsafe {
                        let hwnd = HWND(hwnd_raw as *mut core::ffi::c_void);
                        let _ = PostMessageW(hwnd, msg_id, WPARAM(0), LPARAM(0));
                    }
                }
            });
    }

    /// Opens the given HTTPS URL in the user's default browser.
    pub fn open_url(url: &str) {
        let url_w = to_wide_null(url);
        unsafe {
            let _ = ShellExecuteW(
                None,
                w!("open"),
                PCWSTR(url_w.as_ptr()),
                PCWSTR::null(),
                PCWSTR::null(),
                SW_SHOWNORMAL,
            );
        }
    }

    fn fetch_latest_release_json() -> Option<String> {
        unsafe {
            let ua = to_wide_null(&format!(
                "Sonic/{} (https://github.com/rajadityaaa23/sonic-app)",
                env!("CARGO_PKG_VERSION")
            ));
            let session = WinHttpOpen(
                PCWSTR(ua.as_ptr()),
                WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
                PCWSTR::null(),
                PCWSTR::null(),
                0,
            );
            if session.is_null() {
                return None;
            }
            let _s = HandleGuard(session);
            let _ = WinHttpSetTimeouts(session, 5000, 5000, 5000, 8000);

            let connect = WinHttpConnect(session, w!("api.github.com"), 443, 0);
            if connect.is_null() {
                return None;
            }
            let _c = HandleGuard(connect);

            let req = WinHttpOpenRequest(
                connect,
                w!("GET"),
                w!("/repos/rajadityaaa23/sonic-app/releases/latest"),
                PCWSTR::null(),
                PCWSTR::null(),
                core::ptr::null(),
                WINHTTP_FLAG_SECURE,
            );
            if req.is_null() {
                return None;
            }
            let _r = HandleGuard(req);

            let headers = w!("Accept: application/vnd.github+json\r\n");
            WinHttpSendRequest(req, Some(headers.as_wide()), None, 0, 0, 0).ok()?;
            WinHttpReceiveResponse(req, core::ptr::null_mut()).ok()?;

            let mut status: u32 = 0;
            let mut status_len: u32 = core::mem::size_of::<u32>() as u32;
            WinHttpQueryHeaders(
                req,
                WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                PCWSTR::null(),
                Some((&mut status as *mut u32).cast()),
                &mut status_len,
                core::ptr::null_mut(),
            )
            .ok()?;
            if status != 200 {
                return None;
            }

            let mut body = Vec::new();
            loop {
                let mut avail: u32 = 0;
                if WinHttpQueryDataAvailable(req, &mut avail).is_err() || avail == 0 {
                    break;
                }
                let remaining = MAX_BODY_BYTES.saturating_sub(body.len());
                if remaining == 0 {
                    break;
                }
                let chunk = (avail as usize).min(remaining).min(16 * 1024);
                let start = body.len();
                body.resize(start + chunk, 0);
                let mut read: u32 = 0;
                if WinHttpReadData(
                    req,
                    body[start..].as_mut_ptr().cast(),
                    chunk as u32,
                    &mut read,
                )
                .is_err()
                {
                    body.truncate(start);
                    break;
                }
                body.truncate(start + read as usize);
                if read == 0 {
                    break;
                }
            }
            String::from_utf8(body).ok()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_release_tag_and_compares_versions() {
        let json = r#"{"url":"https://api.github.com/...","tag_name":"v0.5.10","draft":false}"#;
        assert_eq!(parse_latest_release_tag(json).as_deref(), Some("v0.5.10"));
        assert_eq!(parse_latest_release_tag(r#"{"tag_name":""}"#), None);
        assert!(is_newer_version("v0.5.10", "0.5.9"));
        assert!(is_newer_version("0.6.0", "0.5.9"));
        assert!(!is_newer_version("v0.5.0", "0.5.0"));
        assert!(!is_newer_version("v0.4.9", "0.5.0"));
    }
}
