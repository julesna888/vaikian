<p align="center"><img src="assets/logo.png" width="120" alt="VAIKIAK"></p>

# VAIKIAK

🇮🇹 [Versione italiana](README.md)

A Mac menu bar widget that tells you **whether you're burning through Claude tokens faster than usual**, when you'll hit your limit, and **which requests cost the most**.

<p align="center">
  <img src="docs/img/pannello-chiaro-en.png" width="300" alt="Light panel">
  <img src="docs/img/pannello-scuro-en.png" width="300" alt="Dark panel">
</p>

## What it does

- **Pace:** compares the last 30 minutes with your own average over the previous 14 days.
- **Limits:** reads your 5-hour and weekly limits by itself and estimates when they run out.
- **Today's requests:** the most expensive ones, as a percentage of the total.
- **Do this now:** concrete tips, naming the long chat to close.
- **Language:** pick Italian or English on first launch (change it later in Settings). Strings live in `lang/*.json`.
- **Menu bar:** choose what to show (5-hour limit, weekly limit, pace, or icon only) from "Settings" in the panel.

## Requirements

macOS 14 or newer, Swift 5.9+ (Xcode or Command Line Tools) and Claude Code (`claude`) installed.

## Install (3 steps)

1. Install [Claude Code](https://claude.com/claude-code) and sign in: run `claude` in Terminal and follow the prompts.
2. Clone and build:

       git clone https://github.com/julesna888/vaikiak && cd vaikiak && ./build.sh

3. Open the app: `open Vaikiak.app`. It appears in the menu bar.

It reads **your** chats in `~/.claude/projects` and **your** limits, so it works with your own account (Pro, Max, Team).

## Two accounts (optional)

To show limits for an account different from your terminal's, sign in separately for the widget:

    CLAUDE_CONFIG_DIR="$HOME/.claude-widget" claude auth login --claudeai

If `~/.claude-widget` exists the widget uses it; otherwise it uses your normal account.

## Troubleshooting

- **"Limit unavailable":** `claude` isn't installed or you aren't signed in. Try `claude -p "/usage"` in Terminal.
- **macOS blocks the app:** right-click `Vaikiak.app`, then Open.

## Privacy

Read-only access to `~/.claude/projects`. Nothing is sent anywhere: it all runs on your Mac. Token weight is an estimate (input 1, output 5, cache write 1.25, cache read 0.1).

## Development

    swift test
    Vaikiak.app/Contents/MacOS/Vaikiak --snapshot FOLDER [--demo] [--lang it|en|none]

## License

MIT
