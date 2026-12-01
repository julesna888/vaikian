import SwiftUI
import Charts
import TokenCore

struct PanelView: View {
    // Un solo significato per colore: stato del ritmo (intestazione) e pericolo; il resto è neutro.
    @ObservedObject var model: Model

    private let neutral = Color.primary.opacity(0.5)

    var body: some View {
        let speed = Speed(model.data.pace)
        VStack(alignment: .leading, spacing: 14) {
            header(speed)
            section("Limiti") { limits }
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
            return ("Limite non disponibile: controlla l'accesso del widget (README)", false)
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
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label("Ritmo \(speed.title.lowercased())", systemImage: speed.icon)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(times(model.data.pace)).font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("della tua media").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Label(answer.text, systemImage: answer.danger ? "exclamationmark.triangle.fill" : "clock")
                .font(.headline)
                .foregroundStyle(answer.danger ? Color.red : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            sparkline(tint)
        }
        .padding(12)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
    }

    private func sparkline(_ tint: Color) -> some View {
        let hours = model.data.hours
        let peak = max(hours.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 2) {
            Chart(Array(hours.enumerated()), id: \.offset) { index, weight in
                BarMark(x: .value("Ora", index), y: .value("Peso", weight), width: .fixed(14))
                    .foregroundStyle(index == hours.count - 1 ? tint : neutral.opacity(0.7))
                    .cornerRadius(3)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 30)
            .accessibilityLabel("Consumo delle ultime 5 ore, dal più vecchio, in percentuale del massimo")
            .accessibilityValue(hours.map { "\(Int($0 / peak * 100))%" }.joined(separator: ", "))
            Text("ultime 5 ore · l'ultima barra è adesso").font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: limiti

    @ViewBuilder private var limits: some View {
        if let limits = model.limits {
            if let l = limits.session { limitRow("5 ore", l, model.sessionForecast) }
            if let l = limits.week { limitRow("Settimana", l, model.weekForecast) }
        } else {
            Text("Non riesco a leggerli. Rifai l'accesso del widget (vedi README).")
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
