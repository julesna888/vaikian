import Foundation

public struct Limit {
    public let percent: Int
    public let reset: String
    public let resetDate: Date?
    public init(percent: Int, reset: String, resetDate: Date?) { self.percent = percent; self.reset = reset; self.resetDate = resetDate }
}

public struct Limits {
    public let session: Limit?
    public let week: Limit?
    public init(session: Limit?, week: Limit?) { self.session = session; self.week = week }
}

public func parseUsage(_ result: String, now: Date) -> Limits {
    func limit(_ label: String) -> Limit? {
        let pattern = "(?m)^\(NSRegularExpression.escapedPattern(for: label)): (\\d+)% used · (?:.*? · )?resets (.+)$"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: result, range: NSRange(result.startIndex..., in: result)),
              let p = Range(m.range(at: 1), in: result), let r = Range(m.range(at: 2), in: result),
              let percent = Int(result[p]) else { return nil }
        let reset = String(result[r])
        return Limit(percent: percent, reset: reset, resetDate: resetDate(reset, now: now))
    }
    let week = limit("Current week (all models)")
    // Senza una finestra aperta Claude omette la riga delle 5 ore: vale zero, e la card le mostra entrambe.
    // Se la riga c'è ma non si legge, il formato è cambiato: meglio non inventare.
    let idle = week != nil && !result.contains("Current session")
    return Limits(session: idle ? Limit(percent: 0, reset: "—", resetDate: nil) : limit("Current session"), week: week)
}

/// "Dec 3 at 6pm (Europe/Rome)": l'anno non c'è, si deduce da `now`.
private func resetDate(_ text: String, now: Date) -> Date? {
    let parts = text.components(separatedBy: " (")
    guard parts.count == 2, let zone = TimeZone(identifier: String(parts[1].dropLast())) else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = zone
    let year = calendar.component(.year, from: now)
    for candidate in [year, year + 1] {
        for format in ["MMM d yyyy 'at' h:mma", "MMM d yyyy 'at' ha"] {
            formatter.dateFormat = format
            let withYear = parts[0].replacingOccurrences(of: " at ", with: " \(candidate) at ")
            if let date = formatter.date(from: withYear), date > now.addingTimeInterval(-86_400) { return date }
        }
    }
    return nil
}

public enum Forecast: Equatable {
    case measuring          // letture troppo poche o troppo vicine
    case safe               // il limite non si raggiunge prima del reset
    case endsAt(Date)
}

public func forecast(_ readings: [(Date, Int)], resetDate: Date?) -> Forecast {
    guard let run = lastRun(readings), run.last.0.timeIntervalSince(run.first.0) >= 300 else { return .measuring }
    return eta(readings, resetDate: resetDate).map(Forecast.endsAt) ?? .safe
}

/// Prima e ultima lettura dopo l'ultimo calo (un calo significa che il limite è ripartito).
private func lastRun(_ readings: [(Date, Int)]) -> (first: (Date, Int), last: (Date, Int))? {
    var recent: [(Date, Int)] = []
    for reading in readings {
        if let last = recent.last, reading.1 < last.1 { recent = [] }
        recent.append(reading)
    }
    guard let first = recent.first, let last = recent.last else { return nil }
    return (first, last)
}

/// Quando si arriva al 100% con la pendenza tra prima e ultima lettura.
public func eta(_ readings: [(Date, Int)], resetDate: Date?) -> Date? {
    guard let run = lastRun(readings) else { return nil }
    let (first, last) = (run.first, run.last)
    let seconds = last.0.timeIntervalSince(first.0)
    guard seconds >= 300, last.1 > first.1 else { return nil }
    let date = last.0.addingTimeInterval(Double(100 - last.1) * seconds / Double(last.1 - first.1))
    if let resetDate, date > resetDate { return nil }
    return date
}

/// Esegue un comando; nil se non parte, fallisce o supera il tempo.
func runCommand(_ path: String, _ arguments: [String], environment: [String: String], timeout: TimeInterval) -> Data? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.environment = environment
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    let killer = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    killer.cancel()
    return process.terminationReason == .exit && process.terminationStatus == 0 ? data : nil
}

private func claudeFolders() -> [String] {
    let home = NSHomeDirectory()
    let nvm = "\(home)/.nvm/versions/node"
    let versions = ((try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? [])
        .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    return versions.map { "\(nvm)/\($0)/bin" } + ["\(home)/.local/bin", "\(home)/.claude/local", "\(home)/.npm-global/bin",
        "\(home)/.bun/bin", "\(home)/.volta/bin", "/usr/local/bin", "/opt/homebrew/bin"]
}

/// Ultima spiaggia: chiede alla shell dell'utente dove sta `claude`.
private func claudeFolderFromShell() -> String? {
    guard let data = runCommand("/bin/zsh", ["-lic", "command -v claude"], environment: ProcessInfo.processInfo.environment, timeout: 10),
          let path = String(data: data, encoding: .utf8)?.split(separator: "\n").last.map(String.init),
          FileManager.default.isExecutableFile(atPath: path) else { return nil }
    return (path as NSString).deletingLastPathComponent
}

public func fetchUsage() async -> Limits? {
    await Task.detached {
        guard let folder = claudeFolders().first(where: { FileManager.default.isExecutableFile(atPath: "\($0)/claude") })
                ?? claudeFolderFromShell()
        else { return nil }
        var environment = ProcessInfo.processInfo.environment
        // Chiavi ereditate dal terminale cambierebbero account.
        environment["ANTHROPIC_API_KEY"] = nil
        environment["CLAUDE_CODE_OAUTH_TOKEN"] = nil
        // Accesso separato opzionale; senza, usa l'account normale di `claude`.
        let own = "\(NSHomeDirectory())/.claude-widget"
        environment["CLAUDE_CONFIG_DIR"] = FileManager.default.fileExists(atPath: own) ? own : nil
        environment["PATH"] = "\(folder):/usr/bin:/bin"
        guard let data = runCommand("\(folder)/claude",
                             ["-p", "/usage", "--output-format", "json", "--no-session-persistence"],
                             environment: environment, timeout: 30),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let result = json["result"] as? String else { return nil }
        let limits = parseUsage(result, now: Date())
        return limits.session == nil && limits.week == nil ? nil : limits
    }.value
}
