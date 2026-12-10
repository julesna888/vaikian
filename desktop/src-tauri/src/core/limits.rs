use chrono::{DateTime, Datelike, Duration, NaiveDateTime, TimeZone, Utc};
use chrono_tz::Tz;
use serde::Serialize;
use std::collections::HashMap;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Instant;

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Limit {
    pub percent: i64,
    pub reset: String,
    pub reset_date: Option<DateTime<Utc>>,
    /// durata della finestra in minuti, quando lo strumento la dice (o è nota dalla sua riga)
    pub minutes: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Limits {
    pub session: Option<Limit>,
    pub week: Option<Limit>,
    /// nome del piano, quando lo strumento lo scrive (Codex)
    pub plan: Option<String>,
}

impl Limits {
    pub(crate) fn some(session: Option<Limit>, week: Option<Limit>) -> Option<Limits> {
        (session.is_some() || week.is_some()).then_some(Limits { session, week, plan: None })
    }
}

pub fn parse_usage(result: &str, now: DateTime<Utc>) -> Limits {
    let limit = |label: &str, minutes: i64| {
        result.lines().find_map(|line| {
            let rest = line.strip_prefix(label)?.strip_prefix(": ")?;
            // Claude Code 2.1.337 mette "2h 19m of 5h · " prima di "resets".
            let (percent, tail) = rest.split_once("% used · ")?;
            let (_, reset) = tail.split_once("resets ")?;
            if reset.is_empty() || !percent.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            Some(Limit { percent: percent.parse().ok()?, reset: reset.into(), reset_date: reset_date(reset, now), minutes: Some(minutes) })
        })
    };
    let week = limit("Current week (all models)", 10_080);
    // Senza una finestra aperta Claude omette la riga delle 5 ore: vale zero, e la card le mostra entrambe.
    // Se la riga c'è ma non si legge, il formato è cambiato: meglio non inventare.
    let idle = week.is_some() && !result.contains("Current session");
    let session = if idle {
        Some(Limit { percent: 0, reset: "—".into(), reset_date: None, minutes: Some(300) })
    } else {
        limit("Current session", 300)
    };
    Limits { session, week, plan: None }
}

/// "Dec 3 at 6pm (Europe/Rome)": l'anno non c'è, si deduce da `now`.
fn reset_date(text: &str, now: DateTime<Utc>) -> Option<DateTime<Utc>> {
    let (when, zone) = text.split_once(" (")?;
    let zone: Tz = zone.strip_suffix(')')?.parse().ok()?;
    let (day, time) = when.split_once(" at ")?;
    if time.len() < 3 || !time.is_ascii() {
        return None;
    }
    let (clock, half) = time.split_at(time.len() - 2);
    let minutes = if clock.contains(':') { "" } else { ":00" };
    let year = now.with_timezone(&zone).year();
    [year, year + 1].iter().find_map(|y| {
        let text = format!("{day} {y} {clock}{minutes}{half}");
        let naive = NaiveDateTime::parse_from_str(&text, "%b %d %Y %I:%M%p").ok()?;
        let date = zone.from_local_datetime(&naive).earliest()?.with_timezone(&Utc);
        (date > now - Duration::days(1)).then_some(date)
    })
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize)]
#[serde(tag = "state", content = "date", rename_all = "camelCase")]
pub enum Forecast {
    /// letture troppo poche o troppo vicine
    Measuring,
    /// il limite non si raggiunge prima del reset
    Safe,
    EndsAt(DateTime<Utc>),
}

type Reading = (DateTime<Utc>, i64);

pub fn forecast(readings: &[Reading], reset_date: Option<DateTime<Utc>>) -> Forecast {
    match last_run(readings) {
        Some((first, last)) if (last.0 - first.0).num_seconds() >= 300 => {
            eta(readings, reset_date).map_or(Forecast::Safe, Forecast::EndsAt)
        }
        _ => Forecast::Measuring,
    }
}

