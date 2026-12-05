use super::{Call, Chat, Prompt};
use chrono::{DateTime, Utc};
use serde::Serialize;
use std::collections::HashMap;

const BLOCK: f64 = 30.0 * 60.0;

fn seconds(from: DateTime<Utc>, to: DateTime<Utc>) -> f64 {
    (to - from).num_milliseconds() as f64 / 1000.0
}

/// Peso degli ultimi 30 minuti diviso la media dei blocchi attivi dei 14 giorni precedenti.
pub fn pace<'a>(calls: impl IntoIterator<Item = &'a Call>, now: DateTime<Utc>) -> Option<f64> {
    let mut blocks: HashMap<i64, f64> = HashMap::new();
    for call in calls {
        let index = (seconds(call.time, now) / BLOCK) as i64;
        if (0..=14 * 48).contains(&index) {
            *blocks.entry(index).or_default() += call.weight();
        }
    }
    let current = blocks.remove(&0).unwrap_or(0.0);
    let past: Vec<f64> = blocks.into_values().filter(|w| *w > 0.0).collect();
    if past.is_empty() {
        return None;
    }
    Some(current / (past.iter().sum::<f64>() / past.len() as f64))
}

pub fn hourly<'a>(calls: impl IntoIterator<Item = &'a Call>, now: DateTime<Utc>, hours: usize) -> Vec<f64> {
    let mut result = vec![0.0; hours];
    for call in calls {
        let ago = (seconds(call.time, now) / 3600.0).floor() as i64;
        if ago >= 0 && (ago as usize) < hours {
            result[hours - 1 - ago as usize] += call.weight();
        }
    }
    result
}

#[derive(Debug, Clone, Serialize)]
pub struct Request {
    pub text: String,
    pub time: DateTime<Utc>,
    pub weight: f64,
    pub calls: Vec<Call>,
    pub session: String,
}

pub fn requests<'a>(calls: impl IntoIterator<Item = &'a (String, Call)>, prompts: &[Prompt]) -> Vec<Request> {
    let mut by_session: HashMap<&str, Vec<&Prompt>> = HashMap::new();
    for prompt in prompts {
        by_session.entry(&prompt.session).or_default().push(prompt);
    }
    by_session.values_mut().for_each(|v| v.sort_by_key(|p| p.time));
    let mut groups: HashMap<(&str, DateTime<Utc>), Request> = HashMap::new();
    for (session, call) in calls {
        let Some(list) = by_session.get(session.as_str()) else { continue };
        let after = list.partition_point(|p| p.time <= call.time);
        let Some(prompt) = after.checked_sub(1).map(|i| list[i]) else { continue };
        let group = groups.entry((&prompt.session, prompt.time)).or_insert_with(|| Request {
            text: prompt.text.clone(),
            time: prompt.time,
            weight: 0.0,
            calls: Vec::new(),
            session: session.clone(),
        });
        group.weight += call.weight();
        group.calls.push(call.clone());
    }
    let mut out: Vec<Request> = groups.into_values().collect();
    out.sort_by(|a, b| b.weight.total_cmp(&a.weight).then_with(|| b.time.cmp(&a.time)));
    out
}

/// Testo di una richiesta pronto da mostrare: senza allegati, su una riga, tagliato tra parole. Vuoto se c'erano solo allegati.
pub fn clean_prompt(text: &str, limit: usize) -> String {
    let mut stripped = String::new();
    let mut rest = text;
    while let Some(c) = rest.chars().next() {
        let skip = if let Some(quoted) = rest.strip_prefix("@\"").and_then(|r| r.find('"')) {
            quoted + 3
        } else if c == '@' && rest[1..].chars().next().is_some_and(|n| !n.is_whitespace()) {
            rest.find(char::is_whitespace).unwrap_or(rest.len())
        } else if let Some(end) = rest.strip_prefix("[Image").and_then(|r| r.find(']')) {
            end + 7
        } else {
            0
        };
        if skip == 0 {
            stripped.push(c);
            rest = &rest[c.len_utf8()..];
        } else {
            stripped.push(' ');
            rest = &rest[skip..];
        }
    }
    let mut out = String::new();
    for word in stripped.split_whitespace() {
        let next = if out.is_empty() { word.to_string() } else { format!("{out} {word}") };
        if next.chars().count() > limit {
            if out.is_empty() {
                out = word.chars().take(limit).collect();
            }
            return out + "…";
        }
        out = next;
    }
    out
}

