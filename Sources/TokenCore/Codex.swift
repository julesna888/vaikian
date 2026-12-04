import Foundation

/// Ultimi limiti trovati in una chat di Codex.
struct CodexReading {
    struct Window { let percent: Double; let minutes: Int; let reset: Date? }
    let time: Date
    let windows: [Window]

    /// Fino a 5 ore è la finestra breve, oltre è quella lunga. Un reset già passato riporta a zero.
    func limits(now: Date) -> Limits? {
        func limit(_ window: Window?) -> Limit? {
            guard let window else { return nil }
            let expired = window.reset.map { $0 <= now } ?? false
            return Limit(percent: expired ? 0 : Int(window.percent.rounded()), reset: "—", resetDate: expired ? nil : window.reset)
        }
        let session = limit(windows.first { $0.minutes <= 300 })
        let week = limit(windows.first { $0.minutes > 300 })
        return session == nil && week == nil ? nil : Limits(session: session, week: week)
    }
}

/// Chat di Codex (`~/.codex/sessions`). `model` passa da un blocco di righe al successivo.
func parseCodex(_ data: Data, session: String, model: inout String) -> (calls: [Call], prompts: [Prompt], reading: CodexReading?) {
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var calls: [Call] = []
    var prompts: [Prompt] = []
    var reading: CodexReading?
    var current = model
    forEachLine(data) { line in
        guard let e = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let payload = e["payload"] as? [String: Any] else { return }
        if e["type"] as? String == "turn_context" { current = payload["model"] as? String ?? current; return }
        guard e["type"] as? String == "event_msg",
              let time = (e["timestamp"] as? String).flatMap(iso.date(from:)) else { return }
        switch payload["type"] as? String {
        case "user_message":
            guard let said = payload["message"] as? String, !said.isEmpty, !said.hasPrefix("<") else { return }
            prompts.append(Prompt(time: time, session: session, text: String(said.prefix(600))))
        case "token_count":
            if let rates = payload["rate_limits"] as? [String: Any] {
                let windows = ["primary", "secondary"].compactMap { name -> CodexReading.Window? in
                    guard let w = rates[name] as? [String: Any], let used = w["used_percent"] as? Double,
                          let minutes = w["window_minutes"] as? Int else { return nil }
                    return .init(percent: used, minutes: minutes, reset: (w["resets_at"] as? Double).map { Date(timeIntervalSince1970: $0) })
                }
                if !windows.isEmpty { reading = CodexReading(time: time, windows: windows) }
            }
            guard let info = payload["info"] as? [String: Any],
                  let last = info["last_token_usage"] as? [String: Any],
                  let total = (info["total_token_usage"] as? [String: Any])?["total_tokens"] as? Int else { return }
            func n(_ key: String) -> Int { last[key] as? Int ?? 0 }
            // Codex ripete lo stesso conteggio: il totale progressivo della chat identifica la chiamata.
            var call = Call(id: "codex-\(session)-\(total)", time: time, model: current, isAgent: false,
                            input: max(n("input_tokens") - n("cached_input_tokens"), 0), output: n("output_tokens"),
                            cacheWrite: 0, cacheRead: n("cached_input_tokens"))
            call.source = "codex"
            calls.append(call)
        default:
            return
        }
    }
    model = current
    return (calls, prompts, reading)
}
