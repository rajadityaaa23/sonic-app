#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::env;

fn main() {
    if env::args().any(|arg| arg == "--self-check") {
        match sonic_windows::run_self_check() {
            Ok(()) => {
                println!("sonic-windows self-check passed");
                return;
            }
            Err(err) => {
                eprintln!("sonic-windows self-check failed: {err}");
                std::process::exit(1);
            }
        }
    }

    #[cfg(windows)]
    {
        if let Err(err) = sonic_windows::overlay::run_overlay() {
            let msg = format!("Sonic could not start:\n\n{err}");
            eprintln!("Sonic overlay error: {err}");
            show_error_dialog("Sonic Error", &msg);
            std::process::exit(1);
        }
    }

    #[cfg(not(windows))]
    {
        println!("Sonic Windows target scaffold. Run with --self-check on macOS/Linux, or build on Windows for the native Win32/SMTC overlay .exe.");
    }
}

#[cfg(windows)]
fn show_error_dialog(title: &str, message: &str) {
    if let Ok(base) = env::var("LOCALAPPDATA") {
        let dir = std::path::PathBuf::from(base).join("Sonic");
        let _ = std::fs::create_dir_all(&dir);
        let _ = std::fs::write(dir.join("sonic.log"), format!("{message}\n"));
    }

    let title_w: Vec<u16> = title.encode_utf16().chain(std::iter::once(0)).collect();
    let msg_w: Vec<u16> = message.encode_utf16().chain(std::iter::once(0)).collect();
    unsafe {
        use windows::core::PCWSTR;
        use windows::Win32::UI::WindowsAndMessaging::{MessageBoxW, MB_ICONERROR, MB_OK};
        let _ = MessageBoxW(
            None,
            PCWSTR(msg_w.as_ptr()),
            PCWSTR(title_w.as_ptr()),
            MB_OK | MB_ICONERROR,
        );
    }
}
