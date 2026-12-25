fn main() {
    #[cfg(windows)]
    {
        if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
            let mut res = winresource::WindowsResource::new();
            res.set("ProductName", "Sonic")
                .set("ProductVersion", env!("CARGO_PKG_VERSION"))
                .set(
                    "FileDescription",
                    "Sonic — Time-synced lyrics and album-cover ambience overlay",
                )
                .set("CompanyName", "ADITYA RAJ (rajadityaaa23)")
                .set("LegalCopyright", "Copyright (c) 2026 ADITYA RAJ. MIT License.")
                .set("OriginalFilename", "Sonic-Windows-x64.exe")
                .set("InternalName", "sonic");
            if std::path::Path::new("Sonic.ico").exists() {
                res.set_icon("Sonic.ico");
            }
            if let Err(err) = res.compile() {
                panic!("failed to compile Windows PE resources: {err}");
            }
        }
    }

    println!("cargo:rerun-if-changed=Sonic.ico");
    println!("cargo:rerun-if-changed=build.rs");
}
