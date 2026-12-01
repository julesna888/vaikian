import Foundation

public struct Call {
    public let id: String
    public let time: Date
    public let model: String
    public let isAgent: Bool
    public let input, output, cacheWrite, cacheRead: Int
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
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var calls: [Call] = []
    var prompts: [Prompt] = []
    for line in text.split(separator: "\n") {
        guard let e = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let time = (e["timestamp"] as? String).flatMap(iso.date(from:)),
              let message = e["message"] as? [String: Any] else { continue }
        switch e["type"] as? String {
        case "assistant":
            guard let usage = message["usage"] as? [String: Any],
                  let id = (e["requestId"] ?? e["uuid"]) as? String else { continue }
            func n(_ key: String) -> Int { usage[key] as? Int ?? 0 }
            calls.append(Call(id: id, time: time, model: message["model"] as? String ?? "", isAgent: isAgent,
                              input: n("input_tokens"), output: n("output_tokens"),
                              cacheWrite: n("cache_creation_input_tokens"), cacheRead: n("cache_read_input_tokens")))
        case "user":
            if ["isMeta", "isSidechain", "isCompactSummary"].contains(where: { e[$0] as? Bool == true }) { continue }
            let origin = (e["origin"] as? [String: Any])?["kind"] as? String
            if let origin, origin != "human" { continue }
            var said = message["content"] as? String
            if let blocks = message["content"] as? [[String: Any]] {
                if blocks.contains(where: { $0["type"] as? String == "tool_result" }) { continue }
                said = blocks.compactMap { $0["text"] as? String }.joined(separator: " ")
                if said == "" && blocks.contains(where: { $0["type"] as? String == "image" }) { said = "(immagine)" }
            }
            guard let said, !said.isEmpty, origin == "human" || !said.hasPrefix("<") else { continue }
            prompts.append(Prompt(time: time, session: session, text: said))
        default:
            continue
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

public final class LogStore {
    private let root: URL
    private var cache: [String: (modified: Date, calls: [Call], prompts: [Prompt], session: String)] = [:]

    public init(root: URL) { self.root = root }

    public func load(since: Date) -> (calls: [(session: String, call: Call)], prompts: [Prompt]) {
        var calls: [Call] = []
        var sessions: [String: String] = [:]
        var prompts: [Prompt] = []
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
        while let url = files?.nextObject() as? URL {
            guard url.pathExtension == "jsonl",
                  let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  modified >= since else { continue }
            if cache[url.path]?.modified != modified {
                guard let text = try? String(decoding: Data(contentsOf: url), as: UTF8.self) else { continue }
                let parts = url.pathComponents
                let agents = parts.lastIndex(of: "subagents")
                let session = agents.map { parts[$0 - 1] } ?? url.deletingPathExtension().lastPathComponent
                let parsed = parseLog(text, session: session, isAgent: agents != nil)
                cache[url.path] = (modified, dedup(parsed.calls), parsed.prompts, session)
            }
            guard let file = cache[url.path] else { continue }
            for call in file.calls { sessions[call.id] = file.session }
            calls += file.calls
            prompts += file.prompts
        }
        return (dedup(calls).map { (sessions[$0.id] ?? "", $0) }, prompts)
    }
}
