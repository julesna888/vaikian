import Foundation
import TokenCore

/// Gli strumenti che VAIKIAN sa leggere. La scelta dell'utente sta in UserDefaults ("tools").
enum Tool: String, CaseIterable, Identifiable {
    case claude, codex, antigravity, gemini, qwen, opencode, copilot, amp
    static let key = "tools"
    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "OpenAI Codex"
        case .antigravity: "Google Antigravity"
        case .gemini: "Gemini CLI"
        case .qwen: "Qwen Code"
        case .opencode: "OpenCode"
        case .copilot: "GitHub Copilot CLI"
        case .amp: "Amp"
        }
    }
    var short: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .gemini: "Gemini"
        case .copilot: "Copilot"
        default: name
        }
    }
    /// Antigravity e Amp seguono i formati pubblici ma non sono ancora stati provati col programma vero.
    var isBeta: Bool { self == .antigravity || self == .amp }
    var publishesLimits: Bool { [.claude, .codex, .antigravity].contains(self) }

    var folder: URL {
        let environment = ProcessInfo.processInfo.environment
        func at(_ variable: String, _ fallback: String, _ sub: String = "") -> URL {
            URL(fileURLWithPath: (environment[variable] ?? NSHomeDirectory() + "/" + fallback) + sub)
        }
        switch self {
        case .claude: return at("", ".claude", "/projects")
        case .codex: return at("CODEX_HOME", ".codex", "/sessions")
        case .antigravity: return at("", ".gemini", "/antigravity")
        case .gemini: return at("GEMINI_DATA_DIR", ".gemini/tmp")
        case .qwen: return at("QWEN_DATA_DIR", ".qwen", "/projects")
        case .opencode: return at("OPENCODE_DATA_DIR", ".local/share/opencode")
        case .copilot: return at("COPILOT_HOME", ".copilot", "/session-state")
        case .amp: return at("AMP_DATA_DIR", ".local/share/amp", "/threads")
        }
    }

    static var antigravityBinary: String? {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin/agy", "/usr/local/bin/agy", "/opt/homebrew/bin/agy"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var isInstalled: Bool {
        self == .antigravity ? Tool.antigravityBinary != nil : FileManager.default.fileExists(atPath: folder.path)
    }

    /// Come si leggono le chat. Antigravity non ne ha di leggibili: solo la quota.
    func makeStore() -> Store? {
        func files(_ accept: @escaping (URL) -> Bool, _ parse: @escaping (Data, String) -> Parsed) -> Store {
            FileStore(root: folder, accept: accept) { url, _ in
                let name = url.lastPathComponent == "events.jsonl" ? url.deletingLastPathComponent().lastPathComponent : url.lastPathComponent
                return (try? Data(contentsOf: url)).map { parse($0, name) } ?? ([], [])
            }
        }
        switch self {
        case .claude: return LogStore(root: folder)
        case .codex: return LogStore(root: folder, isCodex: true)
        case .antigravity: return nil
        case .gemini: return files({ $0.path.contains("/chats/") && $0.pathExtension.hasPrefix("json") }, parseGemini)
        case .qwen: return files({ $0.path.contains("/chats/") && $0.pathExtension == "jsonl" }, parseQwen)
        case .copilot: return files({ $0.lastPathComponent == "events.jsonl" }, parseCopilot)
        case .amp: return files({ $0.pathExtension == "json" }, parseAmp)
        case .opencode:
            return FileStore(root: folder, accept: { $0.pathExtension == "db" || ($0.pathExtension == "json" && $0.path.contains("/storage/message/")) }) { url, since in
                if url.pathExtension == "db" { return readOpenCodeDatabase(url, since: since) }
                return (try? Data(contentsOf: url)).map { parseOpenCodeMessage($0, file: url.lastPathComponent) } ?? ([], [])
            }
        }
    }

    static func list(_ stored: String) -> [Tool] { allCases.filter { stored.split(separator: ",").map(String.init).contains($0.rawValue) } }
    static var enabled: [Tool] { list(UserDefaults.standard.string(forKey: key) ?? "") }
}
