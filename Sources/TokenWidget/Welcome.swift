import SwiftUI

/// Primo avvio: benvenuto, poi la scelta degli strumenti.
struct WelcomeView: View {
    @ObservedObject var model: Model
    @State var configuring = false
    @State private var picked: Set<Tool> = Set(Tool.allCases.filter(\.isInstalled))

    var body: some View {
        Group { if configuring { configure } else { welcome } }
            .padding(.horizontal, 36).padding(.top, 36).padding(.bottom, 24)
            .frame(width: 400, height: 480)
            .modifier(WindowChrome())
    }

    private var welcome: some View {
        VStack(spacing: 14) {
            Spacer()
            Logo(size: 96)
            Text("VAIKIAN").font(.system(size: 28, weight: .bold))
            Text(L("welcome.text")).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button(L("welcome.start")) { configuring = true }
                .buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction).padding(.horizontal, 60).padding(.top, 10)
            Text(L("welcome.free")).font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var configure: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button { configuring = false } label: { Image(systemName: "arrow.left").frame(width: 24, height: 24) }
                    .buttonStyle(.borderless).accessibilityLabel(L("back"))
                Text(L("setup.title")).font(.title2.weight(.bold))
            }
            Text(L("setup.text")).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Tool.allCases) { tool in
                        Toggle(isOn: Binding(get: { picked.contains(tool) },
                                             set: { if $0 { picked.insert(tool) } else { picked.remove(tool) } })) {
                            HStack(spacing: 8) {
                                ToolBadge(tool: tool, size: 22)
                                Text(tool.name)
                                if tool.isBeta { BetaTag() }
                                Spacer()
                                if tool.isInstalled { Text(L("tools.found.short")).font(.caption).foregroundStyle(Theme.positive) }
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .padding(.vertical, 4)
            }
            Text(L("tools.note")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(L("tools.continue")) {
                UserDefaults.standard.set(Tool.allCases.filter(picked.contains).map(\.rawValue).joined(separator: ","), forKey: Tool.key)
                Windows.shared.show(.main)
                Windows.shared.close(.welcome)
                Task { await model.refresh() }
            }
            .buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
            .disabled(picked.isEmpty).opacity(picked.isEmpty ? 0.4 : 1)
        }
    }
}

struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold))
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .foregroundStyle(Theme.onAccent)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 9))
    }
}

/// Colori comuni delle finestre.
struct WindowChrome: ViewModifier {
    @AppStorage(Appearance.key) private var appearance = Appearance.system.rawValue
    func body(content: Content) -> some View {
        content.foregroundStyle(Theme.text).tint(Theme.accent).background(Theme.window)
            .ignoresSafeArea()
            .onChange(of: appearance) { _, _ in Appearance.apply() }
    }
}
