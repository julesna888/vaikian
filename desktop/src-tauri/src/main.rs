#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]
//! Il guscio dell'app: icona nella barra, pannello rapido, finestra e letture periodiche.

use chrono::Utc;
use serde_json::{json, Value};
use std::path::PathBuf;
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Mutex, MutexGuard};
use std::time::{Duration, Instant};
use tauri::image::Image;
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, LogicalSize, Manager, PhysicalPosition, WebviewUrl, WebviewWindow, WebviewWindowBuilder, WindowEvent};
use tauri_plugin_autostart::ManagerExt;
use tauri_plugin_opener::OpenerExt;
use vaikian_lib::core::{check_update, fetch_antigravity_usage, fetch_usage, read_impact, Tool};
use vaikian_lib::model::{strings, Badge, Level, Model, Reader, Settings, LOGO};
use vaikian_lib::trayicon;

const REPO: &str = "https://github.com/julesna888/vaikian";
const PANEL_WIDTH: f64 = 340.0;

/// Dove sta il pannello: l'icona su cui hai cliccato, oppure un angolo dello schermo.
#[derive(Clone, Copy)]
enum Anchor {
    Icon(f64, f64),
    Corner,
}

struct Shared {
    model: Mutex<Model>,
    lang: Mutex<String>,
    /// Pagina da aprire quando la finestra è pronta.
    page: Mutex<String>,
    anchor: Mutex<Anchor>,
    panel_hidden: Mutex<Instant>,
    wake_chats: Sender<()>,
    wake_limits: Sender<()>,
    demo: bool,
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(|e| e.into_inner())
}

fn shared(app: &AppHandle) -> tauri::State<'_, Shared> {
    app.state::<Shared>()
}

fn settings_file(app: &AppHandle) -> Option<PathBuf> {
    Some(app.path().app_config_dir().ok()?.join("settings.json"))
}

fn load_settings(app: &AppHandle) -> Settings {
    settings_file(app).and_then(|p| std::fs::read(p).ok()).and_then(|d| serde_json::from_slice::<Settings>(&d).ok()).unwrap_or_else(first_settings).tidy()
}

/// Al primo avvio sul Mac riprende il tema scelto nella vecchia app nativa (fino alla 1.2.0).
fn first_settings() -> Settings {
    let mut settings = Settings::default();
    if cfg!(target_os = "macos") {
        if let Ok(out) = std::process::Command::new("/usr/bin/defaults").args(["read", "local.vaikian", "appearance"]).output() {
            let old = String::from_utf8_lossy(&out.stdout).trim().to_string();
            if old == "light" || old == "dark" {
                settings.appearance = old;
            }
        }
    }
    settings
}

fn store_settings(app: &AppHandle, settings: &Settings) -> Result<(), String> {
    let path = settings_file(app).ok_or("no config folder")?;
    let write = || -> std::io::Result<()> {
        std::fs::create_dir_all(path.parent().unwrap_or(&path))?;
        // prima un file a parte, poi il cambio di nome: mai impostazioni scritte a metà
        let temporary = path.with_extension("tmp");
        std::fs::write(&temporary, serde_json::to_vec_pretty(settings)?)?;
        std::fs::rename(temporary, &path)
    };
    write().map_err(|e| e.to_string())
}

/// Manda lo stato nuovo alle finestre e aggiorna l'icona.
fn publish(app: &AppHandle) {
    let shared = shared(app);
    let lang = lock(&shared.lang).clone();
    let (state, bar, badges) = {
        let model = lock(&shared.model);
        // Solo Windows ha bisogno dei numeri dentro l'immagine.
        (model.state(), model.bar(&lang), if cfg!(windows) { model.badges(&lang) } else { Vec::new() })
    };
    let _ = app.emit("state", state);
    let tooltip = bar.text.as_ref().map_or("VAIKIAN".into(), |t| format!("VAIKIAN  {t}"));
    paint(app, "main", badges.first(), bar.level, &tooltip);
    // la seconda icona esiste sempre, ma si vede solo quando c'è un secondo numero
    if let Some(second) = app.tray_by_id("week") {
        if let Some(badge) = badges.get(1) {
            paint(app, "week", Some(badge), bar.level, &tooltip);
        }
        let _ = second.set_visible(badges.len() > 1);
    }
    // Windows non mostra testo accanto all'icona.
    #[cfg(not(windows))]
    if let Some(tray) = app.tray_by_id("main") {
        let _ = tray.set_title(Some(bar.text.unwrap_or_default()));
    }
}

