import SwiftUI
import Charts
import TokenCore

/// La finestra unica: barra laterale e quattro pagine.
struct MainView: View {
    enum Page: String, CaseIterable {
        case overview, activity, impact, tips, settings
        var icon: String {
            switch self { case .overview: "house"; case .activity: "chart.bar"; case .impact: "cpu"; case .tips: "lightbulb"; case .settings: "gearshape" }
        }
    }
    @ObservedObject var model: Model
    @State private var range = 24

    var body: some View {
        HStack(spacing: 0) {
            Sidebar {
                HStack(spacing: 10) {
                    Logo(size: 34)
                    Text("VAIKIAN").font(.title3.weight(.bold))
                }
                .padding(.bottom, 14)
                ForEach(Page.allCases, id: \.self) { item in
                    SidebarItem(title: L("page.\(item.rawValue)"), icon: item.icon, selected: model.page == item) { model.page = item }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                header
                ScrollView {
                    switch model.page {
                    case .overview: overview
                    case .activity: activity
                    case .impact: ImpactView(model: model)
                    case .tips: advice
                    case .settings: SettingsView(model: model)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 30).padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 940, height: 580)
        .modifier(WindowChrome())
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("page.\(model.page.rawValue)")).font(.title.weight(.bold))
                Text(L("page.\(model.page.rawValue).text")).foregroundStyle(.secondary)
            }
            Spacer()
            if model.page == .overview {
                Picker(L("range.label"), selection: $range) {
                    Text(L("range.24")).tag(24)
                    Text(L("range.5")).tag(5)
                }
                .labelsHidden().fixedSize()
            }
            Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                .help(L("refresh")).accessibilityLabel(L("refresh")).keyboardShortcut("r")
        }
    }

    // MARK: panoramica

