# VAIKIAN per Windows e Linux (Tauri)

Logica in `src-tauri/src/core/` (porting di `Sources/TokenCore/`), interfaccia in `ui/`.
Frasi e logo arrivano da `../lang/` e `../assets/logo.svg`.

```bash
cd desktop/src-tauri && cargo test
```

```bash
cd desktop/src-tauri && cargo tauri build
```

`--demo` avvia l'app con dati finti.

## Icona nella barra

- **Windows:** due icone con i numeri. Filo colorato in basso: 5 ore. In alto: settimana.
  Le icone nuove possono finire nel riquadro nascosto della barra: vanno trascinate fuori.
- **Linux:** logo con le percentuali accanto. Il pannello si apre dal menu. GNOME richiede AppIndicator.

## Budget per modello

Nelle impostazioni ogni modello può essere **locale** (mostra i token generati) o avere un budget mensile in
chiamate, token o euro. Lo scrive l'utente: è una stima dalle chat, non il saldo del fornitore. Solo Windows e Linux.

## Cartelle dei dati

**Su Windows sono stati provati Claude Code e Qwen Code: funzionano. Gli altri strumenti, e tutto Linux, non sono provati su un computer vero.**
`~` è la cartella utente (`%USERPROFILE%` su Windows).

| Strumento | Cartella | Cosa dicono le fonti (dicembre 2026) |
|---|---|---|
| Claude Code | `~/.claude/projects` | provata su Windows. Programma in `~/.local/bin`: [guida ufficiale](https://code.claude.com/docs/en/setup) |
| Codex | `~/.codex/sessions` (`CODEX_HOME`) | solo fonti non ufficiali |
| GitHub Copilot CLI | `~/.copilot/session-state` (`COPILOT_HOME`) | [guida ufficiale](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference) |
| OpenCode | `~/.local/share/opencode` (`OPENCODE_DATA_DIR`) | documentazione ufficiale, anche per Windows |
| Gemini CLI | `~/.gemini/tmp` (`GEMINI_DATA_DIR`) | [guida ufficiale](https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/session-management.md), che non parla di Windows |
| Qwen Code | `~/.qwen/projects` (`QWEN_DATA_DIR`) | provata su Windows |
| Amp | `~/.local/share/amp/threads` (`AMP_DATA_DIR`) | non verificata |
| Antigravity | programma `agy` nel `PATH` | non verificata. Su Windows la quota non viene chiesta |

Uno strumento non trovato resta spento. Nelle impostazioni si vede la cartella cercata.
