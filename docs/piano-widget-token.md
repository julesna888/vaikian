# Widget consumi Claude: piano di lavoro


**Goal:** app nella barra del Mac che mostra ritmo, limiti Pro, richieste costose e consigli.

**Architecture:** libreria `TokenCore` (logica pura, testata) più app `TokenWidget` (SwiftUI, `MenuBarExtra`). Dati dai file delle chat e dal comando `claude /usage`.

**Tech Stack:** Swift 6.3 (language mode 5), SwiftPM, SwiftUI, XCTest. Nessuna libreria esterna.

**Spec:** `progetto-widget-token.md`

## Global Constraints
- macOS 14 o successivo; il Mac è Intel (x86_64).
- Cartella progetto: `ClaudePace/`. `git init` lì; un commit per task.
- Sola lettura su `~/.claude/projects`. Nessuna rete diretta, nessuna password o chiave.
- Testi dell'interfaccia in italiano. Stime sempre con `~`.
- Pesi: input 1, output 5, cache write 1.25, cache read 0.1.
- Colori: ritmo ≤1 verde, ≤2 giallo, oltre rosso. Ritmo assente: grigio.

## Review Focus
1. Stessa `requestId` su più righe o file: conta una volta, valore più alto (Task 1).
2. Riga rotta, vuota o senza `usage`: saltata (Task 1).
3. Nessuno storico o nessuna attività: ritmo `nil`, mai divisione per zero (Task 2).
4. `/usage` senza riga 5 ore, con reset "6pm", o testo diverso: campo assente, nessun crash (Task 3).
5. App lanciata dal Finder senza `PATH`, oppure comando fallito o bloccato: "limite non disponibile", timeout 30 s (Task 3).

---

### Task 1: Lettura delle chat

**Files:** Create `ClaudePace/Package.swift`, `Sources/TokenCore/Logs.swift`, `Tests/TokenCoreTests/LogsTests.swift`, `.gitignore` (`.build/`, `*.app`)

**Interfaces — Produces** (tutti `public`):
```swift
struct Call { let id: String; let time: Date; let model: String; let isAgent: Bool
  let input, output, cacheWrite, cacheRead: Int; var weight: Double }
struct Prompt { let time: Date; let session: String; let text: String }
func parseLog(_ text: String, session: String, isAgent: Bool) -> (calls: [Call], prompts: [Prompt])
func dedup(_ calls: [Call]) -> [Call]
final class LogStore { init(root: URL); func load(since: Date) -> (calls: [(session: String, call: Call)], prompts: [Prompt]) }
```

Regole:
- Chiamata: `type == "assistant"` con `message.usage`; `id` = `requestId`, altrimenti `uuid`.
- Messaggio tuo: `type == "user"`, non `isMeta`, non `isSidechain`, non `isCompactSummary`, contenuto senza `tool_result`, e `origin.kind == "human"` oppure origin assente e testo che non inizia con `<`. Solo immagine: testo `"(immagine)"`.
- `isAgent`: percorso contiene `/subagents/`. La sessione di quei file è il nome della cartella padre di `subagents`.
- `load` legge ricorsivamente i `.jsonl` modificati dopo `since`; cache per percorso + data di modifica.

- [ ] Test:
```swift
// a = riga assistant r1: input 10, output 2; b = stessa r1: input 10, output 20
let p = parseLog([a, b, "{rotto", ""].joined(separator: "\n"), session: "s", isAgent: false)
XCTAssertEqual(dedup(p.calls).count, 1)
XCTAssertEqual(dedup(p.calls)[0].weight, 110)            // 10 + 20*5
// input 0, output 0, cacheWrite 100, cacheRead 1000 -> 225
// righe user: human, isMeta, tool_result, "<tag>" -> prompts.count == 1
```
- [ ] `swift test` fallisce; implementa con `JSONSerialization`; `swift test` passa.
- [ ] Commit `feat: read chat logs`.

### Task 2: Ritmo, richieste, consigli

**Files:** Create `Sources/TokenCore/Stats.swift`, `Tests/TokenCoreTests/StatsTests.swift`