/// Prima e ultima lettura dopo l'ultimo calo (un calo significa che il limite è ripartito).
fn last_run(readings: &[Reading]) -> Option<(Reading, Reading)> {
    let mut start = 0;
    for i in 1..readings.len() {
        if readings[i].1 < readings[i - 1].1 {
            start = i;
        }
    }
    Some((*readings.get(start)?, *readings.last()?))
}

/// Quando si arriva al 100% con la pendenza tra prima e ultima lettura.
pub fn eta(readings: &[Reading], reset_date: Option<DateTime<Utc>>) -> Option<DateTime<Utc>> {
    let (first, last) = last_run(readings)?;
    let millis = (last.0 - first.0).num_milliseconds();
    if millis < 300_000 || last.1 <= first.1 {
        return None;
    }
    let left = (100 - last.1) as f64 * millis as f64 / (last.1 - first.1) as f64;
    let date = last.0 + Duration::milliseconds(left as i64);
    if reset_date.is_some_and(|r| date > r) {
        return None;
    }
    Some(date)
}

/// Un comando senza finestre: su Windows altrimenti lampeggia un terminale.
fn command(path: &Path) -> Command {
    #[allow(unused_mut)]
    let mut command = Command::new(path);
    #[cfg(windows)]
    std::os::windows::process::CommandExt::creation_flags(&mut command, 0x0800_0000);
    command
}

/// Crea (se serve) una cartella in cui, su Unix, può scrivere solo l'utente.
fn private_folder(path: PathBuf) -> Option<PathBuf> {
    let mut builder = std::fs::DirBuilder::new();
    builder.recursive(true);
    #[cfg(unix)]
    std::os::unix::fs::DirBuilderExt::mode(&mut builder, 0o700);
    builder.create(&path).ok()?;
    #[cfg(unix)]
    std::fs::set_permissions(&path, std::os::unix::fs::PermissionsExt::from_mode(0o700)).ok()?;
    Some(path)
}

/// Esegue un comando; None se non parte, fallisce o supera il tempo.
pub(crate) fn run_command(path: &Path, arguments: &[&str], environment: &HashMap<String, String>, timeout: std::time::Duration) -> Option<Vec<u8>> {
    let mut child = command(path)
        .args(arguments)
        .env_clear()
        .envs(environment)
        // mai in /tmp: `claude` leggerebbe impostazioni lasciate lì da altri utenti, comandi compresi
        .current_dir(private_folder(home().join(".cache/vaikian/run"))?)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let mut pipe = child.stdout.take()?;
    let (send, receive) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let mut data = Vec::new();
        let _ = pipe.read_to_end(&mut data);
        let _ = send.send(data);
    });
    let deadline = Instant::now() + timeout;
    let data = receive.recv_timeout(timeout).ok();
    while data.is_some() && Instant::now() < deadline {
        match child.try_wait() {
            Ok(Some(status)) => return data.filter(|_| status.success()),
            Ok(None) => std::thread::sleep(std::time::Duration::from_millis(20)),
            Err(_) => break,
        }
    }
    let _ = child.kill();
    let _ = child.wait();
    None
}

pub(crate) fn home() -> PathBuf {
    std::env::home_dir().unwrap_or_default()
}

fn environment() -> HashMap<String, String> {
    std::env::vars_os().filter_map(|(k, v)| Some((k.into_string().ok()?, v.into_string().ok()?))).collect()
}

/// Nomi con cui un programma può essere installato.
fn names(program: &str) -> Vec<String> {
    if cfg!(windows) {
        vec![format!("{program}.exe"), format!("{program}.cmd")]
    } else {
        vec![program.into()]
    }
}

