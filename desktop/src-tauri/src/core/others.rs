//! Lettori degli strumenti che non si possono leggere "a righe nuove": il file cambiato si rilegge intero.
//! Formati ricavati dai progetti open source ccusage e CodexBar.
use super::{first_chars, for_each_line, iso, walk, Call, Limit, Limits, Parsed, Prompt, Store};
use chrono::{DateTime, Utc};
use rusqlite::{Connection, OpenFlags};
use serde_json::Value;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::SystemTime;

fn object(data: &[u8]) -> Option<Value> {
    serde_json::from_slice::<Value>(data).ok().filter(Value::is_object)
}

fn lines(data: &[u8]) -> Vec<Value> {
    let mut out = Vec::new();
    for_each_line(data, |line| out.extend(object(line)));
    out
}

fn list(value: &Value) -> &[Value] {
    value.as_array().map_or(&[], Vec::as_slice)
}

fn date(value: &Value) -> Option<DateTime<Utc>> {
    if let Some(n) = value.as_f64() {
        let ms = if n > 1e11 { n } else { n * 1000.0 };
        return DateTime::from_timestamp_millis(ms as i64);
    }
    iso(value.as_str()?)
}

fn int(object: &Value, key: &str) -> i64 {
    object[key].as_i64().or_else(|| object[key].as_f64().map(|f| f as i64)).unwrap_or(0)
}

/// Il testo di un contenuto che può essere stringa o lista di pezzi `{text}`.
fn text(content: &Value) -> String {
    match content.as_str() {
        Some(s) => s.into(),
        None => list(content).iter().filter_map(|b| b["text"].as_str()).collect::<Vec<_>>().join(" "),
    }
}

struct Collector {
    source: &'static str,
    out: Parsed,
}

#[derive(Default)]
struct Tokens {
    input: i64,
    output: i64,
    write: i64,
    read: i64,
}

impl Collector {
    fn new(source: &'static str) -> Self {
        Collector { source, out: Parsed::default() }
    }

    fn call(&mut self, id: &str, session: &str, time: DateTime<Utc>, model: &Value, t: Tokens) {
        if t.input + t.output + t.write + t.read <= 0 {
            return;
        }
        let call = Call {
            id: format!("{}-{id}", self.source),
            time,
            model: model.as_str().unwrap_or("").into(),
            is_agent: false,
            input: t.input.max(0),
            output: t.output,
            cache_write: t.write,
            cache_read: t.read,
            source: self.source,
        };
        self.out.calls.push((session.into(), call));
    }

    fn prompt(&mut self, session: &str, time: DateTime<Utc>, said: &str) {
        if !said.is_empty() && !said.starts_with('<') {
            self.out.prompts.push(Prompt { time, session: session.into(), text: first_chars(said, 600) });
        }
    }
}

fn id_or(value: &Value, index: usize) -> String {
    value.as_str().map_or_else(|| index.to_string(), str::to_string)
}

/// Gemini CLI: `~/.gemini/tmp/*/chats/*.json(l)`.
pub fn parse_gemini(data: &[u8], file: &str) -> Parsed {
    let mut out = Collector::new("gemini");
    let whole = object(data);
    let records = match whole.as_ref().and_then(|w| w["messages"].as_array()) {
        Some(m) => m.clone(),
        None => lines(data),
    };
    let session = whole
        .as_ref()
        .and_then(|w| w["sessionId"].as_str())
        .or_else(|| records.iter().find_map(|r| r["sessionId"].as_str()))
        .unwrap_or(file)
        .to_string();
    for (i, r) in records.iter().enumerate() {
        let Some(time) = date(&r["timestamp"]) else { continue };
        if r["type"] == "user" {
            out.prompt(&session, time, &text(&r["content"]));
        }
        let t = &r["tokens"];
        if !t.is_object() {
            continue;
        }
        let cached = int(t, "cached");
        let id = format!("{session}-{}", id_or(&r["id"], i));
        out.call(&id, &session, time, &r["model"], Tokens { input: int(t, "input") - cached, output: int(t, "output") + int(t, "thoughts"), read: cached, write: 0 });
    }
    out.out
}

