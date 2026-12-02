pub mod api;
mod frb_generated; /* AUTO INJECTED BY flutter_rust_bridge. This line may not be accurate, and you can change it according to your needs. */
#[cfg(all(target_os = "macos", feature = "macos-service-host"))]
pub mod macos_service;
#[cfg(all(windows, feature = "windows-service-host"))]
pub mod service;
