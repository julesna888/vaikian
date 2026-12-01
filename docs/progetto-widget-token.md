# Widget consumi Claude (barra del Mac)

## Scopo
Capire a colpo d'occhio se **a questo ritmo finisco presto i token**, e avere **consigli da applicare subito**.

## Cosa vedi
Nella barra: pallino colorato e ritmo (🟢 calmo, 🟡 sostenuto, 🔴 veloce).
Cliccando:

```
┌ Ritmo ora: VELOCE 🔴 ───────────────┐
│ 2,1× la tua media                   │
│ Limite 5 ore: ~finisce alle 19:40   │
│ ▁▂▃▅▇  ultime 5 ore                 │
├ Richieste più costose di oggi ──────┤
│ 1. "controlla il repo"     ███      │
│ 2. "scrivi uno script"     ██       │
├ Fai subito ─────────────────────────┤
│ • Chat molto lunga: aprine una nuova│
└─────────────────────────────────────┘
```
(numeri finti)

## Strade valutate
- **A. Pagina nel browser:** più spazio, più facile. Va aperta a mano.
- **B. Barra del Mac:** sempre visibile, meno spazio. **Scelta da te.**

## Regole di calcolo
- Fonte: file delle chat in `~/.claude/projects`, anche quelli degli agenti secondari. Solo lettura.
- Ogni chiamata si conta **una volta** (`requestId`, valore più alto).
- **Peso:** testo in entrata 1, risposta 5, scrittura in memoria 1,25, rilettura 0,1. È una stima basata sui rapporti di prezzo.
- **Richiesta tua:** un tuo messaggio più tutte le chiamate fino al successivo.
- **Ritmo:** peso degli ultimi 30 minuti diviso la media per mezz'ora attiva degli ultimi 14 giorni. Fino a 1 verde, fino a 2 giallo, oltre rosso.

## Limite dell'abbonamento
**Lo prende da solo.** Ogni 5 minuti esegue `claude -p "/usage" --output-format json --no-session-persistence`.
- Provato il 2026-12-01: costo 0 token. Restituisce percentuale settimanale, reset e consigli ufficiali.
- Con l'account Pro compaiono 5 ore ("Current session") e settimana. Se una riga manca, il widget la nasconde.
- La stima di quando arrivi al 100% nasce dalle letture successive, segnata con `~`.
- Account scelto: **Pro, quello dell'app**. Il terminale resta su Max.
- Il widget usa un accesso separato: `CLAUDE_CONFIG_DIR=~/.claude-widget`. Verificato il 2026-12-01: legge Pro.
- Il ritmo dai file locali somma tutte le chat del Mac, di qualunque account.
- Se il comando fallisce: "limite non disponibile" e resta il ritmo.
- Il widget non legge password né chiavi.

## Consigli (regole fisse, non usano token)
| Segnale | Consiglio |
|---|---|
| Rilettura oltre 150.000 per chiamata | Apri una chat nuova |
| Agenti secondari oltre 30% del peso | Chiedi di non usare agenti |
| Modello più costoso su richieste brevi | Passa a un modello più leggero |
| Una richiesta oltre 20% della giornata | Spezzala in passi più piccoli |

Se nessun segnale scatta: "Tutto ok".

## Tecnica (scelta mia)
- App nativa Swift (SwiftUI), senza librerie esterne. Solo Mac.
- Aggiornamento ogni 60 secondi, rilegge solo i file cambiati.
- Righe rotte o sconosciute: saltate.
- Il widget non invia nulla in rete; solo il comando ufficiale contatta Anthropic.
- Un test automatico su doppioni, peso e divisione per richiesta.

## Fuori da questa versione
Costi in euro, notifiche, storico a mesi, avvio automatico, altri programmi di IA.