/// Qwen Code: `~/.qwen/projects/*/chats/*.jsonl`.
pub fn parse_qwen(data: &[u8], file: &str) -> Parsed {
    let mut out = Collector::new("qwen");
    for (i, r) in lines(data).iter().enumerate() {
        let Some(time) = date(&r["timestamp"]) else { continue };
        let session = r["sessionId"].as_str().unwrap_or(file);
        if r["type"] == "user" {
            out.prompt(session, time, &text(&r["message"]["parts"]));
        }
        let u = &r["usageMetadata"];
        if r["type"] != "assistant" || !u.is_object() {
            continue;
        }
        let cached = int(u, "cachedContentTokenCount");
        let id = format!("{session}-{}", id_or(&r["uuid"], i));
        out.call(&id, session, time, &r["model"], Tokens { input: int(u, "promptTokenCount") - cached, output: int(u, "candidatesTokenCount") + int(u, "thoughtsTokenCount"), read: cached, write: 0 });
    }
    out.out
}

/// Amp: `~/.local/share/amp/threads/*.json`.
pub fn parse_amp(data: &[u8], file: &str) -> Parsed {
    let mut out = Collector::new("amp");
    let Some(thread) = object(data) else { return out.out };
    let session = thread["id"].as_str().unwrap_or(file);
    let created = date(&thread["created"]);
    for (i, m) in list(&thread["messages"]).iter().enumerate() {
        let u = &m["usage"];
        let Some(time) = date(&u["timestamp"]).or_else(|| date(&m["timestamp"])).or_else(|| date(&m["meta"]["sentAt"])).or(created) else { continue };
        if m["role"] == "user" {
            out.prompt(session, time, &text(&m["content"]));
        }
        if !u.is_object() {
            continue;
        }
        out.call(&format!("{session}-{i}"), session, time, &u["model"], Tokens { input: int(u, "inputTokens"), output: int(u, "outputTokens"), write: int(u, "cacheCreationInputTokens"), read: int(u, "cacheReadInputTokens") });
    }
    out.out
}

/// GitHub Copilot CLI: `~/.copilot/session-state/*/events.jsonl`.
pub fn parse_copilot(data: &[u8], file: &str) -> Parsed {
    let mut records = Collector::new("copilot");
    let mut totals = Collector::new("copilot");
    let add = |out: &mut Collector, id: &str, time, model: &Value, u: &Value| {
        let (read, write) = (int(u, "cacheReadTokens"), int(u, "cacheWriteTokens"));
        out.call(id, file, time, model, Tokens { input: int(u, "inputTokens") - read - write, output: int(u, "outputTokens"), write, read });
    };
    for (i, e) in lines(data).iter().enumerate() {
        let body = &e["data"];
        let (Some(time), true) = (date(&e["timestamp"]), body.is_object()) else { continue };
        match e["type"].as_str() {
            Some("user.message") => records.prompt(file, time, body["content"].as_str().unwrap_or("")),
            Some("session.usage_record") => {
                let u = &body["usage"];
                if u.is_object() {
                    add(&mut records, &format!("{file}-{i}"), time, &u["model"], u);
                }
            }
            Some("session.shutdown") => {
                for (model, metrics) in body["modelMetrics"].as_object().into_iter().flatten() {
                    let u = &metrics["usage"];
                    if u.is_object() {
                        add(&mut totals, &format!("{file}-{i}-{model}"), time, &Value::from(model.as_str()), u);
                    }
                }
            }
            _ => {}
        }
    }
    // I totali di fine sessione ripetono le singole voci: valgono solo se le voci mancano.
    if records.out.calls.is_empty() {
        records.out.calls = totals.out.calls;
    }
    records.out
}

