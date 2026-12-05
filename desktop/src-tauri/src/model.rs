//! Lo stato dell'app (porting di `Model`, `Reader` e `BarLabel` in `App.swift`).
use crate::core::*;
use chrono::{DateTime, Duration, Local, TimeZone, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};

const IT: &str = include_str!("../../../lang/it.json");
const EN: &str = include_str!("../../../lang/en.json");
pub const LOGO: &str = include_str!("../../../assets/logo.svg");

/// Frasi della lingua; quelle che mancano arrivano dall'inglese, quelle con ".desktop" vincono qui.
pub fn strings(lang: &str) -> BTreeMap<String, String> {
    let read = |text: &str| serde_json::from_str::<BTreeMap<String, String>>(text).unwrap_or_default();
    let mut out = read(EN);
    if lang == "it" {
        out.extend(read(IT));
    }
    let own: Vec<(String, String)> = out.iter().filter_map(|(k, v)| Some((k.strip_suffix(".desktop")?.to_string(), v.clone()))).collect();
    out.extend(own);
    out
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub tools: Vec<Tool>,
    /// "system", "light" o "dark"
    pub appearance: String,
    /// "both", "session", "week", "pace" o "iconOnly"
    pub bar: String,
}

impl Default for Settings {
    fn default() -> Self {
        Settings { tools: Vec::new(), appearance: "system".into(), bar: "both".into() }
    }
}

impl Settings {
    /// In ordine fisso e senza doppioni.
    pub fn tidy(mut self) -> Self {
        self.tools.sort();
        self.tools.dedup();
        self
    }
}

#[derive(Default)]
pub struct Snapshot {
    pub codex: Option<Limits>,
    pub today: HashMap<Tool, (i64, usize)>,
    pub total: f64,
    pub pace: Option<f64>,
    pub hours: Vec<f64>,
    pub requests: Vec<Request>,
    pub tips: Vec<Tip>,
    pub chats: HashMap<String, Chat>,
}

#[derive(Default)]
pub struct Reader {
    stores: HashMap<Tool, Box<dyn Store>>,
}

impl Reader {
    /// Legge solo gli strumenti accesi.
    pub fn snapshot(&mut self, now: DateTime<Utc>, enabled: &[Tool]) -> Snapshot {
        let since = now - Duration::days(15);
        let day = now.with_timezone(&Local).date_naive().and_hms_opt(0, 0, 0);
        let midnight = day.and_then(|d| Local.from_local_datetime(&d).earliest()).map_or(now - Duration::days(1), |d| d.with_timezone(&Utc));
        let mut all: Vec<(String, Call)> = Vec::new();
        let mut prompts = Vec::new();
        let mut result = Snapshot::default();
        for &tool in enabled {
            if !self.stores.contains_key(&tool) {
                let Some(store) = tool.make_store() else { continue };
                self.stores.insert(tool, store);
            }
            let Some(store) = self.stores.get_mut(&tool) else { continue };
            let loaded = store.load(since);
            let mine = loaded.calls.iter().map(|c| &c.1).filter(|c| c.time >= midnight);
            result.today.insert(tool, mine.fold((0, 0), |sum, c| (sum.0 + c.tokens(), sum.1 + 1)));
            if let Some(chats) = store.chats() {
                result.chats.extend(chats.iter().map(|(k, v)| (k.clone(), v.clone())));
            }
            if tool == Tool::Codex {
                result.codex = store.codex_limits(now);
            }
            all.extend(loaded.calls);
            prompts.extend(loaded.prompts);
        }
        let today = requests(all.iter().filter(|c| c.1.time >= midnight), &prompts);
        result.total = today.iter().map(|r| r.weight).sum();
        result.pace = pace(all.iter().map(|c| &c.1), now);
        result.hours = hourly(all.iter().map(|c| &c.1), now, 24);
        result.tips = tips(&today, &result.chats);
        result.requests = today.into_iter().take(50).collect();
        result
    }
}

/// Cosa mostrare accanto all'icona e di che colore è la stella.
#[derive(Debug, PartialEq)]
pub struct Bar {
    pub text: Option<String>,
    pub level: Level,
}

#[derive(Debug, PartialEq, Clone, Copy)]
pub enum Level {
    Calm,
    Warning,
    Danger,
    Unknown,
}

fn level(percent: Option<i64>) -> Level {
    match percent {
        None => Level::Unknown,
        Some(p) if p >= 90 => Level::Danger,
        Some(p) if p >= 70 => Level::Warning,
        Some(_) => Level::Calm,
    }
}

/// Un'icona numerica di Windows: il numero, il colore, se è la settimana e il testo al passaggio del mouse.
#[derive(Debug, PartialEq, Clone)]
pub struct Badge {
    pub text: String,
    pub level: Level,
    pub week: bool,
    pub label: String,
}

