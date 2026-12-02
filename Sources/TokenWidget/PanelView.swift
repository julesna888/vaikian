import SwiftUI
import TokenCore

struct PanelView: View {
    // Un solo significato per colore: stato del ritmo (intestazione) e pericolo; il resto è neutro.
    @ObservedObject var model: Model

    @AppStorage("barChoice") private var barChoice = BarChoice.session.rawValue
    private let neutral = Color.primary.opacity(0.5)

    var body: some View {
        let speed = Speed(model.data.pace)
        VStack(alignment: .leading, spacing: 14) {
            header(speed)
            section("Settimana") { limits }
            section("Richieste di oggi") { requestList }
            section("Fai subito") {
                ForEach(model.data.tips, id: \.self) { tip in
                    Label(tip, systemImage: tip == "Tutto ok" ? "checkmark.circle" : "bolt")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            footer
        }
        .padding(14)
        .frame(width: 340)
    }

    // MARK: intestazione

    /// La risposta che conta: finisco il limite, e quando?
    private var answer: (text: String, danger: Bool) {
        guard model.limits?.session != nil else {
            return ("Limite non disponibile: serve Claude Code installato e con accesso (vedi README)", false)
        }
        switch model.sessionForecast {
        case .measuring: return ("Sto misurando le 5 ore…", false)
        case .safe: return ("Al ritmo attuale arrivi al reset senza problemi", false)
        case .endsAt(let date): return ("A questo ritmo le 5 ore finiscono \(when(date))", true)
        }
    }

    private func header(_ speed: Speed) -> some View {
        let answer = answer
        let tint = answer.danger ? Color.red : speed.color
        let used = model.limits?.session?.percent
        return VStack(alignment: .leading, spacing: 8) {
            if let used {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(used)%").font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("del limite delle 5 ore usato").font(.subheadline).foregroundStyle(.secondary)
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
        guard let pace = model.data.pace else { return "Ritmo: ancora nessun dato" }
        switch speed {
        case .calm: return "Stai consumando meno del solito (\(times(pace)))"
        case .steady: return "Stai consumando più del solito (\(times(pace)))"
        default: return "Stai consumando molto più del solito (\(times(pace)))"
        }
    }

    // MARK: limiti

    @ViewBuilder private var limits: some View {
        if let limits = model.limits {
            if let l = limits.week { limitRow("Limite settimanale", l, model.weekForecast) }
        } else {
            Text("Non riesco a leggerli. Installa Claude Code e fai l'accesso (vedi README).")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func limitRow(_ name: String, _ limit: Limit, _ forecast: Forecast) -> some View {
        var note = "reset \(limit.resetDate.map(when) ?? limit.reset)"
        var danger = false
        if case .endsAt(let date) = forecast { note += " · ~finisce \(when(date))"; danger = true }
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
            Text("Ancora niente oggi").font(.callout).foregroundStyle(.secondary)
        }
        ForEach(Array(model.data.top.enumerated()), id: \.offset) { _, request in
            let share = request.weight / max(model.data.total, 1)
            let text = cleanPrompt(request.text)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(text).lineLimit(1)
                    Spacer()
                    Text("\(Int((share * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
                bar(share, neutral, height: 4)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(text), \(Int((share * 100).rounded()))% dei consumi di oggi")
            .help(cleanPrompt(request.text, limit: 400))
        }
    }

    // MARK: pezzi comuni

    private var footer: some View {
        HStack {
            Text(model.updated.map { "Aggiornato \(clock($0))" } ?? "Sto leggendo…")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Menu("Barra") {
                Picker("Nella barra mostra", selection: $barChoice) {
                    ForEach(BarChoice.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
            }
            .menuStyle(.button).fixedSize()
            Button("Aggiorna") { Task { await model.readChats(); await model.readLimits() } }
                .keyboardShortcut("r")
            Button("Esci") { NSApp.terminate(nil) }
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
        formatter.locale = Locale(identifier: "it_IT")
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "'alle' HH:mm" : "EEE d MMM 'alle' HH:mm"
        return formatter.string(from: date)
    }
}
