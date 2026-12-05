use memchr::memmem;
use serde::Serialize;

/// Come riconoscere una chat: il titolo che vedi nell'app e la cartella del progetto.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct Chat {
    pub title: Option<String>,
    pub folder: Option<String>,
}

/// Ultimo pezzo di un percorso, con barre di Unix o di Windows.
pub(crate) fn last_component(path: &str) -> &str {
    path.trim_end_matches(['/', '\\']).rsplit(['/', '\\']).next().unwrap_or(path)
}

/// Cerca titolo e cartella direttamente nei byte: leggere ogni riga come JSON costerebbe troppo.
/// Nei testi delle chat le virgolette sono precedute da "\", quindi si trovano solo le voci vere.
pub(crate) fn update_chat(chat: &mut Chat, data: &[u8]) {
    let value = |key: &str| -> Option<String> {
        let marker = format!("\"{key}\":\"");
        let start = memmem::rfind(data, marker.as_bytes())? + marker.len();
        let mut end = start;
        while end < data.len() && data[end] != b'"' {
            end += if data[end] == b'\\' { 2 } else { 1 };
        }
        // virgolette comprese: è una stringa JSON, la decodifica serde
        serde_json::from_slice(data.get(start - 1..=end)?).ok()
    };
    // vale la cartella più recente: una chat si può spostare
    if let Some(path) = value("cwd") {
        chat.folder = Some(last_component(&path).into());
    }
    // il titolo scelto (custom) vale più di quello automatico; se cambia, vale l'ultimo
    if let Some(title) = value("customTitle").or_else(|| if chat.title.is_none() { value("aiTitle") } else { None }) {
        chat.title = Some(title);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_title_and_folder_not_quoted_text() {
        let mut chat = Chat::default();
        update_chat(&mut chat, br#"{"type":"user","cwd":"/Users/x/progetti/negozio","message":{"content":"scrivi \"customTitle\":\"falso\""}}
{"type":"custom-title","customTitle":"Vecchio"}
{"type":"custom-title","customTitle":"Sito del \"negozio\""}"#);
        assert_eq!(chat, Chat { title: Some("Sito del \"negozio\"".into()), folder: Some("negozio".into()) });
        update_chat(&mut chat, br#"{"cwd":"C:\\Users\\x\\bottega"}"#);
        assert_eq!(chat.folder.as_deref(), Some("bottega"));
    }
}