#[derive(Default)]
pub struct Model {
    pub settings: Settings,
    pub data: Snapshot,
    pub limits: HashMap<Tool, Limits>,
    pub forecasts: HashMap<Tool, (Forecast, Forecast)>,
    pub updated: Option<DateTime<Utc>>,
    pub fetched: HashSet<Tool>,
    readings: HashMap<(Tool, bool), Vec<(DateTime<Utc>, i64)>>,
}

impl Model {
    pub fn new(settings: Settings) -> Model {
        Model { settings, ..Default::default() }
    }

    pub fn read_chats(&mut self, data: Snapshot, now: DateTime<Utc>) {
        self.data = data;
        if self.settings.tools.contains(&Tool::Codex) {
            self.update(Tool::Codex, self.data.codex.clone(), now);
        }
        self.updated = Some(now);
    }

    /// Limiti nuovi di uno strumento che si interroga con un comando (o di Codex).
    pub fn update(&mut self, tool: Tool, new: Option<Limits>, now: DateTime<Utc>) {
        let session = self.track(tool, false, new.as_ref().and_then(|l| l.session.as_ref()), now);
        let week = self.track(tool, true, new.as_ref().and_then(|l| l.week.as_ref()), now);
        self.forecasts.insert(tool, (session, week));
        match new {
            Some(l) => self.limits.insert(tool, l),
            None => self.limits.remove(&tool),
        };
        self.fetched.insert(tool);
    }

    /// Tiene l'ultima ora di letture e stima la fine.
    fn track(&mut self, tool: Tool, week: bool, limit: Option<&Limit>, now: DateTime<Utc>) -> Forecast {
        let Some(limit) = limit else { return Forecast::Measuring };
        let kept = self.readings.entry((tool, week)).or_default();
        kept.retain(|r| now - r.0 <= Duration::hours(1));
        kept.push((now, limit.percent));
        forecast(kept, limit.reset_date)
    }

    fn forecast_of(&self, tool: Tool) -> (Forecast, Forecast) {
        self.forecasts.get(&tool).copied().unwrap_or((Forecast::Measuring, Forecast::Measuring))
    }

    /// Lo strumento più vicino al suo limite, fra quelli scelti, con i limiti da mostrare (`true` = settimana).
    /// Con due percentuali conta la più alta; tra pari vince il primo scelto.
    fn leader(&self) -> Option<(Tool, Vec<(bool, i64)>)> {
        let shown = |tool: Tool| -> Vec<(bool, i64)> {
            let Some(l) = self.limits.get(&tool) else { return Vec::new() };
            let session = l.session.as_ref().map(|l| (false, l.percent));
            let week = l.week.as_ref().map(|l| (true, l.percent));
            let picked = match self.settings.bar.as_str() {
                "both" => vec![session, week],
                "week" => vec![week],
                _ => vec![session.or(week)],
            };
            picked.into_iter().flatten().collect()
        };
        let highest = |tool: &Tool| shown(*tool).iter().map(|p| p.1).max().unwrap_or(-1);
        let tool = *self.settings.tools.iter().rev().max_by_key(|t| highest(t))?;
        Some((tool, shown(tool)))
    }

    /// Le icone con i numeri (al massimo due: 5 ore e settimana). Vuoto = si mostra il logo.
    pub fn badges(&self, lang: &str) -> Vec<Badge> {
        let l = strings(lang);
        let name = |key: &str| l.get(key).cloned().unwrap_or_default();
        let Some((tool, shown)) = self.leader() else { return Vec::new() };
        match self.settings.bar.as_str() {
            "iconOnly" => Vec::new(),
            "pace" => {
                let Some(pace) = self.data.pace else { return Vec::new() };
                let text = if pace < 10.0 { format!("{pace:.1}") } else { format!("{:.0}", pace.min(999.0)) };
                let label = format!("VAIKIAN · {}: {}", name("stat.pace"), self.bar(lang).text.unwrap_or_default());
                vec![Badge { text, level: self.bar(lang).level, week: false, label }]
            }
            _ => {
                let (session, week) = self.forecast_of(tool);
                shown
                    .into_iter()
                    .map(|(is_week, percent)| {
                        let ends = matches!(if is_week { week } else { session }, Forecast::EndsAt(_));
                        let key = if is_week { "limit.week" } else { "limit.session" };
                        Badge {
                            text: percent.clamp(0, 999).to_string(),
                            level: if ends { Level::Danger } else { level(Some(percent)) },
                            week: is_week,
                            label: format!("VAIKIAN · {} · {}: {percent}%", tool.short(), name(key)),
                        }
                    })
                    .collect()
            }
        }
    }

