//! Misura lettura e memoria sulle chat di questo computer. Stampa solo numeri.
//! `/usr/bin/time -l cargo run --release --example misura`
use vaikian_lib::core::*;

fn main() {
    let now = chrono::Utc::now();
    for tool in [Tool::Claude, Tool::Codex] {
        let Some(mut store) = tool.make_store() else { continue };
        for round in ["prima lettura", "seconda"] {
            let start = std::time::Instant::now();
            let loaded = store.load(now - chrono::Duration::days(15));
            println!("{} {round}: {} chiamate, {} richieste, {:?}", tool.short(), loaded.calls.len(), loaded.prompts.len(), start.elapsed());
        }
    }
    println!("assistenti in esecuzione: {}", read_impact().len());
}