/// Dove cercare i programmi: cartelle solite, poi il PATH.
fn program_folders() -> Vec<PathBuf> {
    let home = home();
    let mut out = Vec::new();
    if let Ok(entries) = std::fs::read_dir(home.join(".nvm/versions/node")) {
        let mut versions: Vec<PathBuf> = entries.flatten().map(|e| e.path()).collect();
        let number = |p: &PathBuf| -> Vec<u32> {
            p.file_name().map(|n| n.to_string_lossy().trim_start_matches('v').split('.').filter_map(|x| x.parse().ok()).collect()).unwrap_or_default()
        };
        versions.sort_by_key(|p| std::cmp::Reverse(number(p)));
        out.extend(versions.into_iter().map(|v| v.join("bin")));
    }
    for sub in [".local/bin", ".claude/local", ".npm-global/bin", ".bun/bin", ".volta/bin"] {
        out.push(home.join(sub));
    }
    if cfg!(windows) {
        if let Some(roaming) = std::env::var_os("APPDATA") {
            out.push(PathBuf::from(roaming).join("npm"));
        }
    } else {
        out.extend(["/usr/local/bin", "/opt/homebrew/bin"].map(PathBuf::from));
    }
    if let Some(path) = std::env::var_os("PATH") {
        out.extend(std::env::split_paths(&path));
    }
    out
}

pub(crate) fn find_program(program: &str) -> Option<PathBuf> {
    program_folders().iter().flat_map(|f| names(program).into_iter().map(move |n| f.join(n))).find(|p| p.is_file())
}

/// Ultima spiaggia (non su Windows): chiede alla shell dell'utente dove sta `claude`.
fn claude_from_shell() -> Option<PathBuf> {
    if cfg!(windows) {
        return None;
    }
    let shell = std::env::var("SHELL").unwrap_or_else(|_| "/bin/bash".into());
    let data = run_command(Path::new(&shell), &["-lic", "command -v claude"], &environment(), std::time::Duration::from_secs(10))?;
    let path = PathBuf::from(String::from_utf8_lossy(&data).lines().last()?);
    path.is_file().then_some(path)
}

/// Il `claude` dentro l'estensione di VS Code, per chi non ha installato quello da terminale.
fn claude_from_vscode(home: &Path) -> Option<PathBuf> {
    [".vscode", ".vscode-server", ".vscode-insiders"]
        .iter()
        .filter_map(|editor| std::fs::read_dir(home.join(editor).join("extensions")).ok())
        .flat_map(|entries| entries.flatten())
        .filter_map(|entry| {
            let name = entry.file_name().into_string().ok()?;
            let version = name.strip_prefix("anthropic.claude-code-")?.split('-').next()?;
            let version: Vec<u32> = version.split('.').filter_map(|x| x.parse().ok()).collect();
            let folder = entry.path().join("resources/native-binary");
            let binary = names("claude").into_iter().map(|n| folder.join(n)).find(|p| p.is_file())?;
            Some((version, binary))
        })
        .max()
        .map(|(_, binary)| binary)
}

/// PATH con davanti `folder`: il comando trova i programmi installati accanto a sé (es. `node`).
fn with_path(environment: &mut HashMap<String, String>, folder: &Path) {
    let old = std::env::var_os("PATH").unwrap_or_default();
    let all = std::iter::once(folder.to_path_buf()).chain(std::env::split_paths(&old));
    if let Ok(joined) = std::env::join_paths(all) {
        environment.retain(|k, _| !k.eq_ignore_ascii_case("PATH"));
        environment.insert("PATH".into(), joined.to_string_lossy().into_owned());
    }
}

pub fn fetch_usage() -> Option<Limits> {
    let claude = find_program("claude").or_else(claude_from_shell).or_else(|| claude_from_vscode(&home()))?;
    let mut environment = environment();
    // Chiavi ereditate dal terminale cambierebbero account.
    for key in ["ANTHROPIC_API_KEY", "CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CONFIG_DIR"] {
        environment.retain(|k, _| !k.eq_ignore_ascii_case(key));
    }
    // Accesso separato opzionale; senza, usa l'account normale di `claude`.
    let own = home().join(".claude-widget");
    if own.exists() {
        environment.insert("CLAUDE_CONFIG_DIR".into(), own.to_string_lossy().into_owned());
    }
    with_path(&mut environment, claude.parent()?);
    let data = run_command(&claude, &["-p", "/usage", "--output-format", "json", "--no-session-persistence"], &environment, std::time::Duration::from_secs(30))?;
    let json: serde_json::Value = serde_json::from_slice(&data).ok()?;
    let limits = parse_usage(json["result"].as_str()?, Utc::now());
    Limits::some(limits.session, limits.week)
}