fn open_code(out: &mut Collector, m: &Value, id: &str, session: &str, said: &str) {
    let Some(time) = date(&m["time"]["created"]) else { return };
    if m["role"] == "user" {
        out.prompt(session, time, said);
    }
    let t = &m["tokens"];
    if t.is_object() {
        let cache = &t["cache"];
        out.call(id, session, time, &m["modelID"], Tokens { input: int(t, "input"), output: int(t, "output") + int(t, "reasoning"), write: int(cache, "write"), read: int(cache, "read") });
    }
}

/// OpenCode vecchio formato: un file per messaggio in `storage/message/<chat>/`.
pub fn parse_open_code_message(data: &[u8], file: &str) -> Parsed {
    let mut out = Collector::new("opencode");
    if let Some(m) = object(data) {
        open_code(&mut out, &m, m["id"].as_str().unwrap_or(file), m["sessionID"].as_str().unwrap_or(""), m["summary"]["title"].as_str().unwrap_or(""));
    }
    out.out
}

/// OpenCode nuovo formato: database SQLite, aperto in sola lettura.
pub fn read_open_code_database(path: &Path, since: DateTime<Utc>) -> Parsed {
    let mut out = Collector::new("opencode");
    let query = "SELECT m.id, m.session_id, m.data,
               (SELECT json_extract(p.data, '$.text') FROM part p
                 WHERE p.message_id = m.id AND json_extract(p.data, '$.type') = 'text' LIMIT 1)
        FROM message m WHERE m.time_created >= ?1";
    let mut read = || -> rusqlite::Result<()> {
        let db = Connection::open_with_flags(path, OpenFlags::SQLITE_OPEN_READ_ONLY)?;
        let mut statement = db.prepare(query)?;
        let mut rows = statement.query([since.timestamp_millis().max(0)])?;
        while let Some(row) = rows.next()? {
            let column = |i| row.get::<_, Option<String>>(i).ok().flatten().unwrap_or_default();
            if let Some(m) = object(column(2).as_bytes()) {
                open_code(&mut out, &m, &column(0), &column(1), &column(3));
            }
        }
        Ok(())
    };
    let _ = read(); // un database illeggibile vale zero, come sul Mac
    out.out
}

/// Quanto è piena la memoria dell'ultima chat OpenCode (token dell'ultimo messaggio / finestra del modello), in %.
/// `models` è il suo elenco dei modelli; vale solo per chat degli ultimi due giorni.
pub fn open_code_context(database: &Path, models: &Path, now: DateTime<Utc>) -> Option<i64> {
    let db = Connection::open_with_flags(database, OpenFlags::SQLITE_OPEN_READ_ONLY).ok()?;
    let since = (now - chrono::Duration::days(2)).timestamp_millis();
    let mut statement = db.prepare("SELECT data FROM message WHERE time_created >= ?1 AND json_extract(data, '$.role') = 'assistant' ORDER BY time_created DESC LIMIT 5").ok()?;
    let rows: Vec<String> = statement.query_map([since], |row| row.get(0)).ok()?.flatten().collect();
    let (message, used) = rows.iter().filter_map(|r| serde_json::from_str::<Value>(r).ok()).find_map(|m| {
        let t = &m["tokens"];
        let total = [int(t, "total"), int(t, "input") + int(t, "output") + int(t, "reasoning") + int(&t["cache"], "read") + int(&t["cache"], "write")].into_iter().max()?;
        (total > 0).then_some((m, total))
    })?;
    let list: Value = serde_json::from_slice(&std::fs::read(models).ok()?).ok()?;
    let window = list[message["providerID"].as_str()?]["models"][message["modelID"].as_str()?]["limit"]["context"].as_i64().filter(|w| *w > 0)?;
    Some((used * 100 / window).clamp(0, 999))
}

type Accept = fn(&Path) -> bool;
type Parse = fn(&Path, DateTime<Utc>) -> Parsed;

/// Rilegge solo i file cambiati; il resto viene dalla memoria.
pub struct FileStore {
    root: PathBuf,
    accept: Accept,
    parse: Parse,
    cache: HashMap<PathBuf, (SystemTime, Parsed)>,
}

impl FileStore {
    pub fn new(root: PathBuf, accept: Accept, parse: Parse) -> Self {
        FileStore { root, accept, parse, cache: HashMap::new() }
    }
}