    pub fn bar(&self, lang: &str) -> Bar {
        let kind = self.settings.bar.as_str();
        let (main, shown) = self.leader().map_or((None, Vec::new()), |(t, s)| (Some(t), s));
        let percents: Vec<i64> = shown.into_iter().map(|p| p.1).collect();
        let highest = percents.iter().copied().max();
        let pace = self.data.pace;
        let mut color = if kind == "pace" {
            match pace {
                None => Level::Unknown,
                Some(p) if p <= 1.0 => Level::Calm,
                Some(p) if p <= 2.0 => Level::Warning,
                Some(_) => Level::Danger,
            }
        } else {
            level(highest)
        };
        if let Some(tool) = main {
            let (session, week) = self.forecast_of(tool);
            if matches!(session, Forecast::EndsAt(_)) || (kind == "both" && matches!(week, Forecast::EndsAt(_))) {
                color = Level::Danger;
            }
        }
        let text = match kind {
            _ if self.settings.tools.is_empty() => None,
            "iconOnly" => None,
            "pace" => Some(pace.map_or("—".into(), |p| {
                let n = format!("{p:.1}");
                format!("{}×", if lang == "it" { n.replace('.', ",") } else { n })
            })),
            _ if percents.is_empty() => Some("—".into()),
            _ => Some(percents.iter().map(|p| format!("{p}%")).collect::<Vec<_>>().join(" · ")),
        };
        Bar { text, level: color }
    }

    /// Tutto quello che l'interfaccia disegna.
    pub fn state(&self) -> Value {
        let home = home_folder();
        let tools: Vec<Value> = Tool::ALL
            .iter()
            .map(|&t| {
                let place = match t {
                    Tool::Antigravity => Tool::antigravity_binary().unwrap_or_else(|| "agy".into()),
                    _ => t.folder(),
                };
                let (session, week) = self.forecast_of(t);
                let (tokens, calls) = self.data.today.get(&t).copied().unwrap_or_default();
                let asked = matches!(t, Tool::Claude | Tool::Antigravity);
                json!({
                    "id": t, "name": t.name(), "short": t.short(), "beta": t.is_beta(),
                    "publishesLimits": t.publishes_limits(), "installed": t.is_installed(),
                    "folder": place.to_string_lossy().replacen(&home, "~", 1),
                    "limits": self.limits.get(&t), "session": session, "week": week,
                    "ready": if asked { self.fetched.contains(&t) } else { self.updated.is_some() },
                    "tokens": tokens, "calls": calls,
                })
            })
            .collect();
        let requests: Vec<Value> = self
            .data
            .requests
            .iter()
            .map(|r| {
                json!({
                    "text": clean_prompt(&r.text, 90), "long": clean_prompt(&r.text, 400),
                    "time": r.time, "share": r.weight / self.data.total.max(1.0),
                    "tool": r.calls.first().map(|c| c.source), "chat": self.data.chats.get(&r.session),
                })
            })
            .collect();
        json!({
            "settings": self.settings, "tools": tools, "pace": self.data.pace, "hours": self.data.hours,
            "requests": requests, "tips": self.data.tips, "updated": self.updated,
        })
    }

    /// Dati finti per le immagini pubbliche: niente chat vere.
    pub fn demo(lang: &str, now: DateTime<Utc>) -> Model {
        let l = strings(lang);
        let text = |k: &str| l.get(k).cloned().unwrap_or_default();
        let call = Call { id: "demo".into(), time: now, model: String::new(), is_agent: false, input: 0, output: 0, cache_write: 0, cache_read: 0, source: "claude" };
        let top: Vec<Request> = [420_000.0, 250_000.0, 120_000.0, 90_000.0, 40_000.0]
            .iter()
            .enumerate()
            .map(|(i, &weight)| Request { text: text(&format!("demo.{}", i + 1)), time: now, weight, calls: vec![call.clone()], session: String::new() })
            .collect();
        let long = Tip { key: "tip.long", arg: Some(text("demo.title")), folder: Some(text("demo.folder.1")), last: Some(top[0].text.clone()), time: Some(now) };
        let hours = [1, 1, 0, 0, 0, 0, 1, 2, 3, 5, 8, 8, 6, 5, 7, 11, 16, 13, 9, 7, 4, 3, 2, 3].map(f64::from).to_vec();
        let limits = |session, week| Limits {
            session: Some(Limit { percent: session, reset: String::new(), reset_date: Some(now + Duration::hours(2)) }),
            week: Some(Limit { percent: week, reset: String::new(), reset_date: Some(now + Duration::days(3)) }),
        };
        Model {
            settings: Settings { tools: vec![Tool::Claude, Tool::Codex, Tool::Antigravity, Tool::Gemini], ..Default::default() },
            data: Snapshot { total: 920_000.0, pace: Some(1.34), hours, requests: top, tips: vec![long, Tip::new("tip.split")], today: Tool::ALL.iter().map(|&t| (t, (1_240_000, 38))).collect(), ..Default::default() },
            limits: HashMap::from([(Tool::Claude, limits(42, 18)), (Tool::Codex, limits(78, 61)), (Tool::Antigravity, limits(93, 40))]),
            forecasts: HashMap::from([
                (Tool::Claude, (Forecast::Safe, Forecast::Safe)),
                (Tool::Codex, (Forecast::Safe, Forecast::Safe)),
                (Tool::Antigravity, (Forecast::EndsAt(now + Duration::minutes(30)), Forecast::Safe)),
            ]),
            updated: Some(now),
            fetched: Tool::ALL.into_iter().collect(),
            readings: HashMap::new(),
        }
    }

