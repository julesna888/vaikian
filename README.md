<p align="center"><img src="assets/logo.png" width="120" alt="VAIKIAK"></p>

# VAIKIAK

🇬🇧 [English version](README.en.md)

Un widget nella barra dei menu del Mac che ti dice **se stai consumando i token di Claude più in fretta del solito**, quando finirai il limite e **quali richieste costano di più**.

<p align="center">
  <img src="docs/img/pannello-chiaro.png" width="300" alt="Pannello chiaro">
  <img src="docs/img/pannello-scuro.png" width="300" alt="Pannello scuro">
</p>

## Cosa fa

- **Ritmo:** confronta gli ultimi 30 minuti con la tua media dei 14 giorni precedenti (verde, arancione, rosso).
- **Limiti:** legge da solo il limite delle 5 ore e della settimana e stima quando finiscono.
- **Richieste di oggi:** le più costose, in percentuale sul totale.
- **Lingua:** al primo avvio scegli italiano o inglese (si cambia da Impostazioni). Le frasi stanno in `lang/*.json`: per aggiungere una lingua copia `lang/en.json`, traducilo e aggiungi la lingua in `Sources/TokenWidget/Lang.swift`.
- **Barra del Mac:** scegli tu cosa mostrare (limite 5 ore, limite settimana, ritmo o solo icona) da "Impostazioni" nel pannello.
- **Fai subito:** consigli concreti, con il nome della chat lunga da chiudere.

## Requisiti

macOS 14 o più recente, Swift 5.9+ (Xcode o Command Line Tools) e Claude Code (`claude`) installato.

## Installazione (3 passi)

1. Installa [Claude Code](https://claude.com/claude-code) e fai l'accesso: scrivi `claude` nel Terminale e segui le istruzioni.
2. Scarica questo repo e compila:

       git clone https://github.com/julesna888/vaikiak && cd vaikiak && ./build.sh

3. Apri l'app: `open Vaikiak.app`. Appare nella barra del Mac.

Il widget legge **le tue** chat in `~/.claude/projects` e **il tuo** limite, quindi funziona con il tuo account (Pro, Max, Team).

## Se hai due account (opzionale)

Per mostrare i limiti di un account diverso da quello del terminale, fai un accesso separato per il widget:

    CLAUDE_CONFIG_DIR="$HOME/.claude-widget" claude auth login --claudeai

Se la cartella `~/.claude-widget` esiste, il widget usa quella; altrimenti usa l'account normale.

## Problemi comuni

- **"Limite non disponibile":** `claude` non è installato o non hai fatto l'accesso. Prova `claude -p "/usage"` nel Terminale.
- **macOS blocca l'app:** tasto destro su `Vaikiak.app`, poi Apri.
- **Chat in un'altra cartella:** il widget legge solo `~/.claude/projects`.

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
