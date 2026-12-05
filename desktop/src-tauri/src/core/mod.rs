//! Porting di `Sources/TokenCore/`: stessa logica, stessi test.
mod chats;
mod codex;
mod impact;
mod limits;
mod logs;
mod others;
mod stats;
mod update;
mod tools;

pub use chats::*;
pub use codex::*;
pub use impact::*;
pub use limits::*;
pub use logs::*;
pub use others::*;
pub use stats::*;
pub use update::check_update;
pub use tools::*;

/// La cartella utente, per accorciare i percorsi con `~`.
pub fn home_folder() -> String {
    limits::home().to_string_lossy().into_owned()
}

#[cfg(test)]
pub(crate) fn test_dir(name: &str) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!("vaikian-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}