/// Cartella con finti `open` e `xdg-open` che falliscono. Sta sotto la cartella utente e solo lui può
/// scriverci: in `/tmp`, su Linux, un altro utente potrebbe metterci i suoi programmi e farli eseguire.
#[cfg(unix)]
fn browser_blocker(parent: &Path) -> Option<PathBuf> {
    use std::os::unix::fs::symlink;
    let folder = private_folder(parent.join("noopen"))?;
    for name in ["open", "xdg-open"] {
        let link = folder.join(name);
        let _ = symlink("/usr/bin/false", &link);
        // senza il blocco al suo posto, `agy` non si avvia
        if std::fs::read_link(&link).ok()? != Path::new("/usr/bin/false") {
            return None;
        }
    }
    Some(folder)
}

/// `agy` non deve mai aprire il browser da solo: nel suo PATH i comandi che lo aprono falliscono.
#[cfg(unix)]
pub fn fetch_antigravity_usage(binary: &Path) -> Option<Limits> {
    let blocker = browser_blocker(&home().join(".cache/vaikian"))?;
    let mut environment = environment();
    let path = format!("{}:{}:/bin", blocker.display(), binary.parent()?.display());
    environment.insert("PATH".into(), path);
    environment.insert("BROWSER".into(), "/usr/bin/false".into());
    environment.insert("AGY_CLI_DISABLE_AUTO_UPDATE".into(), "true".into());
    let data = run_command(binary, &["-p", "/usage", "--output-format", "json"], &environment, std::time::Duration::from_secs(60))?;
    super::parse_antigravity_usage(&data)
}

