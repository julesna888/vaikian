<p align="center"><img src="assets/logo.png" width="120" alt="VAIKIAK"></p>

# VAIKIAK

Un widget nella barra dei menu del Mac che ti dice **se stai consumando i token di Claude più in fretta del solito**, quando finirai il limite e **quali richieste costano di più**.

<p align="center">
  <img src="docs/img/pannello-chiaro.png" width="300" alt="Pannello chiaro">
  <img src="docs/img/pannello-scuro.png" width="300" alt="Pannello scuro">
</p>

## Cosa fa

- **Ritmo:** confronta gli ultimi 30 minuti con la tua media dei 14 giorni precedenti (verde, arancione, rosso).
- **Limiti:** legge da solo il limite delle 5 ore e della settimana e stima quando finiscono.
- **Richieste di oggi:** le più costose, in percentuale sul totale.
- **Barra del Mac:** scegli tu cosa mostrare (limite 5 ore, limite settimana, ritmo o solo icona) dal pulsante "Barra" nel pannello.
- **Fai subito:** consigli concreti, con il nome della chat lunga da chiudere.

## Requisiti

macOS 14 o più recente, Swift 5.9+ (Xcode o Command Line Tools) e Claude Code (`claude`) installato.

## Avvio

    ./build.sh && open Vaikiak.app

## Limiti: accesso separato

Il widget legge i limiti con `claude /usage`, che non consuma token. Usa un accesso suo, così il terminale normale non cambia:

    CLAUDE_CONFIG_DIR="$HOME/.claude-widget" claude auth login --claudeai

## Privacy

- Legge in **sola lettura** le chat in `~/.claude/projects`.
- **Non invia nulla** a nessun server: gira tutto sul tuo Mac.
- Il peso dei token è una **stima** (input 1, output 5, scrittura cache 1,25, lettura cache 0,1).

## Sviluppo

    swift test
    Vaikiak.app/Contents/MacOS/Vaikiak --snapshot CARTELLA   # salva le immagini del pannello

Il codice è diviso in `TokenCore` (logica e test) e `TokenWidget` (interfaccia).

## Licenza

MIT