/// Un'icona: il numero se c'è, altrimenti il logo con un pallino quando c'è da stare attenti.
fn paint(app: &AppHandle, id: &str, badge: Option<&Badge>, level: Level, tooltip: &str) {
    let Some(tray) = app.tray_by_id(id) else { return };
    let side = trayicon::SIZE as u32;
    let icon = match badge {
        Some(badge) => Some(Image::new_owned(trayicon::draw(badge), side, side)),
        None if cfg!(target_os = "macos") => Some(Image::new_owned(trayicon::mark(level, dark_menu_bar()), trayicon::MARK as u32, trayicon::MARK as u32)),
        None => app.default_window_icon().map(|logo| {
            let mut pixels = logo.rgba().to_vec();
            trayicon::dot(&mut pixels, logo.width() as usize, level);
            Image::new_owned(pixels, logo.width(), logo.height())
        }),
    };
    let _ = tray.set_icon(icon);
    let _ = tray.set_tooltip(Some(badge.map_or(tooltip, |b| &b.label)));
}

/// Il segno deve restare leggibile sulla barra chiara e su quella scura.
// ponytail: chiede il tema di sistema a `defaults` a ogni ridisegno; con uno sfondo scuro in tema chiaro servirebbe NSAppearance della barra
fn dark_menu_bar() -> bool {
    cfg!(target_os = "macos") && std::process::Command::new("/usr/bin/defaults").args(["read", "-g", "AppleInterfaceStyle"]).output().is_ok_and(|o| o.stdout.starts_with(b"Dark"))
}

fn pause(receiver: &Receiver<()>, seconds: u64) {
    let _ = receiver.recv_timeout(Duration::from_secs(seconds));
    while receiver.try_recv().is_ok() {}
}

fn tools(app: &AppHandle) -> Vec<Tool> {
    lock(&shared(app).model).settings.tools.clone()
}

/// Le chat ogni minuto; i limiti, che chiedono a un comando, ogni cinque.
fn start_reading(app: &AppHandle, chats: Receiver<()>, limits: Receiver<()>) {
    let handle = app.clone();
    std::thread::spawn(move || {
        let mut reader = Reader::default();
        loop {
            let data = reader.snapshot(Utc::now(), &tools(&handle));
            lock(&shared(&handle).model).read_chats(data, Utc::now());
            publish(&handle);
            pause(&chats, 60);
        }
    });
    let handle = app.clone();
    std::thread::spawn(move || loop {
        let enabled = tools(&handle);
        if enabled.contains(&Tool::Claude) {
            let new = fetch_usage();
            lock(&shared(&handle).model).update(Tool::Claude, new, Utc::now());
            publish(&handle);
        }
        if let Some(binary) = Tool::antigravity_binary().filter(|_| enabled.contains(&Tool::Antigravity)) {
            let new = fetch_antigravity_usage(&binary);
            lock(&shared(&handle).model).update(Tool::Antigravity, new, Utc::now());
            publish(&handle);
        }
        pause(&limits, 300);
    });
}

fn wake(app: &AppHandle) {
    let shared = shared(app);
    let _ = shared.wake_chats.send(());
    let _ = shared.wake_limits.send(());
}

// ---------- finestre ----------

/// Mette il pannello vicino al punto di ancoraggio, tutto dentro lo schermo.
fn place_panel(app: &AppHandle, panel: &WebviewWindow) {
    let anchor = *lock(&shared(app).anchor);
    let monitor = match anchor {
        Anchor::Icon(x, y) => app.monitor_from_point(x, y).ok().flatten(),
        Anchor::Corner => None,
    }
    .or_else(|| app.primary_monitor().ok().flatten());
    let (Some(monitor), Ok(size)) = (monitor, panel.outer_size()) else { return };
    let area = monitor.work_area();
    let (left, top) = (area.position.x as f64, area.position.y as f64);
    let (right, bottom) = (left + area.size.width as f64, top + area.size.height as f64);
    let (w, h, gap) = (size.width as f64, size.height as f64, 8.0 * monitor.scale_factor());
    let (x, y) = match anchor {
        Anchor::Icon(x, y) => (x - w / 2.0, if y > (top + bottom) / 2.0 { bottom - h - gap } else { top + gap }),
        // Linux non dice dov'è l'icona: Windows la tiene in basso, i desktop Linux di solito in alto.
        Anchor::Corner => (right - w - gap, if cfg!(windows) { bottom - h - gap } else { top + gap }),
    };
    let x = x.min(right - w - gap).max(left + gap);
    let _ = panel.set_position(PhysicalPosition::new(x, y.max(top)));
}

