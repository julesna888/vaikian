import Foundation
import SQLite3

// Lettori degli strumenti che non si possono leggere "a righe nuove": il file cambiato si rilegge intero.
// Formati ricavati dai progetti open source ccusage e CodexBar.

public typealias Parsed = (calls: [(session: String, call: Call)], prompts: [Prompt])

private typealias Object = [String: Any]

private func object(_ data: Data) -> Object? { (try? JSONSerialization.jsonObject(with: data)) as? Object }

private func lines(_ data: Data) -> [Object] {
    var out: [Object] = []
    forEachLine(data) { if let o = object($0) { out.append(o) } }
    return out
}

private func date(_ value: Any?) -> Date? {
    if let ms = value as? Double { return Date(timeIntervalSince1970: ms > 1e11 ? ms / 1000 : ms) }
    guard let text = value as? String else { return nil }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let found = iso.date(from: text) { return found }
    iso.formatOptions = [.withInternetDateTime]
    return iso.date(from: text)
}

private func int(_ object: Object, _ key: String) -> Int { (object[key] as? NSNumber)?.intValue ?? 0 }

/// Il testo di un contenuto che può essere stringa o lista di pezzi `{text}`.
private func text(_ content: Any?) -> String {
    if let s = content as? String { return s }
    return (content as? [Object])?.compactMap { $0["text"] as? String }.joined(separator: " ") ?? ""
}

private struct Collector {
    let source: String
    var calls: [(session: String, call: Call)] = []
    var prompts: [Prompt] = []

    mutating func call(_ id: String, _ session: String, _ time: Date, _ model: Any?, input: Int, output: Int, write: Int = 0, read: Int = 0) {
        guard input + output + write + read > 0 else { return }
        var c = Call(id: "\(source)-\(id)", time: time, model: model as? String ?? "", isAgent: false,
                     input: max(input, 0), output: output, cacheWrite: write, cacheRead: read)
        c.source = source
        calls.append((session, c))
    }

    mutating func prompt(_ session: String, _ time: Date, _ said: String) {
        guard !said.isEmpty, !said.hasPrefix("<") else { return }
        prompts.append(Prompt(time: time, session: session, text: String(said.prefix(600))))
    }

    var result: Parsed { (calls, prompts) }
}

/// Gemini CLI: `~/.gemini/tmp/*/chats/*.json(l)`.
public func parseGemini(_ data: Data, file: String) -> Parsed {
    var out = Collector(source: "gemini")
    let whole = object(data)
    let records = (whole?["messages"] as? [Object]) ?? lines(data)
    let session = (whole?["sessionId"] as? String) ?? records.lazy.compactMap { $0["sessionId"] as? String }.first ?? file
    for (i, r) in records.enumerated() {
        guard let time = date(r["timestamp"]) else { continue }
        if r["type"] as? String == "user" { out.prompt(session, time, text(r["content"])) }
        guard let t = r["tokens"] as? Object else { continue }
        let cached = int(t, "cached")
        out.call("\(session)-\(r["id"] as? String ?? String(i))", session, time, r["model"],
                 input: int(t, "input") - cached, output: int(t, "output") + int(t, "thoughts"), read: cached)
    }
    return out.result
}

/// Qwen Code: `~/.qwen/projects/*/chats/*.jsonl`.
public func parseQwen(_ data: Data, file: String) -> Parsed {
    var out = Collector(source: "qwen")
    for (i, r) in lines(data).enumerated() {
        guard let time = date(r["timestamp"]) else { continue }
        let session = r["sessionId"] as? String ?? file
        if r["type"] as? String == "user" { out.prompt(session, time, text((r["message"] as? Object)?["parts"])) }
        guard r["type"] as? String == "assistant", let u = r["usageMetadata"] as? Object else { continue }
        let cached = int(u, "cachedContentTokenCount")
        out.call("\(session)-\(r["uuid"] as? String ?? String(i))", session, time, r["model"],
                 input: int(u, "promptTokenCount") - cached,
                 output: int(u, "candidatesTokenCount") + int(u, "thoughtsTokenCount"), read: cached)
    }
    return out.result
}

