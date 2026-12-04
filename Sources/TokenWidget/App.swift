import SwiftUI
import ServiceManagement
import TokenCore

/// Limiti di uno strumento con le due previsioni.
struct Usage {
    let name: String
    let limits: Limits
    let session: Forecast
    let week: Forecast
}

struct Snapshot {
    var codex: Limits?
    var total: Double = 0
    var pace: Double?
    var hours: [Double] = []
    var top: [Request] = []
    var tips: [Tip] = []
}

actor Reader {
    private let claude = LogStore(root: URL(fileURLWithPath: NSHomeDirectory() + "/.claude/projects"))
    private let codex = LogStore(root: URL(fileURLWithPath:
        (ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex") + "/sessions"), isCodex: true)

    func snapshot(now: Date) -> Snapshot {
        let since = now.addingTimeInterval(-15 * 86_400)
        let a = claude.load(since: since), b = codex.load(since: since)
        let loaded = (calls: a.calls + b.calls, prompts: a.prompts + b.prompts)
        let calls = loaded.calls.map(\.call)
        let midnight = Calendar.current.startOfDay(for: now)
        let today = requests(calls: loaded.calls.filter { $0.call.time >= midnight }, prompts: loaded.prompts)
        return Snapshot(codex: codex.codexLimits(now: now), total: today.reduce(0) { $0 + $1.weight }, pace: TokenCore.pace(calls, now: now),
                        hours: hourly(calls, now: now, hours: 5), top: Array(today.prefix(5)), tips: TokenCore.tips(today))
    }
}

@MainActor final class Model: ObservableObject {
    @Published var data = Snapshot()
    @Published var limits: Limits?
    @Published var sessionForecast: Forecast = .measuring
    @Published var weekForecast: Forecast = .measuring
    @Published var updated: Date?
    private let reader = Reader()
    @Published var codexSessionForecast: Forecast = .measuring
    @Published var codexWeekForecast: Forecast = .measuring
    private var codexSessionReadings: [(Date, Int)] = []
    private var codexWeekReadings: [(Date, Int)] = []

    /// Gli strumenti con limiti noti. Il primo va in alto e nella barra.
    var tools: [Usage] {
        var list: [Usage] = []
        if let limits { list.append(Usage(name: "Claude", limits: limits, session: sessionForecast, week: weekForecast)) }
        if let codex = data.codex {
            list.append(Usage(name: "Codex", limits: codex, session: codexSessionForecast, week: codexWeekForecast))
        }
        return list
    }

    /// Dati finti per le immagini pubbliche: niente chat vere.
    func loadDemo() {
        let now = Date()
        let weights: [Double] = [420_000, 250_000, 120_000, 90_000, 40_000]
        let top = weights.enumerated().map { Request(text: L("demo.\($0.offset + 1)"), time: now, weight: $0.element, calls: []) }
        data = Snapshot(total: 920_000, pace: 1.3, hours: [3, 5, 2, 6, 4], top: top,
                        tips: [Tip("tip.long", top[0].text), Tip("tip.split")])
        data.codex = Limits(session: Limit(percent: 27, reset: "", resetDate: now.addingTimeInterval(3 * 3600)),
                            week: Limit(percent: 61, reset: "", resetDate: now.addingTimeInterval(4 * 86_400)))
        codexSessionForecast = .safe
        limits = Limits(session: Limit(percent: 42, reset: "", resetDate: now.addingTimeInterval(2 * 3600)),
                        week: Limit(percent: 18, reset: "", resetDate: now.addingTimeInterval(3 * 86_400)))
        sessionForecast = .safe
        updated = now
    }
    private var sessionReadings: [(Date, Int)] = []
    private var weekReadings: [(Date, Int)] = []

    func start() {
        every(60) { await $0.readChats() }
        every(300) { await $0.readLimits() }
    }

    private func every(_ seconds: Double, _ work: @escaping @MainActor (Model) async -> Void) {
        Task(priority: .utility) {
            while true {
                await work(self)
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    func readChats() async {
        data = await reader.snapshot(now: Date())
        codexSessionForecast = track(data.codex?.session, in: &codexSessionReadings)
        codexWeekForecast = track(data.codex?.week, in: &codexWeekReadings)
        updated = Date()
    }

    func readLimits() async {
        let new = await fetchUsage()
        limits = new
        sessionForecast = track(new?.session, in: &sessionReadings)
        weekForecast = track(new?.week, in: &weekReadings)
    }

    /// Tiene l'ultima ora di letture e stima la fine.
    private func track(_ limit: Limit?, in readings: inout [(Date, Int)]) -> Forecast {
        guard let limit else { return .measuring }
        let now = Date()
        readings = readings.filter { now.timeIntervalSince($0.0) <= 3600 } + [(now, limit.percent)]
        return forecast(readings, resetDate: limit.resetDate)
    }
}

enum Speed {
    case calm, steady, fast, unknown
    init(_ pace: Double?) {
        guard let pace else { self = .unknown; return }
        self = pace <= 1 ? .calm : pace <= 2 ? .steady : .fast
    }
    var icon: String {
        switch self {
        case .calm: "gauge.with.dots.needle.33percent"
        case .steady: "gauge.with.dots.needle.50percent"
        case .fast: "gauge.with.dots.needle.100percent"
        case .unknown: "gauge.with.dots.needle.0percent"
        }
    }
    var dot: String {
        switch self { case .calm: "🟢"; case .steady: "🟡"; case .fast: "🔴"; case .unknown: "⚪️" }
    }
    var color: Color {
        switch self { case .calm: .green; case .steady: .orange; case .fast: .red; case .unknown: .gray }
    }
}

func times(_ pace: Double?) -> String {
    pace.map { $0.formatted(.number.precision(.fractionLength(1)).locale(Lang.locale)) + "×" } ?? "—"
}

/// Registra o toglie l'app dagli elementi di login; restituisce lo stato reale.
func setLaunchAtLogin(_ on: Bool) -> Bool {
    do {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    } catch {
        NSLog("Avvio all'accesso non cambiato: \(error.localizedDescription)")
    }
    return SMAppService.mainApp.status == .enabled
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // niente icona nel Dock
        let args = CommandLine.arguments
        if args.contains("--login") {
            print(setLaunchAtLogin(true) ? "avvio all'accesso: attivo" : "avvio all'accesso: NON attivo (stato \(SMAppService.mainApp.status.rawValue))")
            exit(0)
        } else if let i = args.firstIndex(of: "--snapshot"), args.count > i + 1 {
            Task { await snapshot(model, to: args[i + 1]); NSApp.terminate(nil) }
        } else {
            Appearance.apply()
            model.start()
        }
    }
}

/// Salva il pannello come immagine, chiaro e scuro, per il controllo visivo.
@MainActor func snapshot(_ model: Model, to folder: String) async {
    let args = CommandLine.arguments
    var suffix = ""
    if let i = args.firstIndex(of: "--lang"), args.count > i + 1 {
        if args[i + 1] == "none" { UserDefaults.standard.removeObject(forKey: Lang.key); suffix = "-scelta" }
        else { UserDefaults.standard.set(args[i + 1], forKey: Lang.key); suffix = "-" + args[i + 1] }
    }
    if args.contains("--demo") {
        model.loadDemo()
    } else {
        await model.readChats()
        await model.readLimits()
    }
    for (name, appearance) in [("chiaro", NSAppearance.Name.aqua), ("scuro", .darkAqua)] {
        let view = NSHostingView(rootView: PanelView(model: model).background(Color(nsColor: .windowBackgroundColor)))
        view.appearance = NSAppearance(named: appearance)
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = view.appearance
        window.contentView = view
        try? await Task.sleep(for: .seconds(1))
        guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: "\(folder)/pannello-\(name)\(suffix).png"))
    }
}

/// Piccolo indicatore a semicerchio disegnato a mano: più pieno = più veloce.
func gaugeImage(_ level: Double?, color: NSColor) -> NSImage {
    let size = NSSize(width: 20, height: 14)
    let image = NSImage(size: size, flipped: false) { _ in
        let center = NSPoint(x: 10, y: 2)
        func arc(_ from: CGFloat, _ to: CGFloat, _ c: NSColor) {
            let path = NSBezierPath()
            path.appendArc(withCenter: center, radius: 8, startAngle: from, endAngle: to, clockwise: true)
            path.lineWidth = 3; path.lineCapStyle = .round
            c.setStroke(); path.stroke()
        }
        arc(180, 0, NSColor.labelColor.withAlphaComponent(0.25))
        let level = min(max(level ?? 0, 0.04), 1)
        arc(180, 180 - 180 * CGFloat(level), color)
        return true
    }
    image.isTemplate = false
    return image
}

/// Aspetto dell'app: segue il Mac, oppure sempre chiaro o sempre scuro.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { L("appearance.\(rawValue)") }
    static let key = "appearance"
    static func apply() {
        switch UserDefaults.standard.string(forKey: key).flatMap(Appearance.init) ?? .system {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Cosa si vede nella barra del Mac; la scelta si ricorda da sola.
enum BarChoice: String, CaseIterable, Identifiable {
    case session, week, pace, iconOnly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .session: L("bar.session")
        case .week: L("bar.week")
        case .pace: L("bar.pace")
        case .iconOnly: L("bar.icon")
        }
    }
}

struct BarLabel: View {
    @ObservedObject var model: Model
    @AppStorage("barChoice") private var choice = BarChoice.session.rawValue
    @AppStorage(Lang.key) private var language = ""

    var body: some View {
        let kind = BarChoice(rawValue: choice) ?? .session
        var color = Speed(model.data.pace).color
        let main = model.tools.first
        if case .endsAt = main?.session { color = .red }
        let limit = kind == .week ? main?.limits.week : (main?.limits.session ?? main?.limits.week)
        let level: Double? = kind == .pace ? model.data.pace.map { $0 / 3 } : limit.map { Double($0.percent) / 100 }
        let text: String? = switch language.isEmpty ? .iconOnly : kind {
        case .iconOnly: nil
        case .pace: times(model.data.pace)
        default: limit.map { "\($0.percent)%" } ?? "—"
        }
        return HStack(spacing: 4) {
            Image(nsImage: gaugeImage(level, color: NSColor(color)))
            if let text { Text(text).monospacedDigit() }
        }
    }
}

@main struct VaikianApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: delegate.model)
        } label: {
            BarLabel(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}
