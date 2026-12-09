// PolyRoute desktop shell (Tauri 2).
// Start the Node gateway separately when testing gateway features.

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_shell::init())
        .setup(|_app| {
            // Tray + gateway listen (127.0.0.1:8787) land in a later slice.
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running PolyRoute");
}
