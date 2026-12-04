<p align="center"><img src="assets/logo.png" width="120" alt="VAIKIAN"></p>

<h1 align="center">VAIKIAN</h1>

<p align="center">
  <a href="https://github.com/julesna888/vaikian/releases/latest"><img alt="Download" src="https://img.shields.io/github/v/release/julesna888/vaikian?label=download&style=for-the-badge&color=ff6a00"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-lightgrey?style=for-the-badge">
  <img alt="MIT" src="https://img.shields.io/badge/license-MIT-blue?style=for-the-badge">
</p>

<p align="center"><b><a href="#english">English</a> · <a href="#italiano">Italiano</a></b></p>

---

<a id="english"></a>
## English

> Claude Code and OpenAI Codex usage monitor for the Mac menu bar: your pace, your limits, your costliest requests. Free and open source.

### Download

1. Get **`Vaikian-macOS.zip`** from the [latest release](https://github.com/julesna888/vaikian/releases/latest) and unzip it.
2. Right-click **Vaikian.app, then Open** (the app is not notarized yet, so macOS asks once).
3. Pick your language. Done. Works on Apple Silicon and Intel.

Or build it yourself: `git clone https://github.com/julesna888/vaikian && cd vaikian && ./build.sh`.

<p align="center">
  <img src="docs/img/pannello-chiaro-en.png" width="300" alt="Light panel">
  <img src="docs/img/pannello-scuro-en.png" width="300" alt="Dark panel">
</p>

### What it does

- **Pace:** compares the last 30 minutes with your own average over the previous 14 days.
- **Limits:** reads your 5-hour and weekly limits by itself and estimates when they run out.
- **Today's requests:** the most expensive ones, as a percentage of the total.
- **Do this now:** concrete tips, naming the long chat to close.
- **Language:** pick Italian or English on first launch (change it later in Settings). Strings live in `lang/*.json`.
- **You choose:** on first launch pick the tools you use; disabled ones are not read. One card per tool, click it for details.
- **Claude + Codex together:** if you use both, you see both limits and one merged list of requests. Codex limits come from its local logs, so they refresh when you use Codex. Antigravity is not supported yet: it has no documented local usage data.
- **Launch at login:** turn it on from the gear menu (move the app to Applications first).
- **Menu bar:** choose what to show (5-hour limit, weekly limit, pace, or icon only) from "Settings" in the panel.

### Requirements

macOS 14 or newer, Swift 5.9+ (Xcode or Command Line Tools) and Claude Code (`claude`) installed.

### Install (3 steps)

1. Install [Claude Code](https://claude.com/claude-code) and sign in: run `claude` in Terminal and follow the prompts.
2. Clone and build:

       git clone https://github.com/julesna888/vaikian && cd vaikian && ./build.sh

3. Open the app: `open Vaikian.app`. It appears in the menu bar.

It reads **your** chats in `~/.claude/projects` and **your** limits, so it works with your own account (Pro, Max, Team).

### Two accounts (optional)

To show limits for an account different from your terminal's, sign in separately for the widget:

    CLAUDE_CONFIG_DIR="$HOME/.claude-widget" claude auth login --claudeai

If `~/.claude-widget` exists the widget uses it; otherwise it uses your normal account.

### Troubleshooting

- **"Limit unavailable":** `claude` isn't installed or you aren't signed in. Try `claude -p "/usage"` in Terminal.
- **macOS blocks the app:** right-click `Vaikian.app`, then Open.

### Privacy

Read-only access to `~/.claude/projects`. Nothing is sent anywhere: it all runs on your Mac. Token weight is an estimate (input 1, output 5, cache write 1.25, cache read 0.1).

### Development

    swift test
    Vaikian.app/Contents/MacOS/Vaikian --snapshot FOLDER [--demo] [--settings] [-language it|en] [-tools claude,codex]

### License

MIT


---

<a id="italiano"></a>
## Italiano

> Monitor dei consumi di Claude Code e OpenAI Codex nella barra del Mac: il tuo ritmo, i tuoi limiti, le richieste più costose. Gratis e open source.

### Scarica

1. Prendi **`Vaikian-macOS.zip`** dall'[ultima release](https://github.com/julesna888/vaikian/releases/latest) e decomprimilo.
2. Tasto destro su **Vaikian.app, poi Apri** (l'app non è ancora notarizzata: macOS lo chiede una volta).
3. Scegli la lingua. Fatto. Funziona su Apple Silicon e Intel.

Oppure compila da solo: `git clone https://github.com/julesna888/vaikian && cd vaikian && ./build.sh`.

<p align="center">
  <img src="docs/img/pannello-chiaro.png" width="300" alt="Pannello chiaro">
  <img src="docs/img/pannello-scuro.png" width="300" alt="Pannello scuro">
</p>

### Cosa fa

- **Ritmo:** confronta gli ultimi 30 minuti con la tua media dei 14 giorni precedenti (verde, arancione, rosso).
- **Limiti:** legge da solo il limite delle 5 ore e della settimana e stima quando finiscono.
- **Richieste di oggi:** le più costose, in percentuale sul totale.
- **Lingua:** al primo avvio scegli italiano o inglese (si cambia da Impostazioni). Le frasi stanno in `lang/*.json`: per aggiungere una lingua copia `lang/en.json`, traducilo e aggiungi la lingua in `Sources/TokenWidget/Lang.swift`.
- **Scegli tu:** al primo avvio indichi gli strumenti che usi; quelli spenti non vengono letti. Una card per strumento, un clic per i dettagli.
- **Claude + Codex insieme:** se li usi entrambi vedi i due limiti e un'unica lista di richieste. I limiti di Codex vengono dai suoi file locali: si aggiornano quando usi Codex. Antigravity non è ancora supportato: non ha dati locali documentati.
- **Avvio all'accesso:** si attiva dall'ingranaggio (prima sposta l'app in Applicazioni).
- **Barra del Mac:** scegli tu cosa mostrare (limite 5 ore, limite settimana, ritmo o solo icona) da "Impostazioni" nel pannello.
- **Fai subito:** consigli concreti, con il nome della chat lunga da chiudere.

### Requisiti

macOS 14 o più recente, Swift 5.9+ (Xcode o Command Line Tools) e Claude Code (`claude`) installato.

### Installazione (3 passi)

1. Installa [Claude Code](https://claude.com/claude-code) e fai l'accesso: scrivi `claude` nel Terminale e segui le istruzioni.
2. Scarica questo repo e compila:

       git clone https://github.com/julesna888/vaikian && cd vaikian && ./build.sh

3. Apri l'app: `open Vaikian.app`. Appare nella barra del Mac.

Il widget legge **le tue** chat in `~/.claude/projects` e **il tuo** limite, quindi funziona con il tuo account (Pro, Max, Team).

### Se hai due account (opzionale)

Per mostrare i limiti di un account diverso da quello del terminale, fai un accesso separato per il widget:

    CLAUDE_CONFIG_DIR="$HOME/.claude-widget" claude auth login --claudeai

Se la cartella `~/.claude-widget` esiste, il widget usa quella; altrimenti usa l'account normale.

### Problemi comuni

- **"Limite non disponibile":** `claude` non è installato o non hai fatto l'accesso. Prova `claude -p "/usage"` nel Terminale.
- **macOS blocca l'app:** tasto destro su `Vaikian.app`, poi Apri.
- **Chat in un'altra cartella:** il widget legge solo `~/.claude/projects`.

### Privacy

- Legge in **sola lettura** le chat in `~/.claude/projects`.
- **Non invia nulla** a nessun server: gira tutto sul tuo Mac.
- Il peso dei token è una **stima** (input 1, output 5, scrittura cache 1,25, lettura cache 0,1).

### Sviluppo

    swift test
    Vaikian.app/Contents/MacOS/Vaikian --snapshot CARTELLA   # salva le immagini del pannello

Il codice è diviso in `TokenCore` (logica e test) e `TokenWidget` (interfaccia).

### Licenza

MIT
