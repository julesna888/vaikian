import SwiftUI
import ServiceManagement
import TokenCore

struct PanelView: View {
    // Un solo significato per colore: stato del ritmo (intestazione) e pericolo; il resto è neutro.
    @ObservedObject var model: Model

    @AppStorage("barChoice") private var barChoice = BarChoice.session.rawValue
    @AppStorage(Lang.key) private var language = ""
    @AppStorage(Appearance.key) private var appearance = Appearance.system.rawValue
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    private let neutral = Color.primary.opacity(0.5)

    var body: some View {
        if language.isEmpty { chooser } else { panel }
    }

    /// Primo avvio: si sceglie la lingua prima di tutto il resto.
    private var chooser: some View {
        VStack(spacing: 12) {
            Image(systemName: "globe").font(.largeTitle).foregroundStyle(.secondary)
            Text(L("choose.title")).font(.headline).multilineTextAlignment(.center)
            ForEach(Lang.all, id: \.code) { lang in
                Button { language = lang.code } label: { Text(lang.name).frame(maxWidth: .infinity) }
                    .controlSize(.large)
            }
        }
        .padding(20)
        .frame(width: 340)
    }

    private func tipText(_ tip: Tip) -> String { L(tip.key, tip.arg ?? "") }

    @ViewBuilder private var panel: some View {
        let speed = Speed(model.data.pace)
        VStack(alignment: .leading, spacing: 14) {
            header(speed)
            limitSections
            section(L("section.requests")) { requestList }
            section(L("section.tips")) {
                ForEach(model.data.tips, id: \.self) { tip in
                    Label(tipText(tip), systemImage: tip.key == "tip.ok" ? "checkmark.circle" : "bolt")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            footer
        }
        .padding(14)
        .frame(width: 340)
        .onChange(of: appearance) { _, _ in Appearance.apply() }
    }

    // MARK: intestazione

    /// La risposta che conta: finisco il limite, e quando?
    private var answer: (text: String, danger: Bool) {
        guard let main = model.tools.first else { return (L("limit.unavailable"), false) }
        let weekly = main.limits.session == nil
        switch weekly ? main.week : main.session {
        case .measuring: return (L("forecast.measuring"), false)
        case .safe: return (L("forecast.safe"), false)
        case .endsAt(let date): return (L(weekly ? "forecast.ends.week" : "forecast.ends", when(date)), true)
        }
    }

    private func header(_ speed: Speed) -> some View {
        let answer = answer
        let tint = answer.danger ? Color.red : speed.color
        let main = model.tools.first
        let used = (main?.limits.session ?? main?.limits.week)?.percent
        let label = L(main?.limits.session == nil ? "used.week" : "used.label")
        return VStack(alignment: .leading, spacing: 8) {
            if let used {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(used)%").font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("\(main?.name ?? "") · \(label)").font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                bar(Double(used) / 100, tint, height: 8)
            }
            Label(answer.text, systemImage: answer.danger ? "exclamationmark.triangle.fill" : "clock")
                .font(.callout.weight(.semibold))
                .foregroundStyle(answer.danger ? Color.red : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            Label(paceSentence(speed), systemImage: speed.icon)
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    /// Il ritmo in parole: confronto con il tuo consumo abituale.
    private func paceSentence(_ speed: Speed) -> String {
        guard let pace = model.data.pace else { return L("pace.none") }
        switch speed {
        case .calm: return L("pace.calm", times(pace))
        case .steady: return L("pace.steady", times(pace))
        default: return L("pace.fast", times(pace))
        }
    }

    // MARK: limiti

    /// Sotto l'intestazione: la settimana del primo strumento, poi tutti i limiti degli altri.
    @ViewBuilder private var limitSections: some View {
        if model.tools.isEmpty {
            Text(L("limits.error")).font(.callout).foregroundStyle(.secondary)
        }
        ForEach(Array(model.tools.enumerated()), id: \.element.name) { index, tool in
            let showSession = index > 0 && tool.limits.session != nil
            let showWeek = tool.limits.week != nil && (index > 0 || tool.limits.session != nil)
            if showSession || showWeek {
                section(tool.name) {
                    if showSession, let l = tool.limits.session { limitRow(L("limit.session"), l, tool.session) }
                    if showWeek, let l = tool.limits.week { limitRow(L("limit.week"), l, tool.week) }
                }
            }
        }
    }

    private func limitRow(_ name: String, _ limit: Limit, _ forecast: Forecast) -> some View {
        var note = L("limit.reset", limit.resetDate.map(when) ?? limit.reset)
        var danger = false
        if case .endsAt(let date) = forecast { note += L("limit.ends", when(date)); danger = true }
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(name)
                Spacer()
                Text("\(limit.percent)%").bold().monospacedDigit()
            }
            .font(.callout)
            bar(Double(limit.percent) / 100, danger ? .red : neutral, height: 6)
            Text(note).font(.caption).foregroundStyle(danger ? Color.red : Color.secondary)
        }
        .accessibilityElement(children: .combine)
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
                    if request.calls.first?.isCodex == true { Text("Codex").font(.caption2).foregroundStyle(.secondary) }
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

    // MARK: pezzi comuni

    private var footer: some View {
        HStack {
            Text(model.updated.map { L("updated", clock($0)) } ?? L("reading"))
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Menu {
                Picker(L("menu.bar"), selection: $barChoice) {
                    ForEach(BarChoice.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
                Picker(L("menu.appearance"), selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
                Toggle(L("menu.login"), isOn: Binding(get: { atLogin }, set: { atLogin = setLaunchAtLogin($0) }))
                Picker(L("menu.language"), selection: $language) {
                    ForEach(Lang.all, id: \.code) { Text($0.name).tag($0.code) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "gearshape")
            }
            .help(L("menu.settings"))
            .accessibilityLabel(L("menu.settings"))
            .menuStyle(.button).fixedSize()
            Button(L("refresh")) { Task { await model.readChats(); await model.readLimits() } }
                .keyboardShortcut("r")
            Button(L("quit")) { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .controlSize(.small)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bar(_ share: Double, _ color: Color, height: CGFloat) -> some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color).frame(width: max(height, area.size.width * min(share, 1)))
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