/// Un consiglio: `key` è la chiave di traduzione, `arg` un dato da inserire nella frase.
#[derive(Debug, Clone, PartialEq, Serialize, Default)]
pub struct Tip {
    pub key: &'static str,
    pub arg: Option<String>,
    /// Per la chat lunga: progetto, ultima richiesta e quando.
    pub folder: Option<String>,
    pub last: Option<String>,
    pub time: Option<DateTime<Utc>>,
}

impl Tip {
    pub fn new(key: &'static str) -> Self {
        Tip { key, ..Default::default() }
    }
}

pub fn tips(today: &[Request], chats: &HashMap<String, Chat>) -> Vec<Tip> {
    let calls = || today.iter().flat_map(|r| &r.calls);
    let total: f64 = calls().map(Call::weight).sum();
    let agents: f64 = calls().filter(|c| c.is_agent).map(Call::weight).sum();
    let sum: f64 = today.iter().map(|r| r.weight).sum();
    let mut result = Vec::new();
    // La chat lunga si riconosce dal titolo; se manca, dall'ultima richiesta.
    if let Some(long) = today.iter().filter(|r| r.calls.iter().any(|c| c.cache_read > 150_000)).max_by_key(|r| r.time) {
        let chat = chats.get(&long.session);
        let said = clean_prompt(&long.text, 90);
        result.push(Tip {
            key: "tip.long",
            arg: Some(chat.and_then(|c| c.title.clone()).unwrap_or_else(|| clean_prompt(&long.text, 35))),
            folder: chat.and_then(|c| c.folder.clone()),
            last: (!said.is_empty()).then_some(said),
            time: Some(long.time),
        });
    }
    if agents > 0.3 * total {
        result.push(Tip::new("tip.agents"));
    }
    if today.iter().any(|r| r.calls.len() <= 2 && r.calls.iter().any(|c| c.model.contains("opus") || c.model.contains("fable"))) {
        result.push(Tip::new("tip.lighter"));
    }
    if today.len() >= 2 && today.iter().any(|r| r.weight > 0.2 * sum) {
        result.push(Tip::new("tip.split"));
    }
    if result.is_empty() {
        result.push(Tip::new("tip.ok"));
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::Duration;

    fn now() -> DateTime<Utc> {
        DateTime::from_timestamp(1_000_000_000, 0).unwrap()
    }
    fn call(minutes_ago: f64, input: i64) -> Call {
        Call {
            id: format!("{minutes_ago}-{input}"),
            time: now() - Duration::milliseconds((minutes_ago * 60_000.0) as i64),
            model: "sonnet".into(),
            is_agent: false,
            input,
            output: 0,
            cache_write: 0,
            cache_read: 0,
            source: "claude",
        }
    }
    fn request(weight: f64, calls: Vec<Call>) -> Request {
        Request { text: "t".into(), time: now(), weight, calls, session: String::new() }
    }

    #[test]
    fn pace_cases() {
        assert_eq!(pace(&[], now()), None);
        assert_eq!(pace(&[call(5.0, 100)], now()), None);
        assert_eq!(pace(&[call(100.0, 100), call(5.0, 200)], now()), Some(2.0));
        assert_eq!(pace(&[call(100.0, 100)], now()), Some(0.0));
        assert_eq!(pace(&[call(15.0 * 24.0 * 60.0, 100), call(5.0, 200)], now()), None);
    }

    #[test]
    fn hourly_oldest_first() {
        assert_eq!(hourly(&[call(5.0, 1), call(65.0, 2), call(600.0, 9)], now(), 3), [0.0, 2.0, 1.0]);
    }

    #[test]
    fn requests_assigned_per_session_and_sorted() {
        let prompt = |ago: i64, s: &str, t: &str| Prompt { time: now() - Duration::seconds(ago), session: s.into(), text: t.into() };
        let prompts = [prompt(600, "a", "primo"), prompt(300, "a", "secondo"), prompt(60, "b", "altro")];
        let calls: Vec<(String, Call)> = [("a", 8.0, 10), ("a", 4.0, 20), ("a", 0.5, 30), ("b", 0.5, 5), ("c", 1.0, 999)]
            .map(|(s, m, i)| (s.to_string(), call(m, i)))
            .into();
        let result = requests(&calls, &prompts);
        assert_eq!(result.iter().map(|r| r.text.as_str()).collect::<Vec<_>>(), ["secondo", "primo", "altro"]);
        assert_eq!(result.iter().map(|r| r.weight).collect::<Vec<_>>(), [50.0, 10.0, 5.0]);
    }

    #[test]
    fn clean_prompt_cases() {
        assert_eq!(clean_prompt(r#"@"/Users/x/Downloads/WhatsApp Chat.zip" controlla questo"#, 60), "controlla questo");
        assert_eq!(clean_prompt(r#"@"/a/b.png""#, 60), "");
        assert_eq!(clean_prompt("[Image #1] guarda", 60), "guarda");
        assert_eq!(clean_prompt("a\n\n  b\tc", 60), "a b c");
        assert_eq!(clean_prompt("uno due tre quattro cinque sei sette", 20), "uno due tre quattro…");
        assert_eq!(clean_prompt("supercalifragilistichespiralidoso", 10), "supercalif…");
        assert_eq!(clean_prompt("perché @ è così @src/a.rs", 60), "perché @ è così");
    }

    #[test]
    fn tip_cases() {
        let none = HashMap::new();
        let keys = |r: &[Request]| tips(r, &none).iter().map(|t| t.key).collect::<Vec<_>>();
        let small = || request(10.0, vec![call(1.0, 10), call(1.0, 0), call(1.0, 0)]);
        let even = |extra: Request| (0..6).map(|_| small()).chain([extra]).collect::<Vec<_>>();
        assert_eq!(keys(&(0..6).map(|_| small()).collect::<Vec<_>>()), ["tip.ok"]);
        assert_eq!(keys(&[]), ["tip.ok"]);
        let with = |c: Call| even(request(1.0, vec![c.clone(), c.clone(), c]));
        let long = with(Call { cache_read: 150_001, ..call(1.0, 0) });
        assert_eq!(keys(&long), ["tip.long"]);
        assert_eq!(tips(&long, &none)[0].arg.as_deref(), Some("t")); // senza titolo si usa la richiesta
        assert_eq!(keys(&with(Call { is_agent: true, ..call(1.0, 100) })), ["tip.agents"]);
        assert_eq!(keys(&even(request(1.0, vec![Call { model: "claude-opus".into(), ..call(1.0, 1) }]))), ["tip.lighter"]);
        assert_eq!(keys(&[small(), request(90.0, small().calls)]), ["tip.split"]);
    }

    #[test]
    fn long_chat_tip_says_which_chat() {
        let c = Call { cache_read: 200_000, ..call(0.0, 1) };
        let r = Request { text: "continua pure".into(), time: c.time, weight: 1.0, calls: vec![c], session: "s1".into() };
        let chats = HashMap::from([("s1".to_string(), Chat { title: Some("Sito negozio".into()), folder: Some("negozio".into()) })]);
        let tip = &tips(&[r], &chats)[0];
        assert_eq!(tip.arg.as_deref(), Some("Sito negozio"));
        assert_eq!(tip.folder.as_deref(), Some("negozio"));
        assert_eq!(tip.last.as_deref(), Some("continua pure"));
    }

    /// Le due lingue devono avere le stesse frasi.
    #[test]
    fn language_files_match() {
        let keys = |text: &str| {
            let map: std::collections::BTreeMap<String, String> = serde_json::from_str(text).unwrap();
            map.into_keys().collect::<Vec<_>>()
        };
        assert_eq!(keys(include_str!("../../../../lang/it.json")), keys(include_str!("../../../../lang/en.json")));
    }
}