/// Su Windows non c'è un modo sicuro per impedire ad `agy` di aprire il browser: la quota non si chiede.
#[cfg(not(unix))]
pub fn fetch_antigravity_usage(_binary: &Path) -> Option<Limits> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::iso;

    fn now() -> DateTime<Utc> {
        iso("2026-12-01T18:00:00Z").unwrap()
    }
    fn at(minutes: i64) -> DateTime<Utc> {
        now() + Duration::minutes(minutes)
    }

    #[test]
    fn newest_vscode_claude() {
        let home = std::env::temp_dir().join(format!("vaikian-vscode-{}", std::process::id()));
        for version in ["2.1.9", "2.1.337"] {
            let folder = home.join(format!(".vscode/extensions/anthropic.claude-code-{version}-linux-x64/resources/native-binary"));
            std::fs::create_dir_all(&folder).unwrap();
            std::fs::write(folder.join(&names("claude")[0]), "").unwrap();
        }
        let found = claude_from_vscode(&home).unwrap();
        std::fs::remove_dir_all(&home).unwrap();
        assert!(found.to_string_lossy().contains("2.1.337"));
    }

    #[test]
    fn real_text() {
        let l = parse_usage(
            "You are currently using your subscription\n\nCurrent session: 20% used · resets Dec 1 at 11:49pm (Europe/Rome)\nCurrent week (all models): 3% used · resets Dec 3 at 6pm (Europe/Rome)\nCurrent week (Fable): 41% used · resets Dec 3 at 5:59pm (Europe/Rome)",
            now(),
        );
        let (s, w) = (l.session.unwrap(), l.week.unwrap());
        assert_eq!((s.percent, w.percent), (20, 3));
        assert_eq!(s.reset_date, iso("2026-12-01T22:49:00Z"));
        assert_eq!(w.reset_date, iso("2026-12-03T17:00:00Z"));
    }

    #[test]
    fn new_year_and_missing_rows() {
        let new = parse_usage("Current session: 12% used · 2h 19m of 5h · resets Dec 1 at 11:49pm (Europe/Rome)\nCurrent week (all models): 8% used · day 1 of 7 · resets Dec 3 at 6pm (Europe/Rome)", now());
        assert_eq!(new.session.map(|l| (l.percent, l.reset)), Some((12, "Dec 1 at 11:49pm (Europe/Rome)".into())));
        assert_eq!(new.week.map(|l| l.percent), Some(8));
        let l = parse_usage("Current week (all models): 3% used · resets Jan 2 at 6pm (Europe/Rome)", now());
        // senza finestra aperta Claude non manda la riga delle 5 ore: è a zero, non sconosciuta
        let s = l.session.unwrap();
        assert_eq!((s.percent, s.reset.as_str(), s.reset_date), (0, "—", None));
        assert!(parse_usage("Current session: formato nuovo\nCurrent week (all models): 3% used · resets Jan 2 at 6pm (Europe/Rome)", now()).session.is_none());
        assert_eq!(l.week.unwrap().reset_date, iso("2027-01-02T17:00:00Z"));
        let none = parse_usage("boh", now());
        assert!(none.session.is_none() && none.week.is_none());
    }

    #[test]
    fn eta_cases() {
        let up = [(at(0), 20), (at(10), 30)];
        assert_eq!(eta(&up, None), Some(at(80)));
        assert_eq!(eta(&up, Some(at(60))), None);
        assert_eq!(eta(&[(at(0), 20)], None), None);
        assert_eq!(eta(&[(at(0), 20), (at(4), 30)], None), None);
        assert_eq!(eta(&[(at(0), 20), (at(10), 20)], None), None);
        assert_eq!(eta(&[(at(0), 50), (at(10), 5)], None), None);
    }

    #[test]
    fn forecast_cases() {
        use Forecast::*;
        assert_eq!(forecast(&[(at(0), 20)], None), Measuring);
        assert_eq!(forecast(&[(at(0), 20), (at(4), 25)], None), Measuring);
        assert_eq!(forecast(&[(at(0), 20), (at(10), 30)], None), EndsAt(at(80)));
        assert_eq!(forecast(&[(at(0), 20), (at(10), 30)], Some(at(60))), Safe);
        assert_eq!(forecast(&[(at(0), 20), (at(10), 20)], None), Safe);
        assert_eq!(forecast(&[(at(0), 50), (at(10), 5)], None), Measuring);
    }

    #[cfg(unix)]
    #[test]
    fn browser_blocker_is_private_and_refuses_strangers() {
        use std::os::unix::fs::PermissionsExt;
        let parent = crate::core::test_dir("noopen");
        let folder = browser_blocker(&parent).unwrap();
        assert_eq!(std::fs::metadata(&folder).unwrap().permissions().mode() & 0o777, 0o700);
        assert!(browser_blocker(&parent).is_some()); // la seconda volta riusa i collegamenti
        std::fs::remove_file(folder.join("open")).unwrap();
        std::fs::write(folder.join("open"), "intruso").unwrap();
        assert!(browser_blocker(&parent).is_none());
    }

    #[cfg(unix)]
    #[test]
    fn commands_run_in_a_private_folder() {
        use std::os::unix::fs::PermissionsExt;
        let out = run_command(Path::new("/bin/pwd"), &[], &HashMap::new(), std::time::Duration::from_secs(5)).unwrap();
        let folder = PathBuf::from(String::from_utf8_lossy(&out).trim());
        assert!(folder.ends_with(".cache/vaikian/run"), "{folder:?}");
        assert_eq!(std::fs::metadata(folder).unwrap().permissions().mode() & 0o777, 0o700);
    }

    #[cfg(unix)]
    #[test]
    fn command_failure_and_timeout() {
        let run = |p: &str, a: &[&str], s| run_command(Path::new(p), a, &HashMap::new(), std::time::Duration::from_secs(s));
        assert!(run("/usr/bin/false", &[], 5).is_none());
        assert!(run("/non/esiste", &[], 5).is_none());
        let start = Instant::now();
        assert!(run("/bin/sleep", &["10"], 1).is_none());
        assert!(start.elapsed().as_secs() < 5);
    }
}
