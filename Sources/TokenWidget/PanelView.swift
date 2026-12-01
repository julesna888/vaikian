import SwiftUI
import Charts
import TokenCore

struct PanelView: View {
    @ObservedObject var model: Model

    var body: some View {
        let speed = Speed(model.data.pace)
        VStack(alignment: .leading, spacing: 12) {
            header(speed)
            card("Limiti") {
                if let limits = model.limits {
                    if let l = limits.session { limitRow("5 ore", l, model.sessionEnd) }
                    if let l = limits.week { limitRow("Settimana", l, model.weekEnd) }
                } else {
                    Text("limite non disponibile").font(.callout).foregroundStyle(.secondary)
                }
            }
            card("Ultime 5 ore") { chart(speed.color) }
            card("Richieste più costose di oggi") { topRequests(speed.color) }
            card("Fai subito") {
                ForEach(model.data.tips, id: \.self) { tip in
                    Label(tip, systemImage: tip == "Tutto ok" ? "checkmark.circle.fill" : "bolt.fill")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button("Aggiorna") { Task { await model.readChats(); await model.readLimits() } }
                Spacer()
                Button("Esci") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 340)
    }

    private func header(_ speed: Speed) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ritmo ora: \(speed.title)").font(.headline)
                Text(model.data.pace == nil ? "serve un po' di storico" : "\(times(model.data.pace)) la tua media")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(times(model.data.pace))
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(speed.color)
        }
        .padding(12)
        .background(speed.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption2.bold()).foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    private func limitRow(_ name: String, _ limit: Limit, _ end: Date?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(name)
                Spacer()
                Text("\(limit.percent)%").bold().monospacedDigit()
            }
            .font(.callout)
            bar(Double(limit.percent) / 100,
                limit.percent < 60 ? .green : limit.percent < 85 ? .orange : .red, height: 6)
                .accessibilityLabel("\(name): \(limit.percent)%")
            Text(resetText(limit) + (end.map { " · ~finisce \(when($0))" } ?? ""))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func resetText(_ limit: Limit) -> String {
        "reset \(limit.resetDate.map(when) ?? limit.reset)"
    }

    private func when(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "'alle' HH:mm" : "EEE d MMM 'alle' HH:mm"
        return formatter.string(from: date)
    }

    private func chart(_ color: Color) -> some View {
        Chart(Array(model.data.hours.enumerated()), id: \.offset) { index, weight in
            let ago = model.data.hours.count - 1 - index
            BarMark(x: .value("Ora", ago == 0 ? "ora" : "-\(ago)h"), y: .value("Peso", weight))
                .foregroundStyle(color.gradient)
                .cornerRadius(4)
        }
        .chartYAxis(.hidden)
        .frame(height: 70)
    }

    @ViewBuilder private func topRequests(_ color: Color) -> some View {
        if model.data.top.isEmpty {
            Text("Ancora niente oggi").font(.callout).foregroundStyle(.secondary)
        }
        let most = model.data.top.first?.weight ?? 1
        ForEach(Array(model.data.top.enumerated()), id: \.offset) { _, request in
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(request.text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
                        .lineLimit(1)
                    Spacer()
                    Text(Int(request.weight).formatted(.number.notation(.compactName)))
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.callout)
                bar(request.weight / max(most, 1), color, height: 4)
            }
            .help(String(request.text.prefix(400)))
        }
    }

    private func bar(_ share: Double, _ color: Color, height: CGFloat) -> some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color.gradient).frame(width: max(height, area.size.width * min(share, 1)))
            }
        }
        .frame(height: height)
    }
}
