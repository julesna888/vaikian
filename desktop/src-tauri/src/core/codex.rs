use super::{first_chars, for_each_line, iso, Call, Limit, Limits, Prompt};
use chrono::{DateTime, Utc};
use serde_json::Value;

#[derive(Debug, Clone)]
pub struct Window {
    pub percent: f64,
    pub minutes: i64,
    pub reset: Option<DateTime<Utc>>,
}

/// Ultimi limiti trovati in una chat di Codex.
#[derive(Debug, Clone)]
pub struct CodexReading {
    pub time: DateTime<Utc>,
    pub windows: Vec<Window>,
    pub plan: Option<String>,
}

impl CodexReading {
    /// Le durate le decide il piano: con due finestre la più corta va per prima, una sola va al posto
    /// giusto secondo la durata (fino a un giorno è quella breve). Un reset già passato riporta a zero.
    pub fn limits(&self, now: DateTime<Utc>) -> Option<Limits> {
        let limit = |w: &&Window| {
            let expired = w.reset.is_some_and(|r| r <= now);
            Limit {
                percent: if expired { 0 } else { w.percent.round() as i64 },
                reset: "—".into(),
                reset_date: if expired { None } else { w.reset },
                minutes: Some(w.minutes),
            }
        };
        let mut windows: Vec<&Window> = self.windows.iter().collect();
        windows.sort_by_key(|w| w.minutes);
        let (session, week) = match windows.as_slice() {
            [short, .., long] => (Some(limit(short)), Some(limit(long))),
            [only] if only.minutes <= 1440 => (Some(limit(only)), None),
            [only] => (None, Some(limit(only))),
            [] => (None, None),
        };
        Limits::some(session, week).map(|l| Limits { plan: self.plan.clone(), ..l })
    }
}

/// Chat di Codex (`~/.codex/sessions`). `model` passa da un blocco di righe al successivo.
pub fn parse_codex(data: &[u8], session: &str, model: &mut String) -> (Vec<Call>, Vec<Prompt>, Option<CodexReading>) {
    let (mut calls, mut prompts, mut reading) = (Vec::new(), Vec::new(), None);
    for_each_line(data, |line| {
        let Ok(e) = serde_json::from_slice::<Value>(line) else { return };
        let payload = &e["payload"];
        if !payload.is_object() {
            return;
        }
        if e["type"] == "turn_context" {
            if let Some(m) = payload["model"].as_str() {
                *model = m.into();
            }
            return;
        }
        let (true, Some(time)) = (e["type"] == "event_msg", e["timestamp"].as_str().and_then(iso)) else { return };
        match payload["type"].as_str() {
            Some("user_message") => {
                let said = payload["message"].as_str().unwrap_or("");
                if !said.is_empty() && !said.starts_with('<') {
                    prompts.push(Prompt { time, session: session.into(), text: first_chars(said, 600) });
                }
            }
            Some("token_count") => {
                let windows: Vec<Window> = ["primary", "secondary"]
                    .iter()
                    .filter_map(|name| {
                        let w = &payload["rate_limits"][name];
                        Some(Window {
                            percent: w["used_percent"].as_f64()?,
                            minutes: w["window_minutes"].as_i64()?,
                            reset: w["resets_at"].as_f64().and_then(|s| DateTime::from_timestamp(s as i64, 0)),
                        })
                    })
                    .collect();
                if !windows.is_empty() {
                    let plan = payload["rate_limits"]["plan_type"].as_str().map(|p| first_chars(p, 20));
                    reading = Some(CodexReading { time, windows, plan });
                }
                let last = &payload["info"]["last_token_usage"];
                let Some(total) = payload["info"]["total_token_usage"]["total_tokens"].as_i64() else { return };
                if !last.is_object() {
                    return;
                }
                let n = |key: &str| last[key].as_i64().unwrap_or(0);
                // Codex ripete lo stesso conteggio: il totale progressivo della chat identifica la chiamata.
                calls.push(Call {
                    id: format!("codex-{session}-{total}"),
                    time,
                    model: model.clone(),
                    is_agent: false,
                    input: (n("input_tokens") - n("cached_input_tokens")).max(0),
                    output: n("output_tokens"),
                    cache_write: 0,
                    cache_read: n("cached_input_tokens"),
                    source: "codex",
                });
            }
            _ => {}
        }
    });
    (calls, prompts, reading)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::dedup;

    #[test]
    fn codex_calls_and_limits() {
        let count = r#"{"timestamp":"2026-12-01T10:00:01.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":130},"last_token_usage":{"input_tokens":100,"cached_input_tokens":40,"output_tokens":30}},"rate_limits":{"primary":{"used_percent":11.0,"window_minutes":300,"resets_at":2000000000},"secondary":{"used_percent":40.0,"window_minutes":10080,"resets_at":1000}}}}"#;
        let text = [
            r#"{"timestamp":"2026-12-01T09:59:00.000Z","type":"turn_context","payload":{"model":"gpt-x"}}"#,
            r#"{"timestamp":"2026-12-01T10:00:00.000Z","type":"event_msg","payload":{"type":"user_message","message":"ciao"}}"#,
            count,
            count,
        ]
        .join("\n");
        let mut model = String::new();
        let (calls, prompts, reading) = parse_codex(text.as_bytes(), "s", &mut model);
        let calls = dedup(calls);
        assert_eq!(calls.len(), 1);
        assert_eq!((calls[0].input, calls[0].cache_read, calls[0].model.as_str()), (60, 40, "gpt-x"));
        assert_eq!(prompts.iter().map(|p| p.text.as_str()).collect::<Vec<_>>(), ["ciao"]);
        let limits = reading.unwrap().limits(DateTime::from_timestamp(1_800_000_000, 0).unwrap()).unwrap();
        assert_eq!(limits.session.unwrap().percent, 11);
        assert_eq!(limits.week.unwrap().percent, 0); // reset già passato
    }

    #[test]
    fn the_plan_decides_how_long_the_windows_are() {
        let now = Utc::now();
        let of = |minutes: &[i64]| {
            let windows = minutes.iter().map(|&m| Window { percent: 0.0, minutes: m, reset: None }).collect();
            let l = CodexReading { time: now, windows, plan: Some("go".into()) }.limits(now).unwrap();
            assert_eq!(l.plan.as_deref(), Some("go"));
            (l.session.and_then(|x| x.minutes), l.week.and_then(|x| x.minutes))
        };
        assert_eq!(of(&[43_200]), (None, Some(43_200)));
        assert_eq!(of(&[300]), (Some(300), None));
        assert_eq!(of(&[43_200, 10_080]), (Some(10_080), Some(43_200)));
    }
}