impl Store for FileStore {
    fn load(&mut self, since: DateTime<Utc>) -> Parsed {
        let mut all = Parsed::default();
        for path in walk(&self.root) {
            if !(self.accept)(&path) {
                continue;
            }
            // I database scrivono prima nel file "-wal": conta la modifica più recente dei due.
            let mut wal = path.clone().into_os_string();
            wal.push("-wal");
            let stamps = [path.clone(), wal.into()].into_iter().filter_map(|p| std::fs::metadata(p).and_then(|m| m.modified()).ok());
            let Some(modified) = stamps.max() else { continue };
            if DateTime::<Utc>::from(modified) < since {
                continue;
            }
            if self.cache.get(&path).map(|c| c.0) != Some(modified) {
                self.cache.insert(path.clone(), (modified, (self.parse)(&path, since)));
            }
            let parsed = &self.cache[&path].1;
            all.calls.extend(parsed.calls.iter().cloned());
            all.prompts.extend(parsed.prompts.iter().cloned());
        }
        all
    }
}

/// Antigravity: quota letta con `agy -p /usage --output-format json`.
pub fn parse_antigravity_usage(data: &[u8]) -> Option<Limits> {
    let report = object(data)?;
    if report["status"] != "SUCCESS" {
        return None;
    }
    let (mut session, mut week): (Option<Limit>, Option<Limit>) = (None, None);
    for bucket in report["command"]["data"]["groups"].as_array()?.iter().flat_map(|g| list(&g["buckets"])) {
        let either = |a: &str, b: &str| if bucket[a].is_null() { &bucket[b] } else { &bucket[a] };
        if bucket["disabled"] == true {
            continue;
        }
        let Some(left) = either("remaining_fraction", "remainingFraction").as_f64() else { continue };
        let name = ["window", "bucket_id", "bucketId", "id"].iter().filter_map(|k| bucket[*k].as_str()).collect::<Vec<_>>().join(" ").to_lowercase();
        let limit = Limit { percent: ((1.0 - left) * 100.0).round() as i64, reset: "—".into(), reset_date: date(either("reset_time", "resetTime")), minutes: None };
        // Tra i vari modelli vale il più consumato.
        let slot = if name.contains("week") { &mut week } else { &mut session };
        if slot.as_ref().is_none_or(|old| limit.percent >= old.percent) {
            *slot = Some(limit);
        }
    }
    Limits::some(session, week)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::test_dir;

    #[test]
    fn opencode_context_is_the_last_message_over_the_model_window() {
        let dir = test_dir("opencode-context");
        let db = dir.join("o.db");
        let c = Connection::open(&db).unwrap();
        c.execute_batch("CREATE TABLE message (id text, session_id text, time_created integer, time_updated integer, data text);").unwrap();
        let now = Utc::now();
        let row = |ms: i64, total: i64| format!("INSERT INTO message VALUES ('m{ms}','s',{ms},{ms},'{{\"role\":\"assistant\",\"providerID\":\"p\",\"modelID\":\"m\",\"tokens\":{{\"total\":{total},\"input\":{total},\"output\":0,\"reasoning\":0,\"cache\":{{\"read\":0,\"write\":0}}}}}}');");
        c.execute_batch(&row(now.timestamp_millis() - 2000, 50_000)).unwrap();
        c.execute_batch(&row(now.timestamp_millis() - 1000, 0)).unwrap();
        drop(c);
        let models = dir.join("models.json");
        std::fs::write(&models, r#"{"p":{"models":{"m":{"limit":{"context":200000}}}}}"#).unwrap();
        assert_eq!(open_code_context(&db, &models, now), Some(25));
        assert_eq!(open_code_context(&db, &dir.join("manca.json"), now), None);
    }

    fn check(p: Parsed, input: i64, output: i64, read: i64, prompt: &str) {
        assert_eq!(p.calls.len(), 1);
        let c = &p.calls[0].1;
        assert_eq!((c.input, c.output, c.cache_read), (input, output, read));
        assert_eq!(p.prompts.iter().map(|p| p.text.as_str()).collect::<Vec<_>>(), [prompt]);
    }

    #[test]
    fn gemini() {
        check(parse_gemini(br#"{"sessionId":"s","messages":[{"type":"user","timestamp":"2026-12-01T10:00:00Z","content":"ciao"},{"id":"1","type":"gemini","timestamp":"2026-12-01T10:00:01Z","model":"g","tokens":{"input":100,"output":10,"cached":40,"thoughts":5}}]}"#, "f"), 60, 15, 40, "ciao");
    }

    #[test]
    fn qwen() {
        let text = concat!(
            r#"{"type":"user","timestamp":"2026-12-01T10:00:00.000Z","sessionId":"s","message":{"parts":[{"text":"ciao"}]}}"#,
            "\n",
            r#"{"type":"assistant","uuid":"u","timestamp":"2026-12-01T10:00:01.000Z","sessionId":"s","usageMetadata":{"promptTokenCount":100,"candidatesTokenCount":10,"thoughtsTokenCount":5,"cachedContentTokenCount":40}}"#
        );
        check(parse_qwen(text.as_bytes(), "f"), 60, 15, 40, "ciao");
    }

    #[test]
    fn amp() {
        check(parse_amp(br#"{"id":"t","created":1764583200000,"messages":[{"role":"user","content":[{"type":"text","text":"ciao"}]},{"role":"assistant","usage":{"inputTokens":60,"outputTokens":15,"cacheReadInputTokens":40,"timestamp":"2026-12-01T10:00:01Z"}}]}"#, "f"), 60, 15, 40, "ciao");
    }

    #[test]
    fn copilot() {
        let usage = r#""inputTokens":100,"outputTokens":15,"cacheReadTokens":40"#;
        let text = format!(
            "{}\n{{\"type\":\"session.usage_record\",\"timestamp\":\"2026-12-01T10:00:01Z\",\"data\":{{\"usage\":{{{usage}}}}}}}\n{{\"type\":\"session.shutdown\",\"timestamp\":\"2026-12-01T10:00:02Z\",\"data\":{{\"modelMetrics\":{{\"m\":{{\"usage\":{{{usage}}}}}}}}}}}",
            r#"{"type":"user.message","timestamp":"2026-12-01T10:00:00Z","data":{"content":"ciao"}}"#
        );
        check(parse_copilot(text.as_bytes(), "f"), 60, 15, 40, "ciao");
    }

    #[test]
    fn open_code_message() {
        let p = parse_open_code_message(br#"{"id":"m","sessionID":"s","role":"assistant","time":{"created":1764583200000},"tokens":{"input":60,"output":10,"reasoning":5,"cache":{"read":40,"write":0}}}"#, "f");
        assert_eq!((p.calls[0].1.output, p.calls[0].1.source), (15, "opencode"));
    }

    #[test]
    fn open_code_database() {
        let path = test_dir("opencode").join("o.db");
        let db = Connection::open(&path).unwrap();
        db.execute_batch(
            r#"CREATE TABLE message(id TEXT, session_id TEXT, time_created INTEGER, data TEXT);
               CREATE TABLE part(message_id TEXT, data TEXT);
               INSERT INTO message VALUES('m','s',1764583200000,'{"role":"user","time":{"created":1764583200000},"tokens":{"input":7}}');
               INSERT INTO part VALUES('m','{"type":"text","text":"ciao"}');"#,
        )
        .unwrap();
        check(read_open_code_database(&path, DateTime::UNIX_EPOCH), 7, 0, 0, "ciao");
    }

    #[test]
    fn antigravity() {
        let l = parse_antigravity_usage(br#"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"buckets":[{"bucket_id":"a-5h","remaining_fraction":0.75},{"bucket_id":"b-5h","remaining_fraction":0.4},{"bucket_id":"a-weekly","window":"weekly","remaining_fraction":0.9}]}]}}}"#).unwrap();
        assert_eq!((l.session.unwrap().percent, l.week.unwrap().percent), (60, 10));
    }
}
