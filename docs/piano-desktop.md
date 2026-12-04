# VAIKIAN per Windows e Linux: piano breve

Stato: **da approvare**.

## Scopo
Le stesse informazioni dell'app Mac (limiti, token, ritmo, consigli) su Windows e Linux.
L'app Swift non cambia.

## Strade considerate
Tauri è già scelto. Restava come costruirci dentro:

| Strada | Pro | Contro |
|---|---|---|
| **Logica in Rust, interfaccia HTML/CSS/JS semplice** (scelta proposta) | leggera, veloce, quasi nessuna libreria web | un po' di codice UI scritto a mano |
| Logica in Rust, interfaccia con React o Svelte | UI più comoda da far crescere | più dipendenze e passaggi di build |
| Logica in TypeScript nella finestra | un solo linguaggio | lettura di gigabyte di log lenta e pesante |

## Struttura
- `desktop/src-tauri/`: Rust. `core/` è il porting di `Sources/TokenCore/`.
- `desktop/ui/`: HTML, CSS, JS. Nessun framework, nessun bundler.
- `lang/*.json` e `assets/logo.svg`: riusati, non copiati a mano.

## Ordine di lavoro
1. Logica in Rust, con i test XCTest portati. Log grandi letti a blocchi di byte, solo la parte nuova.
2. Icona nella barra e pannello rapido.
3. Finestra: Panoramica, Attività, Prestazioni, Consigli, Impostazioni. Poi benvenuto.
4. GitHub Actions: test e installer Windows e Linux.
5. Sezione README in italiano e inglese.

## Differenze fra i sistemi
- Windows: l'icona nella barra non mostra testo. La percentuale va disegnata nell'icona.
- Linux: il clic sull'icona non arriva all'app. Il pannello si apre da una voce di menu.
  Su GNOME serve l'estensione AppIndicator per vedere l'icona.
- Prestazioni: `ps` e `lsof` non esistono su Windows. Si usa la libreria `sysinfo`.

## Cartelle dei dati
Si parte dalle stesse cartelle sotto la cartella utente, con le stesse variabili d'ambiente.
Nessuna è provata su Windows o Linux. Per OpenCode la documentazione ufficiale indica
`%USERPROFILE%\.local\share\opencode` anche su Windows.
Le altre si controllano sulle fonti ufficiali durante il passo 1.
Ogni strumento non trovato resta spento, e nelle impostazioni si vede la cartella cercata.

## Prove
- Su questo Mac Intel: `cargo test` e l'app Tauri avviata in locale per vedere l'interfaccia.
- Windows e Linux: solo build e test in GitHub Actions. Nessuna prova su computer veri.

## Da scaricare
Rust 1.100 e Node 24 sono già installati. Servono solo librerie:
Tauri e plugin ufficiali, `serde_json`, `rusqlite`, `chrono`, `chrono-tz`, `sysinfo`
e il comando `tauri-cli`, tutti da crates.io.
Stima: qualche centinaio di MB scaricati, 3-5 GB di file di build. Liberi oggi: 19 GB.

## Fatto quando
Test verdi, installer Windows (`.exe`) e Linux (`.AppImage`, `.deb`) creati in CI, README aggiornato.
Push e release solo dopo il tuo sì.