    private var overview: some View {
        VStack(spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
                ForEach(model.tools, id: \.tool) { toolCard($0) }
            }
            HStack(alignment: .top, spacing: 0) {
                paceColumn
                Divider()
                costColumn
                Divider()
                tipColumn
            }
            .fixedSize(horizontal: false, vertical: true)
            .modifier(Panel())
            chart.modifier(Panel())
        }
    }

    private func toolCard(_ usage: Usage) -> some View {
        let session = usage.limits?.session
        let limit = session ?? usage.limits?.week
        let publishes = usage.tool.publishesLimits
        let alive = publishes ? limit != nil : usage.calls > 0
        let big = publishes ? limit.map { "\($0.percent)%" } ?? "—"
            : usage.tokens.formatted(.number.notation(.compactName).locale(Lang.locale))
        let unit = publishes ? L(session == nil && limit != nil ? "card.of.week" : "card.of.session") : L("card.tokens")
        var note = L("reading")
        if usage.ready {
            if !publishes { note = L("tokens.today", "\(usage.calls)") }
            else if let limit { note = reset(limit) }
            else { note = L("nodata", usage.tool.short) }
        }
        var danger = false
        if case .endsAt(let date) = session == nil ? usage.week : usage.session, publishes {
            note = L(session == nil ? "forecast.ends.week" : "forecast.ends", when(date)); danger = true
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ToolBadge(tool: usage.tool)
                Text(usage.tool.name).font(.headline)
                if usage.tool.isBeta { BetaTag() }
                Spacer()
                Circle().fill(alive ? Theme.positive : Color.gray.opacity(0.5)).frame(width: 9, height: 9)
                    .accessibilityLabel(L(alive ? "card.live" : "card.idle"))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(big).font(.system(size: 30, weight: .bold)).monospacedDigit()
                Text(unit).foregroundStyle(.secondary)
            }
            Meter(share: Double(limit?.percent ?? 0) / 100, color: danger ? Theme.danger : level(limit?.percent), height: 10)
                .opacity(publishes ? 1 : 0)
            Label(note, systemImage: danger ? "exclamationmark.triangle.fill" : "clock")
                .font(.callout).foregroundStyle(danger ? Theme.danger : Theme.text).lineLimit(1)
            if session != nil, let week = usage.limits?.week {
                Text(L("card.week", "\(week.percent)")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(Panel())
        .accessibilityElement(children: .combine)
    }

    private func column(_ title: String, _ icon: String, _ color: Color, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label { Text(title).font(.callout.weight(.semibold)) } icon: { Image(systemName: icon).foregroundStyle(color) }
            content()
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var paceColumn: some View {
        column(L("stat.pace"), "waveform.path.ecg", Theme.accent) {
            Text(model.data.pace.map { (($0 - 1)).formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)).locale(Lang.locale)) } ?? "—")
                .font(.title2.weight(.bold)).foregroundStyle(Speed(model.data.pace).color)
            Text(L(model.data.pace == nil ? "pace.none" : "stat.pace.text")).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var costColumn: some View {
        column(L("stat.cost"), "square.stack.3d.up", Theme.text) {
            if let top = model.data.top.first {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(share(top).formatted(.percent.precision(.fractionLength(0)).locale(Lang.locale))).font(.title2.weight(.bold))
                    Text(L("stat.cost.unit")).font(.callout)
                }
                Text(L("stat.cost.time", clock(top.time))).font(.callout).foregroundStyle(.secondary)
            } else {
                Text(L("empty.requests")).font(.callout).foregroundStyle(.secondary)
            }
        }
        .help(model.data.top.first.map { prompt($0, limit: 400) } ?? "")
    }

    private var tipColumn: some View {
        let tip = model.data.tips.first ?? Tip("tip.ok")
        return Button { model.page = .tips } label: {
            column(L("stat.tip"), "lightbulb", Theme.highlight) {
                HStack {
                    Text(L(tip.key, tip.arg ?? "")).font(.callout).lineLimit(3).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var chart: some View {
        let hours = Array(model.data.hours.suffix(range))
        let now = model.updated ?? Date()
        return VStack(alignment: .leading, spacing: 8) {
            Text(L("chart.title")).font(.callout.weight(.semibold))
            Chart(Array(hours.enumerated()), id: \.offset) { index, weight in
                BarMark(x: .value(L("chart.hour"), now.addingTimeInterval(Double(index - hours.count + 1) * 3600), unit: .hour),
                        y: .value(L("chart.title"), weight))
                    .foregroundStyle(Theme.accent.gradient).cornerRadius(3)
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: range == 24 ? 4 : 1)) { value in
                    AxisGridLine()
                    AxisValueLabel { if let date = value.as(Date.self) { Text(clock(date)).fixedSize() } }
                }
            }
            .frame(height: 110)
        }
    }

    // MARK: attività e consigli

    private var activity: some View {
        VStack(spacing: 8) {
            if model.data.requests.isEmpty { Text(L("empty.requests")).foregroundStyle(.secondary).padding(.top, 40) }
            ForEach(Array(model.data.requests.enumerated()), id: \.offset) { _, request in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        if let tool = request.calls.first.flatMap({ Tool(rawValue: $0.source) }) { ToolBadge(tool: tool, size: 18) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(prompt(request)).lineLimit(1)
                            if let chat = model.data.chats[request.session] {
                                Text([chat.title, chat.folder.map { L("tip.folder", $0) }].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        Text(clock(request.time)).foregroundStyle(.secondary)
                        Text(share(request).formatted(.percent.precision(.fractionLength(0)))).bold().frame(width: 46, alignment: .trailing)
                    }
                    .monospacedDigit()
                    Meter(share: share(request), color: Theme.accent, height: 5)
                }
                .modifier(Panel())
                .help(prompt(request, limit: 400))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var advice: some View {
        VStack(spacing: 8) {
            ForEach(model.data.tips.isEmpty ? [Tip("tip.ok")] : model.data.tips, id: \.self) { tip in
                Label { TipText(tip: tip) }
                icon: { Image(systemName: tip.key == "tip.ok" ? "checkmark.circle" : "lightbulb").foregroundStyle(Theme.highlight) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(Panel())
            }
        }
    }

    private func share(_ request: Request) -> Double { request.weight / max(model.data.total, 1) }

    private func prompt(_ request: Request, limit: Int = 90) -> String {
        let text = cleanPrompt(request.text, limit: limit)
        return text.isEmpty ? L("attachment") : text
    }

    private func reset(_ limit: Limit) -> String {
        guard let date = limit.resetDate else { return limit.reset == "—" ? L("limit.expired") : L("limit.reset", limit.reset) }
        let left = Duration.seconds(max(0, date.timeIntervalSinceNow))
        return L("reset.in", left.formatted(.units(allowed: [.days, .hours, .minutes], width: .narrow, maximumUnitCount: 2).locale(Lang.locale)))
    }
}

/// Riquadro delle finestre.
struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(14)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.text.opacity(0.09)))
    }
}

struct Sidebar<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            content
            Spacer()
        }
        .padding(.horizontal, 12).padding(.top, 44)
        .frame(width: 200)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
    }
}

struct SidebarItem: View {
    let title: String
    let icon: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 20)
                Text(title)
                Spacer()
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(selected ? Theme.accent.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
