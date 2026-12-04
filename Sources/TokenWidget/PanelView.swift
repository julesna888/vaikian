import SwiftUI
import ServiceManagement
import TokenCore

enum Screen { case main, settings }

struct PanelView: View {
    // Il colore dice solo quanto sei vicino al limite: verde, arancione, rosso. Il resto è neutro.
    @ObservedObject var model: Model
    @State var screen = Screen.main

    @AppStorage("barChoice") private var barChoice = BarChoice.session.rawValue
    @AppStorage(Lang.key) private var language = ""
    @AppStorage(Tool.key) private var tools = ""
    @AppStorage(Appearance.key) private var appearance = Appearance.system.rawValue
    @AppStorage("showRequests") private var showRequests = false
    @AppStorage("showTips") private var showTips = false
    @State private var open: Set<Tool> = []
    @State private var picked: Set<Tool> = Set(Tool.allCases.filter(\.isInstalled))
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    private let neutral = Color.primary.opacity(0.5)

    var body: some View {
        Group {
            if language.isEmpty { languageSetup }
            else if Tool.list(tools).isEmpty { toolSetup }
            else if screen == .settings { settings }
            else { main }
        }
        .padding(14)
        .frame(width: 340)
        .onChange(of: appearance) { _, _ in Appearance.apply() }
    }

    // MARK: primo avvio

    private var languageSetup: some View {
        VStack(spacing: 12) {
            Image(systemName: "globe").font(.largeTitle).foregroundStyle(.secondary)
            Text(L("choose.title")).font(.headline).multilineTextAlignment(.center)
            ForEach(Lang.all, id: \.code) { lang in
                Button { language = lang.code } label: { Text(lang.name).frame(maxWidth: .infinity) }
                    .controlSize(.large)
            }
        }
        .padding(6)
    }