    pub fn demo_impact(lang: &str) -> Vec<AgentLoad> {
        let l = strings(lang);
        let folder = |k: &str| l.get(k).cloned().unwrap_or_default();
        vec![
            AgentLoad { id: 1, tool: "claude", cpu: 18.0, memory: 1_100_000_000, processes: 6, folder: folder("demo.folder.1") },
            AgentLoad { id: 2, tool: "codex", cpu: 4.0, memory: 420_000_000, processes: 2, folder: folder("demo.folder.2") },
        ]
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn limits(session: i64, week: i64) -> Option<Limits> {
        let one = |percent| Some(Limit { percent, reset: "—".into(), reset_date: None });
        Some(Limits { session: one(session), week: one(week) })
    }

    #[test]
    fn bar_shows_both_percentages_of_the_closest_tool() {
        let now = Utc::now();
        let mut m = Model { settings: Settings { tools: vec![Tool::Claude, Tool::Codex], ..Default::default() }, ..Default::default() };
        assert_eq!(m.bar("it"), Bar { text: Some("—".into()), level: Level::Unknown });
        m.update(Tool::Claude, limits(42, 18), now);
        m.update(Tool::Codex, limits(10, 75), now);
        assert_eq!(m.bar("it"), Bar { text: Some("10% · 75%".into()), level: Level::Warning });
        m.settings.bar = "session".into();
        assert_eq!(m.bar("it").text.as_deref(), Some("42%"));
        m.settings.bar = "pace".into();
        m.data.pace = Some(1.34);
        assert_eq!(m.bar("it").text.as_deref(), Some("1,3×"));
        assert_eq!(m.bar("en").text.as_deref(), Some("1.3×"));
        m.settings.tools.clear();
        assert_eq!(m.bar("it").text, None);
    }

    #[test]
    fn windows_gets_one_numbered_icon_per_limit() {
        let mut m = Model::new(Settings { tools: vec![Tool::Claude], ..Default::default() });
        assert!(m.badges("it").is_empty());
        m.update(Tool::Claude, limits(42, 93), Utc::now());
        let b = m.badges("it");
        assert_eq!(b.iter().map(|b| (b.text.as_str(), b.week, b.level)).collect::<Vec<_>>(), [("42", false, Level::Calm), ("93", true, Level::Danger)]);
        assert_eq!(b[1].label, "VAIKIAN · Claude · Limite settimanale: 93%");
        m.settings.bar = "week".into();
        assert_eq!(m.badges("it").len(), 1);
        m.settings.bar = "iconOnly".into();
        assert!(m.badges("it").is_empty());
    }

    #[test]
    fn forecast_turns_the_bar_red() {
        let now = Utc::now();
        let mut m = Model { settings: Settings { tools: vec![Tool::Claude], ..Default::default() }, ..Default::default() };
        m.update(Tool::Claude, limits(20, 5), now - Duration::minutes(10));
        m.update(Tool::Claude, limits(30, 5), now);
        assert_eq!(m.bar("en").level, Level::Danger);
    }

    #[test]
    fn desktop_phrases_replace_mac_ones() {
        for lang in ["it", "en"] {
            let l = strings(lang);
            for key in ["welcome.text", "set.login.text", "page.impact.text", "impact.heavy", "impact.cpu.text", "set.bar", "menu.bar"] {
                assert!(!l[key].contains("Mac") && !l[key].contains("menu bar") && !l[key].contains("barra dei menu"), "{lang} {key}: {}", l[key]);
            }
        }
    }

    #[test]
    fn settings_survive_missing_and_double_entries() {
        let s: Settings = serde_json::from_str(r#"{"tools":["codex","claude","codex"]}"#).unwrap();
        let s = s.tidy();
        assert_eq!((s.tools, s.bar.as_str()), (vec![Tool::Claude, Tool::Codex], "both"));
    }
}