fn show_panel(app: &AppHandle, anchor: Anchor) {
    let Some(panel) = app.get_webview_window("panel") else { return };
    *lock(&shared(app).anchor) = anchor;
    place_panel(app, &panel);
    let _ = panel.show();
    let _ = panel.set_focus();
}

fn toggle_panel(app: &AppHandle, anchor: Anchor) {
    let Some(panel) = app.get_webview_window("panel") else { return };
    // il clic sull'icona toglie prima il fuoco al pannello, che si chiude: non va riaperto subito
    let just_closed = lock(&shared(app).panel_hidden).elapsed() < Duration::from_millis(300);
    if panel.is_visible().unwrap_or(false) {
        let _ = panel.hide();
    } else if !just_closed {
        show_panel(app, anchor);
    }
}

fn show_main(app: &AppHandle, page: &str) {
    if let Some(panel) = app.get_webview_window("panel") {
        let _ = panel.hide();
    }
    *lock(&shared(app).page) = page.into();
    let app = app.clone();
    // creare finestre dentro un gestore di eventi blocca Windows: lo si fa a parte
    tauri::async_runtime::spawn(async move {
        #[cfg(target_os = "macos")]
        let _ = app.set_activation_policy(tauri::ActivationPolicy::Regular);
        let window = match app.get_webview_window("main") {
            Some(window) => {
                let page = lock(&shared(&app).page).clone();
                let _ = window.emit_to("main", "page", page);
                window
            }
            None => {
                let built = WebviewWindowBuilder::new(&app, "main", WebviewUrl::App("index.html".into()))
                    .title("VAIKIAN")
                    .inner_size(940.0, 600.0)
                    .min_inner_size(760.0, 520.0)
                    .center()
                    .build();
                let Ok(window) = built else { return };
                window
            }
        };
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    });
}

fn apply_theme(app: &AppHandle, appearance: &str) {
    app.set_theme(match appearance {
        "light" => Some(tauri::Theme::Light),
        "dark" => Some(tauri::Theme::Dark),
        _ => None,
    });
}

fn tray_menu(app: &AppHandle) -> tauri::Result<Menu<tauri::Wry>> {
    let l = strings(&lock(&shared(app).lang));
    let item = |id: &str, key: &str| MenuItem::with_id(app, id, l.get(key).map_or(key, String::as_str), true, None::<&str>);
    Menu::with_items(
        app,
        &[
            &item("panel", "tray.panel")?,
            &item("open", "open.app")?,
            &item("refresh", "refresh")?,
            &item("settings", "menu.settings")?,
            &PredefinedMenuItem::separator(app)?,
            &item("quit", "quit")?,
        ],
    )
}

/// L'icona principale e, su Windows, quella della settimana: stesso menu e stesso clic.
fn build_tray(app: &AppHandle) -> tauri::Result<()> {
    // il menu risponde a un solo gestore, anche se è appeso a due icone
    app.on_menu_event(|app, event| match event.id().as_ref() {
        "panel" => show_panel(app, Anchor::Corner),
        "open" => show_main(app, "overview"),
        "refresh" => wake(app),
        "settings" => show_main(app, "settings"),
        "quit" => app.exit(0),
        _ => {}
    });
    let ids: &[&str] = if cfg!(windows) { &["week", "main"] } else { &["main"] };
    for id in ids {
        let mut tray = TrayIconBuilder::with_id(*id)
            .tooltip("VAIKIAN")
            .menu(&tray_menu(app)?)
            .show_menu_on_left_click(false)
            .on_tray_icon_event(|tray, event| {
                if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, position, .. } = event {
                    toggle_panel(tray.app_handle(), Anchor::Icon(position.x, position.y));
                }
            });
        if let Some(icon) = app.default_window_icon() {
            tray = tray.icon(icon.clone());
        }
        if cfg!(target_os = "macos") {
            tray = tray.icon(Image::new_owned(trayicon::mark(Level::Unknown, dark_menu_bar()), trayicon::MARK as u32, trayicon::MARK as u32));
        }
        tray.build(app)?;
    }
    if let Some(second) = app.tray_by_id("week") {
        second.set_visible(false)?;
    }
    Ok(())
}

