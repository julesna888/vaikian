import SwiftUI

/// Colori presi dal logo: blu notte, panna, viola. Ambra e corallo solo per avvisare.
enum Theme {
    static func color(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
    static let background = color(light: 0xFAF7F0, dark: 0x0B0815)
    static let card = color(light: 0xFFFFFF, dark: 0x17122A)
    static let text = color(light: 0x0B0815, dark: 0xFAF7F0)
    static let accent = color(light: 0x6B45D6, dark: 0xA27BFA)
    static let warning = color(light: 0xB36200, dark: 0xF5B14C)
    static let danger = color(light: 0xC62F45, dark: 0xFF6B7D)
    // finestre
    static let window = color(light: 0xF6F5F9, dark: 0x1B1A20)
    static let sidebar = color(light: 0xEBE9F1, dark: 0x232228)
    static let panel = color(light: 0xFFFFFF, dark: 0x232229)
    static let onAccent = color(light: 0xFFFFFF, dark: 0x0B0815)
    static let positive = color(light: 0x23804A, dark: 0x6FD08C)
    static let highlight = color(light: 0x8A6A00, dark: 0xF5CE4F)
}
