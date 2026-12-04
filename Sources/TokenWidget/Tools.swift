import Foundation

/// Gli strumenti che VAIKIAN sa leggere. La scelta dell'utente sta in UserDefaults ("tools").
enum Tool: String, CaseIterable, Identifiable {
    case claude, codex
    static let key = "tools"
    var id: String { rawValue }
    var name: String { self == .claude ? "Claude Code" : "OpenAI Codex" }
    var short: String { self == .claude ? "Claude" : "Codex" }

    var folder: URL {
        let home = NSHomeDirectory()
        switch self {
        case .claude: return URL(fileURLWithPath: home + "/.claude/projects")
        case .codex: return URL(fileURLWithPath: (ProcessInfo.processInfo.environment["CODEX_HOME"] ?? home + "/.codex") + "/sessions")
        }
    }
    var isInstalled: Bool { FileManager.default.fileExists(atPath: folder.path) }

    static func list(_ stored: String) -> [Tool] { allCases.filter { stored.split(separator: ",").map(String.init).contains($0.rawValue) } }
    static var enabled: [Tool] { list(UserDefaults.standard.string(forKey: key) ?? "") }
}
