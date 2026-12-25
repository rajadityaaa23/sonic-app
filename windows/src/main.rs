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
            eprintln!("Sonic overlay error: {err}");
            std::process::exit(1);
        }
    }

    #[cfg(not(windows))]
    {
        println!("Sonic Windows target scaffold. Run with --self-check on macOS/Linux, or build on Windows for the native Win32/SMTC overlay .exe.");
    }
}
