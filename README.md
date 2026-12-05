<p align="center"><img src="assets/logo.svg" width="128" alt="VAIKIAN"></p>

<h1 align="center">VAIKIAN</h1>

<p align="center"><b>How much AI have you got left?</b> · <i>Quanta AI ti resta?</i></p>

<p align="center">
  <a href="https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Windows-setup.exe"><img alt="Download for Windows" src="https://img.shields.io/badge/Download-Windows-9468f5?style=for-the-badge"></a>
  <a href="https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Linux.AppImage"><img alt="Download for Linux" src="https://img.shields.io/badge/Download-Linux-9468f5?style=for-the-badge"></a>
  <a href="https://github.com/julesna888/vaikian/releases/latest"><img alt="Download for macOS" src="https://img.shields.io/github/v/release/julesna888/vaikian?label=download%20macOS&style=for-the-badge&color=9468f5"></a>
</p>

<p align="center"><b>Nothing to compile: click and run.</b> · <i>Non serve compilare: clicca e avvia.</i></p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-15112a?style=for-the-badge">
  <img alt="100% local" src="https://img.shields.io/badge/100%25-local-9468f5?style=for-the-badge">
  <img alt="MIT" src="https://img.shields.io/badge/license-MIT-15112a?style=for-the-badge">
</p>

<p align="center">🔒 <b>Everything stays on your computer. No data collected, no data shared.</b><br><i>Tutto resta sul tuo computer. Nessun dato raccolto, nessun dato condiviso.</i></p>

<p align="center"><b><a href="#english">English</a> · <a href="#italiano">Italiano</a></b></p>

---

<a id="english"></a>
## English

> Your AI coding limits, pace and costliest requests, right in your menu bar or system tray. Eight tools. Free, open source, nothing leaves your computer.

<p align="center"><img src="docs/img/finestra-en.png" width="820" alt="Overview window"></p>

### Download

#### macOS