**Interfaces — Consumes:** Task 1. **Produces:**
```swift
func pace(_ calls: [Call], now: Date) -> Double?
func hourly(_ calls: [Call], now: Date, hours: Int) -> [Double]        // dal più vecchio
struct Request { let text: String; let time: Date; let weight: Double; let calls: [Call] }
func requests(calls: [(session: String, call: Call)], prompts: [Prompt]) -> [Request]  // peso decrescente
func tips(_ today: [Request]) -> [String]
```
- `pace`: peso ultimi 30 min diviso media dei blocchi da 30 min con attività nei 14 giorni precedenti (finestra corrente esclusa).
- `requests`: ogni chiamata va all'ultimo messaggio della stessa sessione con `time <= call.time`; senza messaggio: scartata.
- `tips`, in quest'ordine, sulle richieste di oggi:
  1. un `cacheRead > 150_000` → "Chat molto lunga: aprine una nuova"
  2. peso agenti > 30% → "Chiedi di non usare agenti"
  3. richiesta con ≤2 chiamate e modello che contiene `opus` o `fable` → "Per richieste brevi usa un modello più leggero"
  4. almeno 2 richieste e una > 20% del totale → "Spezza le richieste grandi in passi più piccoli"
  - nessuna → `["Tutto ok"]`

- [ ] Test: `pace([], now:) == nil`; solo chiamate recenti → `nil`; storico un blocco peso 100 e ora peso 200 → `2.0`; due messaggi e tre chiamate → pesi assegnati e ordinati; stessa ora in sessioni diverse non si mescola; un test per consiglio più "Tutto ok".
- [ ] Fallisce, implementa, passa. Commit `feat: pace and tips`.

### Task 3: Limiti Pro

**Files:** Create `Sources/TokenCore/Limits.swift`, `Tests/TokenCoreTests/LimitsTests.swift`

**Produces:**
```swift
struct Limit { let percent: Int; let reset: String; let resetDate: Date? }
struct Limits { let session: Limit?; let week: Limit? }
func parseUsage(_ result: String, now: Date) -> Limits
func eta(_ readings: [(Date, Int)], resetDate: Date?) -> Date?
func fetchUsage() async -> Limits?
```
- Righe: `Current session: N% used · resets <reset>` e `Current week (all models): …`. `<reset>` es. `Dec 1 at 11:49pm (Europe/Rome)` o `Dec 3 at 6pm (…)`; anno dedotto da `now`.
- `eta`: pendenza tra prima e ultima lettura; `nil` se meno di 2, distanza < 5 min, non cresce, o arriva dopo il reset. Se la percentuale scende, scarta le letture precedenti.
- `fetchUsage`: `claude -p /usage --output-format json --no-session-persistence`, ambiente `CLAUDE_CONFIG_DIR=~/.claude-widget`, directory temporanea. Cerca `claude` in `~/.nvm/versions/node/*/bin` (versione più alta), `~/.local/bin`, `/usr/local/bin`, `/opt/homebrew/bin`; aggiunge quella cartella al `PATH`. Legge `result`. Timeout 30 s.

- [ ] Test: testo reale → session 20, week 3; senza riga session → `session == nil`; "6pm" produce `resetDate`; testo estraneo → entrambi `nil`; letture (0 min, 20), (10 min, 30) → eta 70 min dopo l'ultima; reset prima → `nil`; calo → `nil`.
- [ ] Fallisce, implementa, passa. Commit `feat: read plan limits`.

### Task 4: Interfaccia e avvio

**Files:** Create `Sources/TokenWidget/App.swift`, `Sources/TokenWidget/PanelView.swift`, `build.sh`, `README.md`

**Interfaces — Consumes:** tutto quanto sopra.
- `@MainActor final class Model: ObservableObject`: chat ogni 60 s (fuori dal thread principale), limiti ogni 300 s.
- Etichetta barra: pallino colorato più `1,4×` (`—` se assente).
- Pannello largo 340: titolo "Ritmo ora: CALMO/SOSTENUTO/VELOCE/NESSUN DATO"; barre 5 ore e settimana con reset e `~finisce alle HH:mm`; grafico ultime 5 ore (Swift Charts); prime 5 richieste di oggi (testo su una riga) con barra proporzionale; "Fai subito"; pulsanti "Aggiorna" ed "Esci".
- Senza limiti: "limite non disponibile".
- `.menuBarExtraStyle(.window)`, `NSApp.setActivationPolicy(.accessory)`.
- `build.sh`: `swift build -c release`, crea `ClaudePace.app` con `Info.plist` (`LSUIElement` true), firma ad-hoc.

- [ ] `swift test && ./build.sh` senza errori; `open ClaudePace.app`.
- [ ] Controllo visivo del pannello in chiaro e scuro; percentuali uguali a quelle di `/usage`.
- [ ] README: avvio e login separato. Commit `feat: menu bar app`.
