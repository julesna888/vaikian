import SwiftUI
import ServiceManagement
import TokenCore

/// Quello che serve per disegnare la card di uno strumento acceso.
struct Usage {
    let tool: Tool
    let limits: Limits?
    let session: Forecast
    let week: Forecast
    let ready: Bool
    let tokens: Int
    let calls: Int
}

struct Snapshot {
    var codex: Limits?
    var today: [Tool: (tokens: Int, calls: Int)] = [:]
    var total: Double = 0
    var pace: Double?
    var hours: [Double] = []
    var requests: [Request] = []
    var top: [Request] { Array(requests.prefix(5)) }
    var tips: [Tip] = []
    var chats: [String: Chat] = [:]
}

actor Reader {
    private var stores: [Tool: Store] = [:]

    /// Legge solo gli strumenti accesi.
    func snapshot(now: Date, tools: [Tool]) -> Snapshot {
        let since = now.addingTimeInterval(-15 * 86_400)
        let midnight = Calendar.current.startOfDay(for: now)
        var all: [(session: String, call: Call)] = []
        var prompts: [Prompt] = []
        var result = Snapshot()
        for tool in tools {
            guard let store = stores[tool] ?? tool.makeStore() else { continue }
            stores[tool] = store
            let loaded = store.load(since: since)
            all += loaded.calls
            result.chats.merge((store as? LogStore)?.chats ?? [:]) { $1 }
            prompts += loaded.prompts
            let mine = loaded.calls.map(\.call).filter { $0.time >= midnight }
            result.today[tool] = (mine.reduce(0) { $0 + $1.input + $1.output + $1.cacheWrite + $1.cacheRead }, mine.count)
            if tool == .codex { result.codex = (store as? LogStore)?.codexLimits(now: now) }
        }
        let calls = all.map(\.call)
        let today = requests(calls: all.filter { $0.call.time >= midnight }, prompts: prompts)
        result.total = today.reduce(0) { $0 + $1.weight }
        result.pace = TokenCore.pace(calls, now: now)
        result.hours = hourly(calls, now: now, hours: 24)
        result.requests = Array(today.prefix(50))
        result.tips = TokenCore.tips(today, chats: result.chats)
        return result
    }
}

@MainActor final class Model: ObservableObject {
    @Published var data = Snapshot()
    @Published var page = MainView.Page.overview
    @Published var impact: [AgentLoad]?
    @Published var limits: [Tool: Limits] = [:]
    @Published var forecasts: [Tool: (session: Forecast, week: Forecast)] = [:]
    @Published var updated: Date?
    @Published private var fetched: Set<Tool> = []
    private let reader = Reader()
    private var readings: [String: [(Date, Int)]] = [:]

    /// Gli strumenti scelti dall'utente, in ordine.
    var tools: [Usage] {
        Tool.enabled.map { tool in
            Usage(tool: tool, limits: limits[tool], session: forecasts[tool]?.session ?? .measuring,
                  week: forecasts[tool]?.week ?? .measuring,
                  ready: tool == .claude || tool == .antigravity ? fetched.contains(tool) : updated != nil,
                  tokens: data.today[tool]?.tokens ?? 0, calls: data.today[tool]?.calls ?? 0)
        }
    }

    func refresh() async {
        await readChats()
        await readLimits()
    }

    /// Dati finti per le immagini pubbliche: niente chat vere.
    func loadDemo() {
        let now = Date()
        let weights: [Double] = [420_000, 250_000, 120_000, 90_000, 40_000]
        let top = weights.enumerated().map { Request(text: L("demo.\($0.offset + 1)"), time: now, weight: $0.element, calls: []) }
        var long = Tip("tip.long", L("demo.title"))
        long.folder = L("demo.folder.1"); long.last = top[0].text; long.time = now
        data = Snapshot(total: 920_000, pace: 1.34, hours: [1, 1, 0, 0, 0, 0, 1, 2, 3, 5, 8, 8, 6, 5, 7, 11, 16, 13, 9, 7, 4, 3, 2, 3], requests: top,
                        tips: [long, Tip("tip.split")])
        for tool in Tool.allCases { data.today[tool] = (1_240_000, 38) }
        func demo(_ session: Int, _ week: Int) -> Limits {
            Limits(session: Limit(percent: session, reset: "", resetDate: now.addingTimeInterval(2 * 3600)),
                   week: Limit(percent: week, reset: "", resetDate: now.addingTimeInterval(3 * 86_400)))
        }
        limits = [.claude: demo(42, 18), .codex: demo(78, 61), .antigravity: demo(93, 40)]
        forecasts = [.claude: (.safe, .safe), .codex: (.safe, .safe), .antigravity: (.endsAt(now.addingTimeInterval(1800)), .safe)]
        fetched = Set(Tool.allCases)
        impact = [AgentLoad(id: 1, tool: "claude", cpu: 18, memory: 1_100_000_000, processes: 6, folder: L("demo.folder.1")),
                  AgentLoad(id: 2, tool: "codex", cpu: 4, memory: 420_000_000, processes: 2, folder: L("demo.folder.2"))]
        updated = now
    }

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
        data = await reader.snapshot(now: Date(), tools: Tool.enabled)
        if Tool.enabled.contains(.codex) { update(.codex, data.codex) }
        updated = Date()
    }

    /// I limiti che si chiedono a un comando: Claude e Antigravity.
    func readLimits() async {
        if Tool.enabled.contains(.claude) { update(.claude, await fetchUsage()); fetched.insert(.claude) }
        if Tool.enabled.contains(.antigravity), let binary = Tool.antigravityBinary {
            update(.antigravity, await fetchAntigravityUsage(binary: binary))
            fetched.insert(.antigravity)
        }
    }

    private func update(_ tool: Tool, _ new: Limits?) {
        limits[tool] = new
        forecasts[tool] = (track(new?.session, key: tool.rawValue + "-s"), track(new?.week, key: tool.rawValue + "-w"))
    }

    /// Tiene l'ultima ora di letture e stima la fine.
    private func track(_ limit: Limit?, key: String) -> Forecast {
        guard let limit else { return .measuring }
        let now = Date()
        let kept = (readings[key] ?? []).filter { now.timeIntervalSince($0.0) <= 3600 } + [(now, limit.percent)]
        readings[key] = kept
        return forecast(kept, resetDate: limit.resetDate)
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
    var color: Color {
        switch self { case .calm: Theme.accent; case .steady: Theme.warning; case .fast: Theme.danger; case .unknown: .gray }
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
        NSApp.setActivationPolicy(.accessory) // niente icona nel Dock finché non apri una finestra
        Windows.shared.model = model
        let args = CommandLine.arguments
        if args.contains("--login") {
            print(setLaunchAtLogin(true) ? "avvio all'accesso: attivo" : "avvio all'accesso: NON attivo (stato \(SMAppService.mainApp.status.rawValue))")
            exit(0)
        } else if let i = args.firstIndex(of: "--snapshot"), args.count > i + 1 {
            Task { await snapshot(model, to: args[i + 1]); NSApp.terminate(nil) }
        } else {
            Appearance.apply()
            model.start()
            if Tool.enabled.isEmpty { Windows.shared.show(.welcome) }
        }
    }

    /// Doppio clic sull'app già aperta: mostra la finestra.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Windows.shared.show(.main)
        return false
    }
}

