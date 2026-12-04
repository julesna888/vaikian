import Foundation

public struct Call {
    public let id: String
    public let time: Date
    public let model: String
    public let isAgent: Bool
    public let input, output, cacheWrite, cacheRead: Int
    /// Strumento di provenienza ("claude", "codex", "gemini"…).
    public var source = "claude"
    public var weight: Double {
        Double(input) + 5 * Double(output) + 1.25 * Double(cacheWrite) + 0.1 * Double(cacheRead)
    }
}

public struct Prompt {
    public let time: Date
    public let session: String
    public let text: String
}

public func parseLog(_ text: String, session: String, isAgent: Bool) -> (calls: [Call], prompts: [Prompt]) {
    parseLog(Data(text.utf8), session: session, isAgent: isAgent)
}

/// Chiama `body` per ogni riga non vuota, lavorando sui byte: dividere il testo per caratteri è troppo lento.
func forEachLine(_ data: Data, _ body: (Data) -> Void) {
    // I risultati degli strumenti sono le righe più grosse e non servono: saltati senza leggerli.
    let skip = Array(#""type":"tool_result""#.utf8)
    data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
        guard let base = raw.baseAddress else { return }
        var start = 0
        while start < raw.count {
            let line = base + start
            let length = memchr(line, 10, raw.count - start).map { UnsafeRawPointer($0) - line } ?? raw.count - start
            if length > 0, !(length > 2_000 && memmem(line, length, skip, skip.count) != nil) {
                body(Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: line), count: length, deallocator: .none))
            }
            start += length + 1
        }
    }
}

func parseLog(_ data: Data, session: String, isAgent: Bool) -> (calls: [Call], prompts: [Prompt]) {
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var calls: [Call] = []
    var prompts: [Prompt] = []
    forEachLine(data) { line in
        guard let e = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let time = (e["timestamp"] as? String).flatMap(iso.date(from:)),
              let message = e["message"] as? [String: Any] else { return }
        switch e["type"] as? String {
        case "assistant":
            guard let usage = message["usage"] as? [String: Any],
                  let id = (e["requestId"] ?? e["uuid"]) as? String else { return }
            func n(_ key: String) -> Int { usage[key] as? Int ?? 0 }
            calls.append(Call(id: id, time: time, model: message["model"] as? String ?? "", isAgent: isAgent,
                              input: n("input_tokens"), output: n("output_tokens"),
                              cacheWrite: n("cache_creation_input_tokens"), cacheRead: n("cache_read_input_tokens")))
        case "user":
            if ["isMeta", "isSidechain", "isCompactSummary"].contains(where: { e[$0] as? Bool == true }) { return }
            let origin = (e["origin"] as? [String: Any])?["kind"] as? String
            if let origin, origin != "human" { return }
            var said = message["content"] as? String
            if let blocks = message["content"] as? [[String: Any]] {
                if blocks.contains(where: { $0["type"] as? String == "tool_result" }) { return }
                said = blocks.compactMap { $0["text"] as? String }.joined(separator: " ")
                if said == "" && blocks.contains(where: { $0["type"] as? String == "image" }) { said = "(immagine)" }
            }
            guard let said, !said.isEmpty, origin == "human" || !said.hasPrefix("<") else { return }
            prompts.append(Prompt(time: time, session: session, text: String(said.prefix(600))))
        default:
            return
        }
    }
    return (calls, prompts)
}

/// Una riga per ogni blocco di risposta ripete lo stesso consumo: tiene il valore più alto.
public func dedup(_ calls: [Call]) -> [Call] {
    var best: [String: Call] = [:]
    for call in calls where call.weight >= (best[call.id]?.weight ?? -1) { best[call.id] = call }
    return best.values.sorted { $0.time < $1.time }
}

/// Chiunque sappia dare chiamate e richieste da una certa data in poi.
public protocol Store {
    func load(since: Date) -> (calls: [(session: String, call: Call)], prompts: [Prompt])
}

public final class LogStore: Store {
    private struct File {
        var modified = Date.distantPast
        var offset: UInt64 = 0
        var calls: [Call] = []
        var prompts: [Prompt] = []
        var session = ""
        var model = ""
        var codex: CodexReading?
        var chat = Chat()
    }

    private let root: URL
    private var cache: [String: File] = [:]

    private let isCodex: Bool
    private var latest: CodexReading?
    /// Titolo e cartella di ogni chat, per riconoscerla.
    public private(set) var chats: [String: Chat] = [:]

    public init(root: URL, isCodex: Bool = false) {
        self.root = root
        self.isCodex = isCodex
    }

    /// Limiti scritti da Codex nelle sue chat: vale la lettura più recente.
    public func codexLimits(now: Date) -> Limits? { latest?.limits(now: now) }

    /// Le chat crescono solo in coda: legge a blocchi e solo le righe aggiunte dall'ultima volta.
    private func read(_ url: URL, into file: inout File, isAgent: Bool) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if size < file.offset { file = File(session: file.session) } // file riscritto: si riparte
        guard (try? handle.seek(toOffset: file.offset)) != nil else { return }
        var pending = Data()
        func consume(_ data: Data) {
            if !isAgent { updateChat(&file.chat, from: data) }
            if isCodex {
                let parsed = parseCodex(data, session: file.session, model: &file.model)
                file.calls += parsed.calls
                file.prompts += parsed.prompts
                file.codex = parsed.reading ?? file.codex
            } else {
                let parsed = parseLog(data, session: file.session, isAgent: isAgent)
                file.calls += parsed.calls
                file.prompts += parsed.prompts
            }
            file.offset += UInt64(data.count)
        }
        var more = true
        while more {
            autoreleasepool {
                guard let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty else { more = false; return }
                pending.append(chunk)
                guard let end = pending.lastIndex(of: 10) else { return }
                consume(Data(pending[pending.startIndex...end]))
                pending = Data(pending[pending.index(after: end)...])
            }
        }
        // Ultima riga senza "a capo": si prende solo se è già un JSON completo.
        autoreleasepool {
            if !pending.isEmpty, (try? JSONSerialization.jsonObject(with: pending)) != nil { consume(pending) }
        }
        file.calls = dedup(file.calls)
    }

    public func load(since: Date) -> (calls: [(session: String, call: Call)], prompts: [Prompt]) {
        var calls: [Call] = []
        var sessions: [String: String] = [:]
        var prompts: [Prompt] = []
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
        while let url = files?.nextObject() as? URL {
            guard url.pathExtension == "jsonl",
                  let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  modified >= since else { continue }
            var file = cache[url.path] ?? File()
            if file.modified != modified {
                let parts = url.pathComponents
                let agents = parts.lastIndex(of: "subagents")
                file.session = agents.map { parts[$0 - 1] } ?? url.deletingPathExtension().lastPathComponent
                read(url, into: &file, isAgent: agents != nil)
                file.modified = modified
                cache[url.path] = file
            }
            for call in file.calls { sessions[call.id] = file.session }
            if file.chat != Chat() { chats[file.session] = file.chat }
            calls += file.calls
            prompts += file.prompts
            if let reading = file.codex, reading.time > (latest?.time ?? .distantPast) { latest = reading }
        }
        return (dedup(calls).map { (sessions[$0.id] ?? "", $0) }, prompts)
    }
}
