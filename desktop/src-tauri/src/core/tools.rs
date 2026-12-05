//! Gli strumenti che VAIKIAN sa leggere (porting di `Tools.swift`).
use super::{find_program, home, parse_amp, parse_copilot, parse_gemini, parse_open_code_message, parse_qwen, read_open_code_database, FileStore, LogStore, Parsed, Store};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, PartialOrd, Ord)]
#[serde(rename_all = "lowercase")]
pub enum Tool {
    Claude,
    Codex,
    Antigravity,
    Gemini,
    Qwen,
    Opencode,
    Copilot,
    Amp,
}

fn extension(path: &Path) -> &str {
    path.extension().and_then(|e| e.to_str()).unwrap_or("")
}

/// Il percorso passa per queste cartelle consecutive (vale anche con le barre di Windows).
fn inside(path: &Path, folders: &[&str]) -> bool {
    let parts: Vec<_> = path.parent().into_iter().flat_map(Path::iter).collect();
    parts.windows(folders.len()).any(|w| w.iter().zip(folders).all(|(a, b)| *a == *b))
}

fn file_name(path: &Path) -> String {
    // Copilot chiama tutti i file "events.jsonl": li distingue la cartella
    let named = if path.file_name().is_some_and(|n| n == "events.jsonl") { path.parent().unwrap_or(path) } else { path };
    named.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default()
}

fn read(path: &Path, parse: fn(&[u8], &str) -> Parsed) -> Parsed {
    std::fs::read(path).map(|d| parse(&d, &file_name(path))).unwrap_or_default()
}

impl Tool {
    pub const ALL: [Tool; 8] = [Tool::Claude, Tool::Codex, Tool::Antigravity, Tool::Gemini, Tool::Qwen, Tool::Opencode, Tool::Copilot, Tool::Amp];

    pub fn name(self) -> &'static str {
        match self {
            Tool::Claude => "Claude Code",
            Tool::Codex => "OpenAI Codex",
            Tool::Antigravity => "Google Antigravity",
            Tool::Gemini => "Gemini CLI",
            Tool::Qwen => "Qwen Code",
            Tool::Opencode => "OpenCode",
            Tool::Copilot => "GitHub Copilot CLI",
            Tool::Amp => "Amp",
        }
    }

    pub fn short(self) -> &'static str {
        match self {
            Tool::Claude => "Claude",
            Tool::Codex => "Codex",
            Tool::Antigravity => "Antigravity",
            Tool::Gemini => "Gemini",
            Tool::Copilot => "Copilot",
            _ => self.name(),
        }
    }

    /// Antigravity e Amp seguono i formati pubblici ma non sono ancora stati provati col programma vero.
    pub fn is_beta(self) -> bool {
        matches!(self, Tool::Antigravity | Tool::Amp)
    }

    pub fn publishes_limits(self) -> bool {
        matches!(self, Tool::Claude | Tool::Codex | Tool::Antigravity)
    }

    /// Cartella delle chat: la variabile d'ambiente dello strumento, altrimenti sotto la cartella utente.
    pub fn folder(self) -> PathBuf {
        let at = |variable: &str, fallback: &[&str], sub: &str| {
            let base = std::env::var_os(variable).filter(|_| !variable.is_empty()).map(PathBuf::from).unwrap_or_else(|| fallback.iter().fold(home(), |p, f| p.join(f)));
            if sub.is_empty() { base } else { base.join(sub) }
        };
        match self {
            Tool::Claude => at("", &[".claude"], "projects"),
            Tool::Codex => at("CODEX_HOME", &[".codex"], "sessions"),
            Tool::Antigravity => at("", &[".gemini"], "antigravity"),
            Tool::Gemini => at("GEMINI_DATA_DIR", &[".gemini", "tmp"], ""),
            Tool::Qwen => at("QWEN_DATA_DIR", &[".qwen"], "projects"),
            Tool::Opencode => at("OPENCODE_DATA_DIR", &[".local", "share", "opencode"], ""),
            Tool::Copilot => at("COPILOT_HOME", &[".copilot"], "session-state"),
            Tool::Amp => at("AMP_DATA_DIR", &[".local", "share", "amp"], "threads"),
        }
    }

    pub fn antigravity_binary() -> Option<PathBuf> {
        find_program("agy")
    }

    pub fn is_installed(self) -> bool {
        match self {
            Tool::Antigravity => Tool::antigravity_binary().is_some(),
            _ => self.folder().exists(),
        }
    }

    /// Come si leggono le chat. Antigravity non ne ha di leggibili: solo la quota.
    pub fn make_store(self) -> Option<Box<dyn Store>> {
        let root = self.folder();
        let files = |accept: fn(&Path) -> bool, parse: fn(&Path, chrono::DateTime<chrono::Utc>) -> Parsed| -> Option<Box<dyn Store>> {
            Some(Box::new(FileStore::new(self.folder(), accept, parse)))
        };
        match self {
            Tool::Claude => Some(Box::new(LogStore::new(root, false))),
            Tool::Codex => Some(Box::new(LogStore::new(root, true))),
            Tool::Antigravity => None,
            Tool::Gemini => files(|p| inside(p, &["chats"]) && extension(p).starts_with("json"), |p, _| read(p, parse_gemini)),
            Tool::Qwen => files(|p| inside(p, &["chats"]) && extension(p) == "jsonl", |p, _| read(p, parse_qwen)),
            Tool::Copilot => files(|p| p.file_name().is_some_and(|n| n == "events.jsonl"), |p, _| read(p, parse_copilot)),
            Tool::Amp => files(|p| extension(p) == "json", |p, _| read(p, parse_amp)),
            Tool::Opencode => files(
                |p| extension(p) == "db" || (extension(p) == "json" && inside(p, &["storage", "message"])),
                |p, since| if extension(p) == "db" { read_open_code_database(p, since) } else { read(p, parse_open_code_message) },
            ),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recognises_folders_and_file_names() {
        assert!(inside(Path::new("/a/storage/message/s/m.json"), &["storage", "message"]));
        assert!(!inside(Path::new("/a/storage/part/chats"), &["chats"]));
        assert_eq!(file_name(Path::new("/x/abc/events.jsonl")), "abc");
    }
}