/// Salva pannello e finestre come immagini, chiaro e scuro, per il controllo visivo.
@MainActor func snapshot(_ model: Model, to folder: String) async {
    if CommandLine.arguments.contains("--demo") {
        model.loadDemo()
    } else {
        await model.readChats()
        await model.readLimits()
    }
    var screens: [(String, AnyView)] = [
        ("pannello", AnyView(PanelView(model: model))),
        ("barra", AnyView(BarLabel(model: model).fixedSize().padding(8))),
        ("benvenuto", AnyView(WelcomeView(model: model))),
        ("configura", AnyView(WelcomeView(model: model, configuring: true))),
    ]
    screens += MainView.Page.allCases.map { page in ("finestra-\(page.rawValue)", AnyView(MainView(model: model))) }
    screens.append(("impostazioni", AnyView(SettingsView(model: model).padding(20).frame(width: 700).modifier(WindowChrome()))))
    for (name, screen) in screens {
        model.page = MainView.Page(rawValue: String(name.dropFirst("finestra-".count))) ?? .overview
        for (theme, appearance) in [("chiaro", NSAppearance.Name.aqua), ("scuro", .darkAqua)] {
            let view = NSHostingView(rootView: screen)
            view.appearance = NSAppearance(named: appearance)
            view.frame = NSRect(origin: .zero, size: view.fittingSize)
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = view.appearance
            window.contentView = view
            try? await Task.sleep(for: .milliseconds(500))
            guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: "\(folder)/\(name)-\(theme)-\(Lang.current).png"))
        }
    }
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
    case both, session, week, pace, iconOnly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .both: L("bar.both")
        case .session: L("bar.session")
        case .week: L("bar.week")
        case .pace: L("bar.pace")
        case .iconOnly: L("bar.icon")
        }
    }
}

struct BarLabel: View {
    @ObservedObject var model: Model
    @AppStorage("barChoice") private var choice = BarChoice.both.rawValue

    var body: some View {
        let kind = BarChoice(rawValue: choice) ?? .both
        func shown(_ usage: Usage) -> [Limit] {
            let session = usage.limits?.session, week = usage.limits?.week
            switch kind {
            case .both: return [session, week].compactMap { $0 }
            case .week: return [week].compactMap { $0 }
            default: return [session ?? week].compactMap { $0 }
            }
        }
        // Con due percentuali, colore e scelta dello strumento seguono la più alta.
        func pick(_ usage: Usage) -> Limit? { shown(usage).max { $0.percent < $1.percent } }
        // Nella barra va lo strumento più vicino al suo limite.
        let main = model.tools.max { (pick($0)?.percent ?? -1) < (pick($1)?.percent ?? -1) }
        let limit = main.flatMap(pick)
        var color = kind == .pace ? Speed(model.data.pace).color : level(limit?.percent)
        if case .endsAt = main?.session { color = Theme.danger }
        if kind == .both, case .endsAt = main?.week { color = Theme.danger }
        let percents = main.map(shown)?.map { "\($0.percent)%" }.joined(separator: " · ") ?? ""
        let text: String? = switch Tool.enabled.isEmpty ? .iconOnly : kind {
        case .iconOnly: nil
        case .pace: times(model.data.pace)
        default: limit == nil ? "—" : percents
        }
        return HStack(spacing: 4) {
            Image(nsImage: markImage(star: limit == nil && kind != .pace ? NSColor(Theme.accent) : NSColor(color)))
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
