# VAIKIAK

Widget nella barra del Mac: ritmo di consumo, limiti Pro, richieste più costose, consigli.

## Avvio

    ./build.sh && open Vaikiak.app

## Limiti: accesso separato

    CLAUDE_CONFIG_DIR="$HOME/.claude-widget" claude auth login --claudeai

Il widget usa solo questo accesso; il terminale normale non cambia.

## Test

    swift test

## Cosa legge
Le chat in `~/.claude/projects` (sola lettura). Il peso dei token è una stima.
Salva immagini del pannello: `Vaikiak.app/Contents/MacOS/Vaikiak --snapshot CARTELLA`