/// Amp: `~/.local/share/amp/threads/*.json`.
public func parseAmp(_ data: Data, file: String) -> Parsed {
    var out = Collector(source: "amp")
    guard let thread = object(data) else { return out.result }
    let session = thread["id"] as? String ?? file
    let created = date(thread["created"])
    for (i, m) in ((thread["messages"] as? [Object]) ?? []).enumerated() {
        let u = m["usage"] as? Object
        guard let time = date(u?["timestamp"]) ?? date(m["timestamp"]) ?? date((m["meta"] as? Object)?["sentAt"]) ?? created else { continue }
        if m["role"] as? String == "user" { out.prompt(session, time, text(m["content"])) }
        guard let u else { continue }
        out.call("\(session)-\(i)", session, time, u["model"], input: int(u, "inputTokens"), output: int(u, "outputTokens"),
                 write: int(u, "cacheCreationInputTokens"), read: int(u, "cacheReadInputTokens"))
    }
    return out.result
}

/// GitHub Copilot CLI: `~/.copilot/session-state/*/events.jsonl`.
public func parseCopilot(_ data: Data, file: String) -> Parsed {
    var records = Collector(source: "copilot")
    var totals = Collector(source: "copilot")
    for (i, e) in lines(data).enumerated() {
        guard let time = date(e["timestamp"]), let body = e["data"] as? Object else { continue }
        func add(_ out: inout Collector, _ id: String, _ model: Any?, _ u: Object) {
            let read = int(u, "cacheReadTokens"), write = int(u, "cacheWriteTokens")
            out.call(id, file, time, model, input: int(u, "inputTokens") - read - write,
                     output: int(u, "outputTokens"), write: write, read: read)
        }
        switch e["type"] as? String {
        case "user.message":
            let said = body["content"] as? String ?? ""
            records.prompt(file, time, said)
        case "session.usage_record":
            if let u = body["usage"] as? Object { add(&records, "\(file)-\(i)", u["model"], u) }
        case "session.shutdown":
            for (model, metrics) in (body["modelMetrics"] as? [String: Object]) ?? [:] {
                if let u = metrics["usage"] as? Object { add(&totals, "\(file)-\(i)-\(model)", model, u) }
            }
        default:
            continue
        }
    }
    // I totali di fine sessione ripetono le singole voci: valgono solo se le voci mancano.
    return (records.calls.isEmpty ? totals.calls : records.calls, records.prompts)
}

private func openCode(_ out: inout Collector, _ m: Object, id: String, session: String, said: String) {
    guard let time = date((m["time"] as? Object)?["created"]) else { return }
    if m["role"] as? String == "user" { out.prompt(session, time, said) }
    guard let t = m["tokens"] as? Object else { return }
    let cache = t["cache"] as? Object ?? [:]
    out.call(id, session, time, m["modelID"], input: int(t, "input"), output: int(t, "output") + int(t, "reasoning"),
             write: int(cache, "write"), read: int(cache, "read"))
}

/// OpenCode vecchio formato: un file per messaggio in `storage/message/<chat>/`.
public func parseOpenCodeMessage(_ data: Data, file: String) -> Parsed {
    var out = Collector(source: "opencode")
    if let m = object(data) {
        openCode(&out, m, id: m["id"] as? String ?? file, session: m["sessionID"] as? String ?? "",
                 said: (m["summary"] as? Object)?["title"] as? String ?? "")
    }
    return out.result
}

