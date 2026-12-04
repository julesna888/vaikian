import Foundation

private let block: TimeInterval = 30 * 60

/// Peso degli ultimi 30 minuti diviso la media dei blocchi attivi dei 14 giorni precedenti.
public func pace(_ calls: [Call], now: Date) -> Double? {
    var blocks: [Int: Double] = [:]
    for call in calls {
        let index = Int(now.timeIntervalSince(call.time) / block)
        if index >= 0 && index <= 14 * 48 { blocks[index, default: 0] += call.weight }
    }
    let current = blocks.removeValue(forKey: 0) ?? 0
    let past = blocks.values.filter { $0 > 0 }
    guard !past.isEmpty else { return nil }
    return current / (past.reduce(0, +) / Double(past.count))
}

public func hourly(_ calls: [Call], now: Date, hours: Int) -> [Double] {
    var result = [Double](repeating: 0, count: hours)
    for call in calls {
        let ago = Int(floor(now.timeIntervalSince(call.time) / 3600))
        if ago >= 0 && ago < hours { result[hours - 1 - ago] += call.weight }
    }
    return result
}

public struct Request {
    public let text: String
    public let time: Date
    public let weight: Double
    public let calls: [Call]
    public var session: String = ""
    public init(text: String, time: Date, weight: Double, calls: [Call], session: String = "") {
        self.text = text; self.time = time; self.weight = weight; self.calls = calls; self.session = session
    }
}

public func requests(calls: [(session: String, call: Call)], prompts: [Prompt]) -> [Request] {
    let bySession = Dictionary(grouping: prompts, by: \.session).mapValues { $0.sorted { $0.time < $1.time } }
    var groups: [String: (session: String, prompt: Prompt, calls: [Call])] = [:]
    for (session, call) in calls {
        guard let prompt = bySession[session]?.last(where: { $0.time <= call.time }) else { continue }
        groups["\(session)|\(prompt.time.timeIntervalSince1970)", default: (session, prompt, [])].calls.append(call)
    }
    return groups.values
        .map { Request(text: $0.prompt.text, time: $0.prompt.time,
                       weight: $0.calls.reduce(0) { $0 + $1.weight }, calls: $0.calls, session: $0.session) }
        .sorted { $0.weight > $1.weight }
}

/// Testo di una richiesta pronto da mostrare: senza allegati, su una riga, tagliato tra parole. Vuoto se c'erano solo allegati.
public func cleanPrompt(_ text: String, limit: Int = 60) -> String {
    let stripped = text.replacingOccurrences(of: #"@"[^"]*"|@\S+|\[Image[^\]]*\]"#, with: " ", options: .regularExpression)
    var out = ""
    for word in stripped.split(whereSeparator: \.isWhitespace) {
        let next = out.isEmpty ? String(word) : out + " " + word
        if next.count > limit { return (out.isEmpty ? String(word.prefix(limit)) : out) + "…" }
        out = next
    }
    return out
}

/// Un consiglio: `key` è la chiave di traduzione, `arg` un dato da inserire nella frase.
public struct Tip: Hashable {
    public let key: String
    public let arg: String?
    /// Per la chat lunga: progetto, ultima richiesta e quando.
    public var folder: String?
    public var last: String?
    public var time: Date?
    public init(_ key: String, _ arg: String? = nil) { self.key = key; self.arg = arg }
}

public func tips(_ today: [Request], chats: [String: Chat] = [:]) -> [Tip] {
    let calls = today.flatMap(\.calls)
    let total = calls.reduce(0) { $0 + $1.weight }
    let agents = calls.filter(\.isAgent).reduce(0) { $0 + $1.weight }
    let sum = today.reduce(0) { $0 + $1.weight }
    var result: [Tip] = []
    // La chat lunga si riconosce dal titolo; se manca, dall'ultima richiesta.
    if let long = today.filter({ $0.calls.contains { $0.cacheRead > 150_000 } }).max(by: { $0.time < $1.time }) {
        let chat = chats[long.session]
        let said = cleanPrompt(long.text, limit: 90)
        var tip = Tip("tip.long", chat?.title ?? cleanPrompt(long.text, limit: 35))
        tip.folder = chat?.folder; tip.last = said.isEmpty ? nil : said; tip.time = long.time
        result.append(tip)
    }
    if agents > 0.3 * total { result.append(Tip("tip.agents")) }
    if today.contains(where: { r in
        r.calls.count <= 2 && r.calls.contains { $0.model.contains("opus") || $0.model.contains("fable") }
    }) { result.append(Tip("tip.lighter")) }
    if today.count >= 2 && today.contains(where: { $0.weight > 0.2 * sum }) {
        result.append(Tip("tip.split"))
    }
    return result.isEmpty ? [Tip("tip.ok")] : result
}
