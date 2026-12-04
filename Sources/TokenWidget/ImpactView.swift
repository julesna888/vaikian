import SwiftUI
import TokenCore

/// Quanto pesano sul Mac gli assistenti che stanno girando. Si misura solo mentre la pagina è aperta.
struct ImpactView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let loads = model.impact {
                if loads.isEmpty {
                    Text(L("impact.none")).foregroundStyle(.secondary).padding(.top, 40).frame(maxWidth: .infinity)
                } else {
                    summary(loads)
                    ForEach(loads) { row($0) }
                    Text(L("impact.note")).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(L("reading")).foregroundStyle(.secondary)
            }
        }
        .task {
            while !Task.isCancelled && !CommandLine.arguments.contains("--demo") {
                model.impact = await Task.detached(priority: .utility) { readImpact() }.value
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func summary(_ loads: [AgentLoad]) -> some View {
        let cpu = min(loads.reduce(0) { $0 + $1.cpu }, 100)
        let memory = loads.reduce(0) { $0 + $1.memory }
        let share = Double(memory) / Double(ProcessInfo.processInfo.physicalMemory)
        let (key, color) = cpu >= 50 || share >= 0.25 ? ("impact.heavy", Theme.danger)
            : cpu >= 20 || share >= 0.12 ? ("impact.medium", Theme.warning) : ("impact.light", Theme.positive)
        return VStack(alignment: .leading, spacing: 12) {
            Label(L(key), systemImage: "gauge.with.dots.needle.50percent").font(.headline).foregroundStyle(color)
            HStack(spacing: 24) {
                gauge(L("impact.cpu"), percent(cpu / 100), cpu / 100, L("impact.cpu.text"))
                gauge(L("impact.memory"), bytes(memory), share, L("impact.memory.text", percent(share), bytes(Int(ProcessInfo.processInfo.physicalMemory))))
            }
        }
        .modifier(Panel())
    }

    private func gauge(_ title: String, _ value: String, _ share: Double, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.system(size: 28, weight: .bold)).monospacedDigit()
            Meter(share: share, color: Theme.accent)
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func row(_ load: AgentLoad) -> some View {
        HStack(spacing: 10) {
            if let tool = Tool(rawValue: load.tool) { ToolBadge(tool: tool, size: 24) }
            VStack(alignment: .leading, spacing: 1) {
                Text(load.folder.isEmpty ? Tool(rawValue: load.tool)?.name ?? load.tool : load.folder).fontWeight(.semibold).lineLimit(1)
                Text(L("impact.processes", Tool(rawValue: load.tool)?.short ?? load.tool, "\(load.processes)")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(percent(load.cpu / 100)).frame(width: 60, alignment: .trailing)
            Text(bytes(load.memory)).bold().frame(width: 90, alignment: .trailing)
        }
        .monospacedDigit()
        .modifier(Panel())
        .accessibilityElement(children: .combine)
    }

    private func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0)).locale(Lang.locale)) }
    private func bytes(_ count: Int) -> String { Int64(count).formatted(.byteCount(style: .memory).locale(Lang.locale)) }
}
