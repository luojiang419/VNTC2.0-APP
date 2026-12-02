#[cfg(all(target_os = "macos", feature = "macos-service-host"))]
fn main() -> anyhow::Result<()> {
    rust_lib_vnt_app::macos_service::run()
}

#[cfg(not(all(target_os = "macos", feature = "macos-service-host")))]
fn main() {
    eprintln!("需要 macOS 与 macos-service-host 功能");
    std::process::exit(1);
}