1. Get **`Vaikian-macOS.zip`** from the [latest release](https://github.com/julesna888/vaikian/releases/latest) and unzip it.
2. Move **VAIKIAN.app** to Applications, right-click it, then **Open** (not notarized yet: macOS asks once).
3. Pick your tools. Done. Apple Silicon and Intel. Since 1.3.0 Mac, Windows and Linux run the same app: **Settings → Check for updates** contacts GitHub only when you click it.

#### Windows and Linux

> Built and tested automatically on GitHub, **tried on a real Windows computer with Claude Code and Qwen Code: everything works**. Other tools on Windows, and Linux, are not yet tried on a real computer. **You don’t need to clone or compile anything.**

1. Windows: download [**the installer**](https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Windows-setup.exe), or the [**portable `.exe`**](https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Windows-portable.exe) that runs without installing. No GitHub account needed.
2. Not signed, so SmartScreen may warn you: **More info → Run anyway**. Linux: [`.deb`](https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Linux.deb), or make the [`.AppImage`](https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Linux.AppImage) executable and run it. All files: [latest release](https://github.com/julesna888/vaikian/releases/latest).
3. Windows draws the numbers into two tray icons (bar at the bottom: 5 hours, at the top: week); drag them out of the hidden icons. On Linux open the panel from the icon’s menu; GNOME needs the AppIndicator extension.

Data folders and what is still unverified: [desktop notes](desktop/README.md) (Italian). On Windows the Antigravity quota is not requested. The “tested” marks below come from the earlier native Mac app; on Windows, Claude Code and Qwen Code have been tried. Linux has not been tried on a real computer yet.

### Supported tools

| Tool | What you see | Status |
|---|---|---|
| Claude Code | 5-hour and weekly limits, requests | ✅ tested |
| OpenAI Codex | 5-hour and weekly limits, requests | ✅ tested |
| Google Antigravity | quota (needs the `agy` CLI) | 🧪 beta |
| Gemini CLI | tokens and requests | ✅ tested |
| Qwen Code | tokens and requests | ✅ tested |
| OpenCode | tokens and requests | ✅ tested |
| GitHub Copilot CLI | tokens and requests | ✅ tested |
| Amp | tokens and requests | 🧪 beta |

**Tested** means checked against the files written by the real program (Gemini CLI, Qwen Code and OpenCode were run against a local mock model with known token counts). **Beta** means built from the publicly known formats and covered by tests, but not yet tried with the real program. [Open an issue](https://github.com/julesna888/vaikian/issues) if a number looks wrong. File formats were studied from the MIT-licensed [ccusage](https://github.com/ryoppippi/ccusage) and from [CodexBar](https://github.com/steipete/CodexBar).

### What it does

- **Menu bar:** the limit you are closest to; the star turns amber, then red.
- **Quick panel:** one card per tool, with when it runs out at your current pace.
- **Window:** overview, today’s costliest requests, tips, hourly chart, settings.
- **Tips:** concrete ones, naming the long chat to close.
- **Performance:** how much processor and memory each open session takes, including what it started.
- **Yours:** light, dark or system theme; launch at login; language follows your Mac (English or Italian).

<p align="center">
  <img src="docs/img/pannello-scuro-en.png" width="300" alt="Dark panel">
  <img src="docs/img/pannello-chiaro-en.png" width="300" alt="Light panel">
</p>

### Requirements

Only the tools you want to watch. For Claude limits, `claude` must be installed and signed in. Codex limits come from its local logs, so they refresh when you use Codex.

### Two Claude accounts (optional)

To show the limits of an account different from your terminal’s:

    CLAUDE_CONFIG_DIR="$HOME/.claude-widget" claude auth login --claudeai

### Privacy: everything stays local

**VAIKIAN does not collect, send or share your data. In any way.**

- **No server, no account, no telemetry, no analytics, no ads.** The app contains no code that connects to the internet.
- **Your chats never leave your computer.** Their files are only read, never changed, and the numbers are computed on your machine.
- **Only your preferences are saved**, on your computer: chosen tools, theme, what to show.
- **Limits** are asked through each tool’s own program (`claude`, `agy`), already installed and signed in by you. That program talks to its provider (Anthropic, Google) as it does when you use it. VAIKIAN sends them nothing from your chats and never reads your password or token.
- **The only link out** is the GitHub page, opened in your browser if you click it.

It is open source: you can check every line. Token weight is an estimate (input 1, output 5, cache write 1.25, cache read 0.1).

### Troubleshooting

- **No limit shown:** sign in to the tool and use it once. For Claude try `claude -p "/usage"`.
- **First read is slow:** with gigabytes of chats it takes a couple of minutes, then only new lines are read.

### Build it yourself

The released app for all three systems is in `desktop/` ([notes](desktop/README.md)). The older native Mac app:

    git clone https://github.com/julesna888/vaikian && cd vaikian && ./build.sh
    swift test

Swift 5.9+. `TokenCore` is the logic (tested), `TokenWidget` the interface. Strings live in `lang/*.json`. `assets/icon.sh` rebuilds the icon from `logo.svg`. Screenshots:

    Vaikian.app/Contents/MacOS/Vaikian --snapshot FOLDER --demo -AppleLanguages "(en)" -tools claude,codex

### License

MIT

---

<a id="italiano"></a>
## Italiano

> Limiti, ritmo e richieste più costose dei tuoi assistenti AI, nella barra del Mac o di sistema. Otto strumenti. Gratis, open source, niente esce dal tuo computer.

<p align="center"><img src="docs/img/finestra-it.png" width="820" alt="Finestra Panoramica"></p>

### Scarica

#### macOS

1. Prendi **`Vaikian-macOS.zip`** dall’[ultima release](https://github.com/julesna888/vaikian/releases/latest) e decomprimilo.
2. Sposta **VAIKIAN.app** in Applicazioni, tasto destro, poi **Apri** (non è ancora notarizzata: macOS lo chiede una volta).
3. Scegli i tuoi strumenti. Fatto. Apple Silicon e Intel. Dalla 1.3.0 Mac, Windows e Linux usano la stessa app: **Impostazioni → Controlla aggiornamenti** contatta GitHub solo quando premi.

#### Windows e Linux

> Costruita e provata in automatico su GitHub, **provata su un computer Windows vero con Claude Code e Qwen Code: funziona tutto**. Gli altri strumenti su Windows, e Linux, non sono ancora provati su un computer vero. **Non serve clonare né compilare niente.**

1. Windows: scarica [**l’installer**](https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Windows-setup.exe), oppure l’[**`.exe` portatile**](https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Windows-portable.exe) che si avvia senza installare. Non serve un account GitHub.
2. Non è firmato, quindi SmartScreen può avvisare: **Ulteriori informazioni → Esegui comunque**. Linux: [`.deb`](https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Linux.deb), oppure rendi eseguibile l’[`.AppImage`](https://github.com/julesna888/vaikian/releases/latest/download/VAIKIAN-Linux.AppImage) e avvialo. Tutti i file: [ultima release](https://github.com/julesna888/vaikian/releases/latest).
3. Windows disegna i numeri in due icone nella barra (filo in basso: 5 ore, in alto: settimana); trascinale fuori dalle icone nascoste. Su Linux il pannello si apre dal menu dell’icona; GNOME richiede l’estensione AppIndicator.

Cartelle dei dati e cosa non è verificato: [note desktop](desktop/README.md). Su Windows la quota di Antigravity non viene chiesta. I segni “provato” qui sotto vengono dalla vecchia app Mac nativa; su Windows sono stati provati Claude Code e Qwen Code. Linux non è ancora provato su un computer vero.

### Strumenti supportati

| Strumento | Cosa vedi | Stato |
|---|---|---|
| Claude Code | limiti 5 ore e settimana, richieste | ✅ provato |
| OpenAI Codex | limiti 5 ore e settimana, richieste | ✅ provato |
| Google Antigravity | quota (serve il comando `agy`) | 🧪 beta |
| Gemini CLI | token e richieste | ✅ provato |
| Qwen Code | token e richieste | ✅ provato |
| OpenCode | token e richieste | ✅ provato |
| GitHub Copilot CLI | token e richieste | ✅ provato |
| Amp | token e richieste | 🧪 beta |

**Provato** vuol dire: verificato sui file scritti dal programma vero (Gemini CLI, Qwen Code e OpenCode sono stati fatti girare con un finto modello locale dai consumi noti). **Beta** vuol dire: costruito sui formati pubblici e coperto da test, ma non ancora provato col programma vero. Se un numero non torna, [apri una segnalazione](https://github.com/julesna888/vaikian/issues). I formati sono stati studiati da [ccusage](https://github.com/ryoppippi/ccusage) (MIT) e da [CodexBar](https://github.com/steipete/CodexBar).

### Cosa fa

- **Barra del Mac:** il limite a cui sei più vicino; la stella diventa ambra, poi rossa.
- **Pannello rapido:** una card per strumento, con quando finisce al ritmo attuale.
- **Finestra:** panoramica, richieste più costose di oggi, consigli, grafico per ora, impostazioni.
- **Consigli:** concreti, con il nome della chat lunga da chiudere.
- **Prestazioni:** quanto processore e memoria prende ogni sessione aperta, compreso ciò che ha avviato.
- **Su misura:** tema chiaro, scuro o di sistema; avvio all’accesso; la lingua segue il Mac (italiano o inglese).

<p align="center">
  <img src="docs/img/pannello-scuro.png" width="300" alt="Pannello scuro">
  <img src="docs/img/pannello-chiaro.png" width="300" alt="Pannello chiaro">
</p>

### Requisiti

Solo gli strumenti che vuoi controllare. Per i limiti di Claude, `claude` deve essere installato con l’accesso fatto. I limiti di Codex vengono dai suoi file locali: si aggiornano quando lo usi.

### Due account Claude (opzionale)

Per mostrare i limiti di un account diverso da quello del terminale:

    CLAUDE_CONFIG_DIR="$HOME/.claude-widget" claude auth login --claudeai

### Privacy: tutto in locale

**VAIKIAN non raccoglie, non invia e non condivide i tuoi dati. In nessun modo.**

- **Nessun server, nessun account, nessuna telemetria, nessuna statistica, nessuna pubblicità.** L’app non contiene codice che si collega a internet.
- **Le tue chat non escono dal computer.** I file vengono solo letti, mai modificati, e i conti si fanno sulla tua macchina.
- **Si salvano solo le tue preferenze**, sul tuo computer: strumenti scelti, tema, cosa mostrare.
- **I limiti** si chiedono col programma di ogni strumento (`claude`, `agy`), già installato e con l’accesso fatto da te. Quel programma parla col suo fornitore (Anthropic, Google) come quando lo usi tu. VAIKIAN non gli manda nulla delle tue chat e non legge mai password o token.
- **L’unico collegamento verso fuori** è la pagina GitHub, aperta nel browser se ci clicchi.

È open source: puoi controllare ogni riga. Il peso dei token è una stima (input 1, output 5, scrittura cache 1,25, lettura cache 0,1).

### Problemi comuni

- **Nessun limite:** accedi allo strumento e usalo una volta. Per Claude prova `claude -p "/usage"`.
- **Prima lettura lenta:** con gigabyte di chat servono un paio di minuti, poi legge solo le righe nuove.

### Compila da solo

L’app pubblicata per i tre sistemi è in `desktop/` ([note](desktop/README.md)). La vecchia app Mac nativa:

    git clone https://github.com/julesna888/vaikian && cd vaikian && ./build.sh
    swift test

Swift 5.9+. `TokenCore` è la logica (con test), `TokenWidget` l’interfaccia. Le frasi stanno in `lang/*.json`. `assets/icon.sh` rigenera l’icona da `logo.svg`. Immagini:

    Vaikian.app/Contents/MacOS/Vaikian --snapshot FOLDER --demo -AppleLanguages "(en)" -tools claude,codex

### Licenza

MIT
