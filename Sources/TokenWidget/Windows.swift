import SwiftUI

/// Le finestre vere. Finché ce n'è una aperta l'app compare nel Dock e ha il suo menu in alto.
@MainActor final class Windows: NSObject, NSWindowDelegate {
    enum Kind { case welcome, main }
    static let shared = Windows()
    var model: Model?
    private var open: [Kind: NSWindow] = [:]

    /// Se non hai ancora scelto gli strumenti, si parte sempre dal benvenuto.
    func show(_ kind: Kind, page: MainView.Page? = nil) {
        guard let model else { return }
        if let page { model.page = page }
        let kind = Tool.enabled.isEmpty ? .welcome : kind
        let window = open[kind] ?? make(kind, model)
        open[kind] = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close(_ kind: Kind) { open[kind]?.close() }

    private func make(_ kind: Kind, _ model: Model) -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "VAIKIAN"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: Windows.view(kind, model))
        host.safeAreaRegions = [] // il contenuto arriva fino in cima, sotto i tre pallini
        window.contentViewController = host
        window.delegate = self
        window.setContentSize(host.view.fittingSize) // prima la misura giusta, poi il centro
        window.center()
        return window
    }

    static func view(_ kind: Kind, _ model: Model) -> AnyView {
        switch kind {
        case .welcome: AnyView(WelcomeView(model: model))
        case .main: AnyView(MainView(model: model))
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        open = open.filter { $0.value !== closing }
        if open.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }
}
