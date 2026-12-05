use super::{parse_codex, update_chat, Chat, CodexReading, Limits};
use chrono::{DateTime, Utc};
use serde::Serialize;
use serde_json::Value;
use std::collections::HashMap;
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::SystemTime;

#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Call {
    pub id: String,
    pub time: DateTime<Utc>,
    pub model: String,
    pub is_agent: bool,
    pub input: i64,
    pub output: i64,
    pub cache_write: i64,
    pub cache_read: i64,
    /// Strumento di provenienza ("claude", "codex", "gemini"…).
    pub source: &'static str,
}

impl Call {
    pub fn weight(&self) -> f64 {
        self.input as f64 + 5.0 * self.output as f64 + 1.25 * self.cache_write as f64 + 0.1 * self.cache_read as f64
    }
    pub fn tokens(&self) -> i64 {
        self.input + self.output + self.cache_write + self.cache_read
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Prompt {
    pub time: DateTime<Utc>,
    pub session: String,
    pub text: String,
}

/// Chiamate (con la loro chat) e richieste.
#[derive(Debug, Clone, Default)]
pub struct Parsed {
    pub calls: Vec<(String, Call)>,
    pub prompts: Vec<Prompt>,
}

/// Chiunque sappia dare chiamate e richieste da una certa data in poi.
pub trait Store: Send {
    fn load(&mut self, since: DateTime<Utc>) -> Parsed;
    /// Titolo e cartella di ogni chat, per riconoscerla.
    fn chats(&self) -> Option<&HashMap<String, Chat>> {
        None
    }
    /// Limiti scritti da Codex nelle sue chat: vale la lettura più recente.
    fn codex_limits(&self, _now: DateTime<Utc>) -> Option<Limits> {
        None
    }
}

pub(crate) fn iso(text: &str) -> Option<DateTime<Utc>> {
    DateTime::parse_from_rfc3339(text).ok().map(|d| d.with_timezone(&Utc))
}

/// Chiama `body` per ogni riga non vuota, lavorando sui byte.
pub(crate) fn for_each_line(data: &[u8], mut body: impl FnMut(&[u8])) {
    // I risultati degli strumenti sono le righe più grosse e non servono: saltati senza leggerli.
    let skip = memchr::memmem::Finder::new(br#""type":"tool_result""#);
    let mut start = 0;
    for end in memchr::memchr_iter(b'\n', data).chain(std::iter::once(data.len())) {
        let line = &data[start.min(data.len())..end];
        if !line.is_empty() && !(line.len() > 2_000 && skip.find(line).is_some()) {
            body(line);
        }
        start = end + 1;
    }
}

pub(crate) fn first_chars(text: &str, n: usize) -> String {
    text.chars().take(n).collect()
}

pub fn parse_log(data: &[u8], session: &str, is_agent: bool) -> (Vec<Call>, Vec<Prompt>) {
    let (mut calls, mut prompts) = (Vec::new(), Vec::new());
    for_each_line(data, |line| {
        let Ok(e) = serde_json::from_slice::<Value>(line) else { return };
        let Some(time) = e["timestamp"].as_str().and_then(iso) else { return };
        let message = &e["message"];
        if !message.is_object() {
            return;
        }
        match e["type"].as_str() {
            Some("assistant") => {
                let usage = &message["usage"];
                let id = if e["requestId"].is_null() { &e["uuid"] } else { &e["requestId"] };
                let (true, Some(id)) = (usage.is_object(), id.as_str()) else { return };
                let n = |key: &str| usage[key].as_i64().unwrap_or(0);
                calls.push(Call {
                    id: id.into(),
                    time,
                    model: message["model"].as_str().unwrap_or("").into(),
                    is_agent,
                    input: n("input_tokens"),
                    output: n("output_tokens"),
                    cache_write: n("cache_creation_input_tokens"),
                    cache_read: n("cache_read_input_tokens"),
                    source: "claude",
                });
            }
            Some("user") => {
                if ["isMeta", "isSidechain", "isCompactSummary"].iter().any(|k| e[*k].as_bool() == Some(true)) {
                    return;
                }
                let origin = e["origin"]["kind"].as_str();
                if origin.is_some_and(|o| o != "human") {
                    return;
                }
                let mut said = message["content"].as_str().map(str::to_string);
                if let Some(blocks) = message["content"].as_array() {
                    let has = |kind: &str| blocks.iter().any(|b| b["type"] == kind);
                    if has("tool_result") {
                        return;
                    }
                    let mut joined = blocks.iter().filter_map(|b| b["text"].as_str()).collect::<Vec<_>>().join(" ");
                    if joined.is_empty() && has("image") {
                        joined = "(immagine)".into();
                    }
                    said = Some(joined);
                }
                let Some(said) = said else { return };
                if said.is_empty() || (origin != Some("human") && said.starts_with('<')) {
                    return;
                }
                prompts.push(Prompt { time, session: session.into(), text: first_chars(&said, 600) });
            }
            _ => {}
        }
    });
    (calls, prompts)
}

/// Una riga per ogni blocco di risposta ripete lo stesso consumo: tiene il valore più alto.
pub fn dedup(calls: impl IntoIterator<Item = Call>) -> Vec<Call> {
    let mut best: HashMap<String, Call> = HashMap::new();
    for call in calls {
        match best.get_mut(&call.id) {
            Some(old) if call.weight() >= old.weight() => *old = call,
            Some(_) => {}
            None => {
                best.insert(call.id.clone(), call);
            }
        }
    }
    let mut out: Vec<Call> = best.into_values().collect();
    out.sort_by(|a, b| a.time.cmp(&b.time).then_with(|| a.id.cmp(&b.id)));
    out
}

/// Un file da rileggere.
struct Job {
    path: PathBuf,
    size: u64,
    is_agent: bool,
    file: LogFile,
}

/// Legge i file su più core. Al massimo quattro, e uno resta libero: l'app non deve farsi sentire.
fn read_all(jobs: &mut [Job], is_codex: bool) {
    // prima i più grossi, così nessun core resta alla fine con il file più lungo
    jobs.sort_by_key(|j| std::cmp::Reverse(j.size));
    let cores = std::thread::available_parallelism().map_or(1, |n| n.get());
    let workers = cores.saturating_sub(1).clamp(1, 4).min(jobs.len());
    let queue = Mutex::new(jobs.iter_mut());
    std::thread::scope(|scope| {
        for _ in 0..workers {
            scope.spawn(|| loop {
                let next = queue.lock().unwrap_or_else(|e| e.into_inner()).next();
                let Some(job) = next else { break };
                job.file.read(&job.path, job.is_agent, is_codex);
            });
        }
    });
}

/// Tutti i file sotto `root`, senza seguire i collegamenti a cartelle.
pub(crate) fn walk(root: &Path) -> Vec<PathBuf> {
    let mut out = Vec::new();
    let mut stack = vec![root.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let Ok(entries) = fs::read_dir(dir) else { continue };
        for entry in entries.flatten() {
            match entry.file_type() {
                Ok(t) if t.is_dir() => stack.push(entry.path()),
                Ok(_) => out.push(entry.path()),
                Err(_) => {}
            }
        }
    }
    out.sort();
    out
}

#[derive(Default)]
struct LogFile {
    modified: Option<SystemTime>,
    offset: u64,
    calls: Vec<Call>,
    prompts: Vec<Prompt>,
    session: String,
    model: String,
    codex: Option<CodexReading>,
    chat: Chat,
}

impl LogFile {
    fn consume(&mut self, data: &[u8], is_agent: bool, is_codex: bool) {
        if !is_agent {
            update_chat(&mut self.chat, data);
        }
        if is_codex {
            let (calls, prompts, reading) = parse_codex(data, &self.session, &mut self.model);
            self.calls.extend(calls);
            self.prompts.extend(prompts);
            self.codex = reading.or(self.codex.take());
        } else {
            let (calls, prompts) = parse_log(data, &self.session, is_agent);
            self.calls.extend(calls);
            self.prompts.extend(prompts);
        }
        self.offset += data.len() as u64;
    }

    /// Le chat crescono solo in coda: legge a blocchi e solo le righe aggiunte dall'ultima volta.
    fn read(&mut self, path: &Path, is_agent: bool, is_codex: bool) {
        let Ok(mut handle) = File::open(path) else { return };
        let size = handle.metadata().map(|m| m.len()).unwrap_or(0);
        if size < self.offset {
            // file riscritto: si riparte
            *self = LogFile { session: std::mem::take(&mut self.session), modified: self.modified, ..Default::default() };
        }
        if handle.seek(SeekFrom::Start(self.offset)).is_err() {
            return;
        }
        let mut pending: Vec<u8> = Vec::new();
        loop {
            let old = pending.len();
            match (&mut handle).take(1 << 20).read_to_end(&mut pending) {
                Ok(0) | Err(_) => break,
                Ok(_) => {}
            }
            // si cerca l'ultimo "a capo" solo nella parte nuova: righe enormi non costano il quadrato
            if let Some(end) = memchr::memrchr(b'\n', &pending[old..]) {
                let rest = pending.split_off(old + end + 1);
                self.consume(&pending, is_agent, is_codex);
                pending = rest;
            }
        }
        // Ultima riga senza "a capo": si prende solo se è già un JSON completo.
        if !pending.is_empty() && serde_json::from_slice::<serde::de::IgnoredAny>(&pending).is_ok() {
            self.consume(&pending, is_agent, is_codex);
        }
        self.calls = dedup(std::mem::take(&mut self.calls));
    }
}

pub struct LogStore {
    root: PathBuf,
    is_codex: bool,
    cache: HashMap<PathBuf, LogFile>,
    latest: Option<CodexReading>,
    chats: HashMap<String, Chat>,
}

impl LogStore {
    pub fn new(root: impl Into<PathBuf>, is_codex: bool) -> Self {
        Self { root: root.into(), is_codex, cache: HashMap::new(), latest: None, chats: HashMap::new() }
    }
}

impl Store for LogStore {
    fn load(&mut self, since: DateTime<Utc>) -> Parsed {
        let mut calls = Vec::new();
        let mut sessions: HashMap<String, String> = HashMap::new();
        let mut prompts = Vec::new();
        let mut found = Vec::new();
        let mut jobs = Vec::new();
        for path in walk(&self.root) {
            if path.extension().is_none_or(|e| e != "jsonl") {
                continue;
            }
            let Ok(meta) = fs::metadata(&path) else { continue };
            let Ok(modified) = meta.modified() else { continue };
            if DateTime::<Utc>::from(modified) < since {
                continue;
            }
            found.push(path.clone());
            if self.cache.get(&path).and_then(|f| f.modified) == Some(modified) {
                continue;
            }
            let mut file = self.cache.remove(&path).unwrap_or_default();
            let parts: Vec<String> = path.iter().map(|c| c.to_string_lossy().into_owned()).collect();
            let agents = parts.iter().rposition(|p| p == "subagents").filter(|&i| i > 0);
            file.session = match agents {
                Some(i) => parts[i - 1].clone(),
                None => path.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default(),
            };
            file.modified = Some(modified);
            jobs.push(Job { path, size: meta.len(), is_agent: agents.is_some(), file });
        }
        read_all(&mut jobs, self.is_codex);
        self.cache.extend(jobs.into_iter().map(|j| (j.path, j.file)));
        // i risultati si uniscono sempre nello stesso ordine, qualunque core abbia finito prima
        for path in found {
            let Some(file) = self.cache.get(&path) else { continue };
            for call in &file.calls {
                sessions.insert(call.id.clone(), file.session.clone());
            }
            if file.chat != Chat::default() {
                self.chats.insert(file.session.clone(), file.chat.clone());
            }
            calls.extend(file.calls.iter().cloned());
            prompts.extend(file.prompts.iter().cloned());
            if let Some(reading) = &file.codex {
                if self.latest.as_ref().is_none_or(|l| reading.time > l.time) {
                    self.latest = Some(reading.clone());
                }
            }
        }
        let calls = dedup(calls)
            .into_iter()
            .map(|c| (sessions.get(&c.id).cloned().unwrap_or_default(), c))
            .collect();
        Parsed { calls, prompts }
    }

    fn chats(&self) -> Option<&HashMap<String, Chat>> {
        Some(&self.chats)
    }

    fn codex_limits(&self, now: DateTime<Utc>) -> Option<Limits> {
        self.latest.as_ref()?.limits(now)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::test_dir;

    fn assistant(id: &str, input: i64, output: i64, write: i64, read: i64) -> String {
        format!(r#"{{"type":"assistant","requestId":"{id}","timestamp":"2026-01-01T10:00:00.000Z","message":{{"model":"m","usage":{{"input_tokens":{input},"output_tokens":{output},"cache_creation_input_tokens":{write},"cache_read_input_tokens":{read}}}}}}}"#)
    }
    fn user(extra: &str, content: &str) -> String {
        format!(r#"{{"type":"user","timestamp":"2026-01-01T09:00:00.000Z",{extra}"message":{{"content":{content}}}}}"#)
    }
    fn texts(text: &str) -> Vec<String> {
        parse_log(text.as_bytes(), "s", false).1.into_iter().map(|p| p.text).collect()
    }
    fn ids(p: Parsed) -> Vec<String> {
        let mut v: Vec<String> = p.calls.into_iter().map(|c| c.1.id).collect();
        v.sort();
        v
    }

    #[test]
    fn duplicates_count_once_with_highest_value() {
        let text = [assistant("r1", 10, 2, 0, 0), assistant("r1", 10, 20, 0, 0), "{rotto".into(), "".into(), r#"{"type":"assistant","message":{}}"#.into()].join("\n");
        let calls = dedup(parse_log(text.as_bytes(), "s", false).0);
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].weight(), 110.0);
    }

    #[test]
    fn cache_weights() {
        assert_eq!(parse_log(assistant("r2", 0, 0, 100, 1000).as_bytes(), "s", false).0[0].weight(), 225.0);
    }

    #[test]
    fn only_human_messages_are_prompts() {
        let text = [
            user(r#""origin":{"kind":"human"},"#, r#""ciao""#),
            user(r#""isMeta":true,"#, r#""meta""#),
            user(r#""isSidechain":true,"#, r#""agente""#),
            user(r#""isCompactSummary":true,"#, r#""riassunto""#),
            user("", r#"[{"type":"tool_result","content":"x"}]"#),
            user("", r#""<tag>x</tag>""#),
            user(r#""origin":{"kind":"task-notification"},"#, r#""avviso""#),
        ]
        .join("\n");
        assert_eq!(texts(&text), ["ciao"]);
        assert_eq!(texts(&user(r#""origin":{"kind":"human"},"#, r#"[{"type":"image"}]"#)), ["(immagine)"]);
    }

    #[test]
    fn store_reads_agent_files_and_dedups_across_files() {
        let root = test_dir("agents");
        let agents = root.join("p/sess/subagents");
        fs::create_dir_all(&agents).unwrap();
        fs::write(root.join("p/sess.jsonl"), assistant("r1", 1, 1, 0, 0)).unwrap();
        fs::write(agents.join("agent-a.jsonl"), [assistant("r1", 1, 1, 0, 0), assistant("r9", 1, 1, 0, 0)].join("\n")).unwrap();
        let loaded = LogStore::new(&root, false).load(DateTime::UNIX_EPOCH);
        assert_eq!(loaded.calls.len(), 2);
        assert!(loaded.calls.iter().all(|c| c.0 == "sess"));
        assert!(loaded.calls.iter().find(|c| c.1.id == "r9").unwrap().1.is_agent);
    }

    /// Righe aggiunte dopo la prima lettura: contate una volta sola.
    #[test]
    fn store_reads_only_new_lines() {
        let root = test_dir("new-lines");
        let path = root.join("s.jsonl");
        let line = |id: &str| assistant(id, 0, 1, 0, 0);
        fs::write(&path, format!("{}\n{}", line("a"), &line("b")[..20])).unwrap();
        let mut store = LogStore::new(&root, false);
        assert_eq!(ids(store.load(DateTime::UNIX_EPOCH)), ["a"]);
        fs::write(&path, format!("{}\n{}\n", line("a"), line("b"))).unwrap();
        let later = SystemTime::now() + std::time::Duration::from_secs(5);
        File::options().write(true).open(&path).unwrap().set_modified(later).unwrap();
        assert_eq!(ids(store.load(DateTime::UNIX_EPOCH)), ["a", "b"]);
    }

    /// Tanti file letti in parallelo: nessuno perso, nessuno contato due volte, anche rileggendo.
    #[test]
    fn store_reads_many_files_in_parallel() {
        let root = test_dir("parallel");
        for i in 0..40 {
            fs::write(root.join(format!("s{i}.jsonl")), format!("{}\n", assistant(&format!("r{i}"), 1, 1, 0, 0))).unwrap();
        }
        let mut store = LogStore::new(&root, false);
        for _ in 0..2 {
            let loaded = store.load(DateTime::UNIX_EPOCH);
            assert_eq!(loaded.calls.len(), 40);
            assert!(loaded.calls.iter().all(|(session, call)| session[1..] == call.id[1..]));
        }
    }

    /// Una riga più lunga del blocco di lettura (1 MB) resta intera.
    #[test]
    fn store_joins_lines_across_blocks() {
        let root = test_dir("blocks");
        let long = user(r#""origin":{"kind":"human"},"#, &format!("\"{}\"", "x".repeat(3 << 20)));
        fs::write(root.join("s.jsonl"), format!("{long}\n{}\n", assistant("a", 1, 1, 0, 0))).unwrap();
        let loaded = LogStore::new(&root, false).load(DateTime::UNIX_EPOCH);
        assert_eq!((loaded.calls.len(), loaded.prompts.len()), (1, 1));
        assert_eq!(loaded.prompts[0].text.len(), 600);
    }
}