/// OpenCode nuovo formato: database SQLite, aperto in sola lettura.
public func readOpenCodeDatabase(_ url: URL, since: Date) -> Parsed {
    var out = Collector(source: "opencode")
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return out.result }
    let query = """
        SELECT m.id, m.session_id, m.data,
               (SELECT json_extract(p.data, '$.text') FROM part p
                 WHERE p.message_id = m.id AND json_extract(p.data, '$.type') = 'text' LIMIT 1)
        FROM message m WHERE m.time_created >= \(Int(max(since.timeIntervalSince1970, 0) * 1000))
        """
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement) }
    guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { return out.result }
    while sqlite3_step(statement) == SQLITE_ROW {
        func column(_ i: Int32) -> String { sqlite3_column_text(statement, i).map { String(cString: $0) } ?? "" }
        if let m = object(Data(column(2).utf8)) { openCode(&out, m, id: column(0), session: column(1), said: column(3)) }
    }
    return out.result
}

/// Rilegge solo i file cambiati; il resto viene dalla memoria.
public final class FileStore: Store {
    private let root: URL
    private let accept: (URL) -> Bool
    private let parse: (URL, Date) -> Parsed
    private var cache: [String: (modified: Date, parsed: Parsed)] = [:]

    public init(root: URL, accept: @escaping (URL) -> Bool, parse: @escaping (URL, Date) -> Parsed) {
        self.root = root
        self.accept = accept
        self.parse = parse
    }

    public func load(since: Date) -> Parsed {
        var all: Parsed = ([], [])
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
        while let url = files?.nextObject() as? URL {
            guard accept(url) else { continue }
            // I database scrivono prima nel file "-wal": conta la modifica più recente dei due.
            let stamps = [url.path, url.path + "-wal"].compactMap {
                (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date
            }
            guard let modified = stamps.max(), modified >= since else { continue }
            if cache[url.path]?.modified != modified {
                autoreleasepool { cache[url.path] = (modified, parse(url, since)) }
            }
            if let parsed = cache[url.path]?.parsed {
                all.calls += parsed.calls
                all.prompts += parsed.prompts
            }
        }
        return all
    }
}

/// Antigravity: quota letta con `agy -p /usage --output-format json`.
public func parseAntigravityUsage(_ data: Data) -> Limits? {
    guard let report = object(data), report["status"] as? String == "SUCCESS",
          let groups = ((report["command"] as? Object)?["data"] as? Object)?["groups"] as? [Object] else { return nil }
    var session: Limit?, week: Limit?
    for bucket in groups.flatMap({ ($0["buckets"] as? [Object]) ?? [] }) where bucket["disabled"] as? Bool != true {
        guard let left = (bucket["remaining_fraction"] ?? bucket["remainingFraction"]) as? Double else { continue }
        let name = [bucket["window"], bucket["bucket_id"], bucket["bucketId"], bucket["id"]].compactMap { $0 as? String }
            .joined(separator: " ").lowercased()
        let reset = date(bucket["reset_time"] ?? bucket["resetTime"])
        let limit = Limit(percent: Int(((1 - left) * 100).rounded()), reset: "—", resetDate: reset)
        // Tra i vari modelli vale il più consumato.
        if name.contains("week") { if limit.percent >= week?.percent ?? -1 { week = limit } }
        else if limit.percent >= session?.percent ?? -1 { session = limit }
    }
    return session == nil && week == nil ? nil : Limits(session: session, week: week)
}

/// `agy` non deve mai aprire il browser da solo: nel suo PATH `open` è un comando che fallisce.
public func fetchAntigravityUsage(binary: String) async -> Limits? {
    await Task.detached {
        let shim = FileManager.default.temporaryDirectory.appendingPathComponent("vaikian-noopen")
        try? FileManager.default.createDirectory(at: shim, withIntermediateDirectories: true)
        try? FileManager.default.createSymbolicLink(atPath: shim.appendingPathComponent("open").path, withDestinationPath: "/usr/bin/false")
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "\(shim.path):\((binary as NSString).deletingLastPathComponent):/bin"
        environment["BROWSER"] = "/usr/bin/false"
        environment["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        return runCommand(binary, ["-p", "/usage", "--output-format", "json"], environment: environment, timeout: 60)
            .flatMap(parseAntigravityUsage)
    }.value
}