// ---------- comandi chiamati dall'interfaccia ----------

#[tauri::command]
fn init(app: AppHandle, window: WebviewWindow, lang: String) -> Value {
    let shared = shared(&app);
    let changed = std::mem::replace(&mut *lock(&shared.lang), lang.clone()) != lang;
    if changed {
        for id in ["main", "week"] {
            if let (Some(tray), Ok(menu)) = (app.tray_by_id(id), tray_menu(&app)) {
                let _ = tray.set_menu(Some(menu));
            }
        }
        let mut model = lock(&shared.model);
        if shared.demo {
            *model = Model::demo(&lang, Utc::now());
        }
        drop(model);
        publish(&app);
    }
    let page = (window.label() == "main").then(|| lock(&shared.page).clone());
    let state = lock(&shared.model).state();
    json!({
        "strings": strings(&lang), "logo": LOGO, "version": app.package_info().version.to_string(),
        "os": std::env::consts::OS, "autostart": app.autolaunch().is_enabled().unwrap_or(false),
        "page": page, "state": state,
    })
}

#[tauri::command]
fn refresh(app: AppHandle) {
    wake(&app);
}

#[tauri::command]
fn save_settings(app: AppHandle, settings: Settings) -> Result<(), String> {
    let settings = settings.tidy();
    let shared = shared(&app);
    let tools_changed = {
        let mut model = lock(&shared.model);
        let changed = model.settings.tools != settings.tools;
        model.settings = settings.clone();
        changed
    };
    apply_theme(&app, &settings.appearance);
    publish(&app);
    if tools_changed {
        wake(&app);
    }
    if shared.demo {
        return Ok(());
    }
    store_settings(&app, &settings)
}

/// Quanto pesano adesso gli assistenti: si misura solo quando la pagina lo chiede.
#[tauri::command]
async fn impact(app: AppHandle) -> Value {
    let (demo, lang) = {
        let shared = shared(&app);
        let lang = lock(&shared.lang).clone();
        (shared.demo, lang)
    };
    let loads = if demo {
        Model::demo_impact(&lang)
    } else {
        tauri::async_runtime::spawn_blocking(read_impact).await.unwrap_or_default()
    };
    let mut system = sysinfo::System::new();
    system.refresh_memory();
    json!({ "loads": loads, "totalMemory": system.total_memory() })
}

/// Registra o toglie l'app dall'avvio; restituisce lo stato reale.
#[tauri::command]
fn set_autostart(app: AppHandle, on: bool) -> bool {
    let launcher = app.autolaunch();
    let result = if on { launcher.enable() } else { launcher.disable() };
    if let Err(error) = result {
        eprintln!("autostart: {error}");
    }
    launcher.is_enabled().unwrap_or(false)
}

#[tauri::command]
fn open_main(app: AppHandle, page: String) {
    show_main(&app, &page);
}

#[tauri::command]
fn open_repo(app: AppHandle) {
    let _ = app.opener().open_url(REPO, None::<&str>);
}

/// `async`: la richiesta in rete non deve bloccare la finestra.
#[tauri::command(async)]
fn update_status(app: AppHandle) -> Value {
    match check_update(&app.package_info().version.to_string()) {
        Ok(Some(version)) => json!({ "state": "new", "version": version }),
        Ok(None) => json!({ "state": "latest" }),
        Err(()) => json!({ "state": "error" }),
    }
}

#[tauri::command]
fn open_releases(app: AppHandle) {
    let _ = app.opener().open_url(format!("{REPO}/releases/latest"), None::<&str>);
}

#[tauri::command]
fn fit_panel(app: AppHandle, height: f64) {
    let Some(panel) = app.get_webview_window("panel") else { return };
    let tallest = panel
        .current_monitor()
        .ok()
        .flatten()
        .map_or(800.0, |m| m.work_area().size.height as f64 / m.scale_factor() - 16.0);
    let _ = panel.set_size(LogicalSize::new(PANEL_WIDTH, height.clamp(80.0, tallest.max(80.0))));
    place_panel(&app, &panel);
}

