import Foundation

/// Una sessione di un assistente in esecuzione, sommata a tutto quello che ha avviato (server, hook, comandi).
public struct AgentLoad: Identifiable, Equatable {
    public let id: Int32
    public let tool: String
    /// Quota di tutto il processore del Mac, 0…100.
    public let cpu: Double
    public let memory: Int
    public let processes: Int
    public var folder: String
    public init(id: Int32, tool: String, cpu: Double, memory: Int, processes: Int, folder: String = "") {
        self.id = id; self.tool = tool; self.cpu = cpu; self.memory = memory; self.processes = processes; self.folder = folder
    }
}

private let assistants = ["claude": "claude", "claude.exe": "claude", "codex": "codex", "agy": "antigravity",
                          "gemini": "gemini", "qwen": "qwen", "opencode": "opencode", "opencode.exe": "opencode", "copilot": "copilot", "amp": "amp"]

/// Legge l'uscita di `ps -axo pid=,ppid=,pcpu=,rss=,command=`.
public func parseProcesses(_ text: String, cores: Int) -> [AgentLoad] {
    var rows: [Int32: (parent: Int32, cpu: Double, memory: Int, tool: String?)] = [:]
    for line in text.split(separator: "\n") {
        let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
        guard f.count == 5, let pid = Int32(f[0]), let parent = Int32(f[1]), let cpu = Double(f[2]), let kb = Int(f[3]) else { continue }
        let command = String(f[4])
        // il programma è la parte prima della prima opzione; i percorsi possono avere spazi
        let program = command.components(separatedBy: " -").first ?? command
        var tool = assistants[(program as NSString).lastPathComponent]
        // fuori dal conto: il ponte per Chrome e le domande sui limiti fatte da VAIKIAN
        if command.contains("--chrome-native-host") || command.contains("/usage") { tool = nil }
        rows[pid] = (parent, cpu, kb * 1024, tool)
    }
    var children: [Int32: [Int32]] = [:]
    for (pid, row) in rows { children[row.parent, default: []].append(pid) }
    func hasAssistantAbove(_ pid: Int32) -> Bool {
        var seen: Set<Int32> = [pid]
        var next = rows[pid]?.parent
        while let p = next, let row = rows[p], seen.insert(p).inserted {
            if row.tool != nil { return true }
            next = row.parent
        }
        return false
    }
    return rows.compactMap { pid, row -> AgentLoad? in
        guard let tool = row.tool, !hasAssistantAbove(pid) else { return nil }
        var queue = [pid], seen: Set<Int32> = []
        var cpu = 0.0, memory = 0
        while let p = queue.popLast() {
            guard seen.insert(p).inserted, let r = rows[p] else { continue }
            cpu += r.cpu; memory += r.memory
            queue += children[p] ?? []
        }
        return AgentLoad(id: pid, tool: tool, cpu: min(cpu / Double(max(cores, 1)), 100), memory: memory, processes: seen.count)
    }
    .sorted { ($0.cpu, $0.memory) > ($1.cpu, $1.memory) }
}

/// Misura adesso: quali assistenti girano, quanto pesano e in quale cartella lavorano.
public func readImpact() -> [AgentLoad] {
    let environment = ["LANG": "C", "LC_ALL": "C"]
    guard let ps = runCommand("/bin/ps", ["-axo", "pid=,ppid=,pcpu=,rss=,command="], environment: environment, timeout: 5) else { return [] }
    var loads = parseProcesses(String(decoding: ps, as: UTF8.self), cores: ProcessInfo.processInfo.activeProcessorCount)
    guard !loads.isEmpty,
          let lsof = runCommand("/usr/sbin/lsof", ["-a", "-d", "cwd", "-Fpn", "-p", loads.map { String($0.id) }.joined(separator: ",")],
                                environment: ["LANG": "en_US.UTF-8"], timeout: 5) else { return loads }
    var pid: Int32 = 0
    for line in String(decoding: lsof, as: UTF8.self).split(separator: "\n") {
        if line.hasPrefix("p") { pid = Int32(line.dropFirst()) ?? 0 }
        if line.hasPrefix("n"), let i = loads.firstIndex(where: { $0.id == pid }) { loads[i].folder = (String(line.dropFirst()) as NSString).lastPathComponent }
    }
    return loads
}