    private var toolSetup: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("tools.title")).font(.title3.weight(.semibold))
            ForEach(Tool.allCases) { tool in
                toolRow(tool, isOn: Binding(get: { picked.contains(tool) },
                                            set: { if $0 { picked.insert(tool) } else { picked.remove(tool) } }))
            }
            Text(L("tools.note")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button { save(picked) } label: { Text(L("tools.continue")).frame(maxWidth: .infinity) }
                .controlSize(.large).buttonStyle(.borderedProminent)
                .disabled(picked.isEmpty)
        }
    }

    private func toolRow(_ tool: Tool, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tool.name).font(.callout.weight(.semibold))
                    Text(L(tool.isInstalled ? "tools.found" : "tools.missing")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .toggleStyle(.switch)
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    private func save(_ chosen: Set<Tool>) {
        tools = Tool.allCases.filter(chosen.contains).map(\.rawValue).joined(separator: ",")
        Task { await model.refresh() }
    }

    // MARK: schermata principale

    private var main: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.tools, id: \.tool) { card($0) }
            Label(paceSentence, systemImage: Speed(model.data.pace).icon)
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            Divider()
            fold(L("section.requests"), count: model.data.top.count, isOpen: $showRequests) { requestList }
            fold(L("section.tips"), count: model.data.tips.filter { $0.key != "tip.ok" }.count, isOpen: $showTips) {
                ForEach(model.data.tips, id: \.self) { tip in
                    Label(L(tip.key, tip.arg ?? ""), systemImage: tip.key == "tip.ok" ? "checkmark.circle" : "bolt")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            footer
        }
    }

    /// Una card per strumento: a colpo d'occhio la percentuale e se finisci; un clic apre gli altri limiti.
    private func card(_ usage: Usage) -> some View {
        let weekly = usage.limits?.session == nil
        let limit = usage.limits?.session ?? usage.limits?.week
        let forecast = weekly ? usage.week : usage.session
        var danger = false
        var sentence = L(usage.tool == .claude ? "nodata.claude" : "nodata.codex")
        if limit != nil {
            switch forecast {
            case .measuring: sentence = L("forecast.measuring")
            case .safe: sentence = L("forecast.safe")
            case .endsAt(let date): sentence = L(weekly ? "forecast.ends.week" : "forecast.ends", when(date)); danger = true
            }
        } else if !usage.ready {
            sentence = L("reading")
        }
        let tint = danger ? Color.red : level(limit?.percent)
        let isOpen = open.contains(usage.tool)
        return Button {
            if isOpen { open.remove(usage.tool) } else { open.insert(usage.tool) }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text(usage.tool.short).font(.headline)
                    if limit != nil { Text(L(weekly ? "short.week" : "short.session")).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Text(limit.map { "\($0.percent)%" } ?? "—").font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                bar(Double(limit?.percent ?? 0) / 100, tint, height: 8)
                Label(sentence, systemImage: danger ? "exclamationmark.triangle.fill" : "clock")
                    .font(.callout)
                    .foregroundStyle(danger ? Color.red : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if isOpen, let limits = usage.limits {
                    Divider()
                    if let l = limits.session { limitRow(L("limit.session"), l, usage.session) }
                    if let l = limits.week { limitRow(L("limit.week"), l, usage.week) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("a11y.card"))
    }

    private func level(_ percent: Int?) -> Color {
        guard let percent else { return .gray }
        return percent >= 90 ? .red : percent >= 70 ? .orange : .green
    }

    private func limitRow(_ name: String, _ limit: Limit, _ forecast: Forecast) -> some View {
        var note = limit.resetDate == nil && limit.reset == "—" ? L("limit.expired") : L("limit.reset", limit.resetDate.map(when) ?? limit.reset)
        var danger = false
        if case .endsAt(let date) = forecast { note += L("limit.ends", when(date)); danger = true }
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(name)
                Spacer()
                Text("\(limit.percent)%").bold().monospacedDigit()
            }
            .font(.callout)
            bar(Double(limit.percent) / 100, danger ? .red : neutral, height: 5)
            Text(note).font(.caption).foregroundStyle(danger ? Color.red : Color.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// Il ritmo in parole: confronto con il tuo consumo abituale.
    private var paceSentence: String {
        guard let pace = model.data.pace else { return L("pace.none") }
        switch Speed(pace) {
        case .calm: return L("pace.calm", times(pace))
        case .steady: return L("pace.steady", times(pace))
        default: return L("pace.fast", times(pace))
        }
    }

    // MARK: richieste

    @ViewBuilder private var requestList: some View {
        if model.data.top.isEmpty {
            Text(L("empty.requests")).font(.callout).foregroundStyle(.secondary)
        }
        ForEach(Array(model.data.top.enumerated()), id: \.offset) { _, request in
            let share = request.weight / max(model.data.total, 1)
            let text = cleanPrompt(request.text).nonEmpty ?? L("attachment")
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(text).lineLimit(1)
                    if model.tools.count > 1, request.calls.first?.isCodex == true {
                        Text("Codex").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(Int((share * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
                bar(share, neutral, height: 4)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L("a11y.request", text, "\(Int((share * 100).rounded()))"))
            .help(cleanPrompt(request.text, limit: 400).nonEmpty ?? L("attachment"))
        }
    }

    // MARK: impostazioni

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { screen = .main } label: { Label(L("menu.settings"), systemImage: "chevron.left").font(.headline) }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            section(L("settings.tools")) {
                ForEach(Tool.allCases) { tool in
                    let current = Set(Tool.list(tools))
                    toolRow(tool, isOn: Binding(get: { current.contains(tool) },
                                                set: { save($0 ? current.union([tool]) : current.subtracting([tool])) }))
                        .disabled(current == [tool]) // almeno uno deve restare acceso
                }
            }
            section(L("menu.bar")) {
                Picker(L("menu.bar"), selection: $barChoice) {
                    ForEach(BarChoice.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .labelsHidden()
            }
            section(L("menu.appearance")) {
                Picker(L("menu.appearance"), selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            section(L("menu.language")) {
                Picker(L("menu.language"), selection: $language) {
                    ForEach(Lang.all, id: \.code) { Text($0.name).tag($0.code) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            Toggle(L("menu.login"), isOn: Binding(get: { atLogin }, set: { atLogin = setLaunchAtLogin($0) }))
                .toggleStyle(.switch)
            Divider()
            Button(L("quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }

    // MARK: pezzi comuni

    private var footer: some View {
        HStack(spacing: 12) {
            Text(model.updated.map { L("updated", clock($0)) } ?? L("reading"))
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            iconButton("arrow.clockwise", L("refresh")) { Task { await model.refresh() } }
                .keyboardShortcut("r")
            iconButton("gearshape", L("menu.settings")) { screen = .settings }
                .keyboardShortcut(",")
        }
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 28, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.borderless)
            .help(label)
            .accessibilityLabel(label)
    }

    private func fold<Content: View>(_ title: String, count: Int, isOpen: Binding<Bool>, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { isOpen.wrappedValue.toggle() } label: {
                HStack {
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(isOpen.wrappedValue ? 90 : 0))
                    Text(title).font(.callout.weight(.semibold))
                    Spacer()
                    Text("\(count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                .padding(.vertical, 3).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen.wrappedValue { content() }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bar(_ share: Double, _ color: Color, height: CGFloat) -> some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color).frame(width: share > 0 ? max(height, area.size.width * min(share, 1)) : 0)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func when(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Lang.locale
        formatter.dateFormat = L(Calendar.current.isDateInToday(date) ? "date.today" : "date.other")
        return formatter.string(from: date)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
