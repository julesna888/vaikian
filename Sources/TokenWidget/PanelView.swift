import SwiftUI
import TokenCore

struct PanelView: View {
    // Il colore dice solo quanto sei vicino al limite: verde, arancione, rosso. Il resto è neutro.
    @ObservedObject var model: Model
    @AppStorage(Tool.key) private var tools = ""
    @AppStorage(Appearance.key) private var appearance = Appearance.system.rawValue
    @AppStorage("showRequests") private var showRequests = false
    @AppStorage("showTips") private var showTips = false
    @State private var open: Set<Tool> = []
    private let neutral = Theme.accent.opacity(0.75)

    var body: some View {
        Group {
            if Tool.list(tools).isEmpty { start }
            else { main }
        }
        .padding(14)
        .frame(width: 340)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .background(Theme.background)
        .onChange(of: appearance) { _, _ in Appearance.apply() }
    }

    private var start: some View {
        VStack(spacing: 10) {
            Logo(size: 56)
            Text(L("welcome.text")).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button(L("welcome.start")) { Windows.shared.show(.welcome) }.buttonStyle(PrimaryButton())
        }
        .padding(6)
    }

    // MARK: schermata principale

    private var main: some View {
        VStack(alignment: .leading, spacing: 10) {
            // con tanti strumenti le card scorrono, così il fondo del pannello resta sullo schermo
            if model.tools.count > 5 {
                ScrollView { VStack(spacing: 10) { ForEach(model.tools, id: \.tool) { card($0) } } }.frame(height: 460)
            } else {
                ForEach(model.tools, id: \.tool) { card($0) }
            }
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
            HStack {
                Button(L("open.app")) { Windows.shared.show(.main) }.keyboardShortcut("o")
                Spacer()
                Button(L("quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(.plain).font(.callout.weight(.semibold))
            footer
        }
    }

    /// Una card per strumento: a colpo d'occhio la percentuale e se finisci; un clic apre gli altri limiti.
    @ViewBuilder private func card(_ usage: Usage) -> some View {
        if usage.tool.publishesLimits { limitCard(usage) } else { tokenCard(usage) }
    }

    /// Strumenti senza limiti pubblicati: si vede quanto hai usato oggi.
    private func tokenCard(_ usage: Usage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                title(usage.tool)
                Spacer()
                Text(usage.tokens.formatted(.number.notation(.compactName).locale(Lang.locale)))
                    .font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
            }
            Text(usage.ready ? L("tokens.today", "\(usage.calls)") : L("reading")).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(CardStyle(tint: Theme.accent))
        .accessibilityElement(children: .combine)
    }

    private func title(_ tool: Tool) -> some View {
        HStack(spacing: 6) {
            Text(tool.short).font(.headline)
            if tool.isBeta { BetaTag() }
        }
    }

    private func limitCard(_ usage: Usage) -> some View {
        let weekly = usage.limits?.session == nil
        let limit = usage.limits?.session ?? usage.limits?.week
        let forecast = weekly ? usage.week : usage.session
        var danger = false
        var sentence = L("nodata", usage.tool.short)
        if limit != nil {
            switch forecast {
            case .measuring: sentence = L("forecast.measuring")
            case .safe: sentence = L("forecast.safe")
            case .endsAt(let date): sentence = L(weekly ? "forecast.ends.week" : "forecast.ends", when(date)); danger = true
            }
        } else if !usage.ready {
            sentence = L("reading")
        }
        let tint = danger ? Theme.danger : level(limit?.percent)
        let isOpen = open.contains(usage.tool)
        return Button {
            if isOpen { open.remove(usage.tool) } else { open.insert(usage.tool) }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    title(usage.tool)
                    if limit != nil { Text(L(weekly ? "short.week" : "short.session")).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Text(limit.map { "\($0.percent)%" } ?? "—").font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                Meter(share: Double(limit?.percent ?? 0) / 100, color: tint)
                Label(sentence, systemImage: danger ? "exclamationmark.triangle.fill" : "clock")
                    .font(.callout)
                    .foregroundStyle(danger ? Theme.danger : Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if isOpen, let limits = usage.limits {
                    Divider()
                    if let l = limits.session { limitRow(L("limit.session"), l, usage.session) }
                    if let l = limits.week { limitRow(L("limit.week"), l, usage.week) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(CardStyle(tint: tint))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("a11y.card"))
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
            Meter(share: Double(limit.percent) / 100, color: danger ? Theme.danger : neutral, height: 5)
            Text(note).font(.caption).foregroundStyle(danger ? Theme.danger : Color.secondary)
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
                    if model.tools.count > 1, let tool = request.calls.first.flatMap({ Tool(rawValue: $0.source) }) {
                        Text(tool.short).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(Int((share * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
                Meter(share: share, color: neutral, height: 4)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L("a11y.request", text, "\(Int((share * 100).rounded()))"))
            .help(cleanPrompt(request.text, limit: 400).nonEmpty ?? L("attachment"))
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
            iconButton("gearshape", L("menu.settings")) { Windows.shared.show(.main, page: .settings) }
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
}

func clock(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: date)
}

func when(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Lang.locale
    formatter.dateFormat = L(Calendar.current.isDateInToday(date) ? "date.today" : "date.other")
    return formatter.string(from: date)
}

/// Fondo comune delle card: colore pieno e un filo del colore di stato.
private struct CardStyle: ViewModifier {
    let tint: Color
    func body(content: Content) -> some View {
        content.padding(12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tint.opacity(0.35)))
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