#[tauri::command]
fn hide_panel(app: AppHandle) {
    if let Some(panel) = app.get_webview_window("panel") {
        let _ = panel.hide();
    }
}

#[tauri::command]
fn quit(app: AppHandle) {
    app.exit(0);
}

/// Lingua di partenza, finché l'interfaccia non comunica quella del sistema.
fn first_language() -> String {
    let set = ["LC_ALL", "LC_MESSAGES", "LANG"].iter().find_map(|v| std::env::var(v).ok().filter(|s| !s.is_empty()));
    if set.is_some_and(|s| s.starts_with("it")) { "it".into() } else { "en".into() }
}

/// Su Linux, avviata da un terminale, riparte staccata: il terminale resta libero.
#[cfg(target_os = "linux")]
fn leave_terminal() {
    use std::io::IsTerminal;
    use std::os::unix::process::CommandExt;
    use std::process::{Command, Stdio};
    if !std::io::stdin().is_terminal() {
        return;
    }
    let Ok(exe) = std::env::current_exe() else { return };
    // in un AppImage `exe` sparisce quando questo processo esce: si rilancia il file AppImage
    let inside_appimage = std::env::var_os("APPDIR").is_some_and(|d| exe.starts_with(d));
    let program = std::env::var_os("APPIMAGE").filter(|_| inside_appimage).map_or(exe, PathBuf::from);
    let started = Command::new(program)
        .args(std::env::args_os().skip(1))
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .process_group(0)
        .spawn();
    if started.is_ok() {
        std::process::exit(0);
    }
}

fn main() {
    #[cfg(target_os = "linux")]
    leave_terminal();
    let (wake_chats, chats) = channel();
    let (wake_limits, limits) = channel();
    // dati finti per le immagini pubbliche: niente chat vere
    let demo = std::env::args().any(|a| a == "--demo");
    tauri::Builder::default()
        // un secondo avvio mostra la finestra di quello già aperto
        .plugin(tauri_plugin_single_instance::init(|app, _, _| show_main(app, "overview")))
        .plugin(tauri_plugin_autostart::init(tauri_plugin_autostart::MacosLauncher::LaunchAgent, None))
        .plugin(tauri_plugin_opener::init())
        .invoke_handler(tauri::generate_handler![init, refresh, save_settings, impact, set_autostart, open_main, open_repo, update_status, open_releases, fit_panel, hide_panel, quit])
        .setup(move |app| {
            let handle = app.handle().clone();
            #[cfg(target_os = "macos")]
            app.set_activation_policy(tauri::ActivationPolicy::Accessory);
            let lang = first_language();
            let model = if demo { Model::demo(&lang, Utc::now()) } else { Model::new(load_settings(&handle)) };
            let appearance = model.settings.appearance.clone();
            let first_run = model.settings.tools.is_empty();
            app.manage(Shared {
                model: Mutex::new(model),
                lang: Mutex::new(lang),
                page: Mutex::new("overview".into()),
                anchor: Mutex::new(Anchor::Corner),
                panel_hidden: Mutex::new(Instant::now() - Duration::from_secs(1)),
                wake_chats,
                wake_limits,
                demo,
            });
            apply_theme(&handle, &appearance);
            build_tray(&handle)?;
            if !demo {
                start_reading(&handle, chats, limits);
            }
            publish(&handle);
            if first_run || demo {
                show_main(&handle, "overview");
            }
            Ok(())
        })
        .on_window_event(|window, event| match event {
            WindowEvent::Focused(false) if window.label() == "panel" => {
                *lock(&shared(window.app_handle()).panel_hidden) = Instant::now();
                let _ = window.hide();
            }
            WindowEvent::CloseRequested { api, .. } if window.label() == "panel" => {
                api.prevent_close();
                let _ = window.hide();
            }
            #[cfg(target_os = "macos")]
            WindowEvent::Destroyed if window.label() == "main" => {
                let _ = window.app_handle().set_activation_policy(tauri::ActivationPolicy::Accessory);
            }
            _ => {}
        })
        .run(tauri::generate_context!())
        .expect("VAIKIAN non parte");
}
