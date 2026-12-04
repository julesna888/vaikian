import SwiftUI
import ServiceManagement

/// La pagina Impostazioni: tutto in una colonna. La lingua non c'è: segue il Mac.
struct SettingsView: View {
    @ObservedObject var model: Model
    @AppStorage("barChoice") private var barChoice = BarChoice.session.rawValue
    @AppStorage(Tool.key) private var tools = ""
    @AppStorage(Appearance.key) private var appearance = Appearance.system.rawValue
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("general"); login; themes
            heading("bar"); barPicker
            heading("tools"); toolList
            heading("advanced"); advanced
            heading("info"); info
        }
    }

    private func heading(_ name: String) -> some View {
        Text(L("set.\(name)")).font(.title3.weight(.bold)).padding(.top, 8).accessibilityAddTraits(.isHeader)
    }

    private var login: some View {
        Toggle(isOn: Binding(get: { atLogin }, set: { atLogin = setLaunchAtLogin($0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("menu.login")).font(.body.weight(.semibold))
                Text(L("set.login.text")).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .modifier(Panel())
    }

    private var themes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("menu.appearance")).font(.body.weight(.semibold))
            HStack(spacing: 24) {
                ForEach([Appearance.light, .dark, .system]) { item in
                    let selected = appearance == item.rawValue
                    Button { appearance = item.rawValue } label: {
                        VStack(spacing: 6) {
                            HStack(spacing: 0) {
                                if item != .dark { Color(white: 0.92) }
                                if item != .light { Color(red: 0.09, green: 0.08, blue: 0.13) }
                            }
                            .frame(width: 84, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Theme.accent : Theme.text.opacity(0.15), lineWidth: selected ? 2.5 : 1))
                            Text(item.title).font(.callout).fontWeight(selected ? .semibold : .regular)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
        }
        .modifier(Panel())
    }

    private var barPicker: some View {
        Picker(L("menu.bar"), selection: $barChoice) {
            ForEach(BarChoice.allCases) { Text($0.title).tag($0.rawValue) }
        }
        .pickerStyle(.radioGroup)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(Panel())
    }

    private var toolList: some View {
        let current = Set(Tool.list(tools))
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Tool.allCases) { tool in
                Toggle(isOn: Binding(get: { current.contains(tool) },
                                     set: { save($0 ? current.union([tool]) : current.subtracting([tool])) })) {
                    HStack(spacing: 8) {
                        ToolBadge(tool: tool, size: 20)
                        Text(tool.name)
                        if tool.isBeta { BetaTag() }
                        Spacer()
                        Text(L(tool.isInstalled ? "tools.found.short" : "tools.missing.short"))
                            .font(.caption).foregroundStyle(tool.isInstalled ? Theme.positive : Color.secondary)
                    }
                }
                .toggleStyle(.switch).controlSize(.small)
                .disabled(current == [tool]) // almeno uno deve restare acceso
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 9))
            }
            Text(L("tools.note")).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("set.folders")).font(.body.weight(.semibold))
            ForEach(Tool.list(tools)) { tool in
                VStack(alignment: .leading, spacing: 1) {
                    Text(tool.name).font(.callout)
                    Text((tool == .antigravity ? Tool.antigravityBinary ?? "agy" : tool.folder.path).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            Button(L("refresh")) { Task { await model.refresh() } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(Panel())
    }

    private var info: some View {
        VStack(spacing: 10) {
            Logo(size: 72)
            Text("VAIKIAN").font(.title2.weight(.bold))
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "").foregroundStyle(.secondary)
            Text(L("welcome.free"))
            Link("github.com/julesna888/vaikian", destination: URL(string: "https://github.com/julesna888/vaikian")!)
            Button(L("quit")) { NSApp.terminate(nil) }
        }
        .frame(maxWidth: .infinity)
        .modifier(Panel())
    }

    private func save(_ chosen: Set<Tool>) {
        tools = Tool.allCases.filter(chosen.contains).map(\.rawValue).joined(separator: ",")
        Task { await model.refresh() }
    }
}
