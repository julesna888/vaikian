import SwiftUI
import TokenCore

/// Pezzi con il marchio, usati dal pannello e dalle finestre.
struct Logo: View {
    let size: CGFloat
    var body: some View {
        Image(nsImage: Bundle.main.url(forResource: "logo", withExtension: "svg").flatMap(NSImage.init(contentsOf:)) ?? NSImage())
            .resizable().frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// La V con la stella, per la barra del Mac. La stella cambia colore quando ti avvicini al limite.
func markImage(star: NSColor) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { _ in
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: (x - 90) * 0.078, y: (y - 95) * 0.078) }
        let v = NSBezierPath()
        v.move(to: point(112, 163)); v.line(to: point(172, 268)); v.line(to: point(238, 196))
        v.lineWidth = 3.4; v.lineCapStyle = .round; v.lineJoinStyle = .round
        NSColor.labelColor.setStroke(); v.stroke()
        let s = NSBezierPath()
        let c = point(262, 143)
        s.move(to: NSPoint(x: c.x, y: c.y - 4))
        for (dx, dy) in [(4.0, 0.0), (0, 4), (-4, 0), (0, -4)] {
            s.curve(to: NSPoint(x: c.x + dx, y: c.y + dy), controlPoint1: c, controlPoint2: c)
        }
        star.setFill(); s.fill()
        return true
    }
    image.isTemplate = false
    return image
}

/// Segno colorato per riconoscere lo strumento: disegni nostri, non i marchi ufficiali.
struct ToolBadge: View {
    let tool: Tool
    var size: CGFloat = 32
    var body: some View {
        let (symbol, color): (String, Color) = switch tool {
        case .claude: ("asterisk", Theme.color(light: 0xC4603F, dark: 0xE8805F))
        case .codex: ("hexagon", Theme.text)
        case .antigravity: ("arrow.up.circle", Theme.color(light: 0x1F6FD1, dark: 0x6CB0FF))
        case .gemini: ("sparkle", Theme.color(light: 0x3B5BDB, dark: 0x8EA2FF))
        case .qwen: ("q.circle", Theme.accent)
        case .opencode: ("chevron.left.forwardslash.chevron.right", Theme.text)
        case .copilot: ("airplane", Theme.positive)
        case .amp: ("bolt", Theme.warning)
        }
        Image(systemName: symbol).font(.system(size: size * 0.62, weight: .semibold)).foregroundStyle(color)
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct BetaTag: View {
    var body: some View {
        Text("BETA").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.accent)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Theme.accent.opacity(0.15), in: Capsule())
    }
}

/// Un consiglio per intero: per la chat lunga dice anche progetto e ultima richiesta.
struct TipText: View {
    let tip: Tip
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L(tip.key, tip.arg ?? "")).fixedSize(horizontal: false, vertical: true)
            if let time = tip.time {
                let when = L("tip.when", time.formatted(date: .omitted, time: .shortened))
                Text([tip.folder.map { L("tip.folder", $0) }, when].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if let last = tip.last {
                    Text("«\(last)»").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }
}

/// Barra di avanzamento sottile.
struct Meter: View {
    let share: Double
    let color: Color
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color).frame(width: share > 0 ? max(height, area.size.width * min(share, 1)) : 0)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

func level(_ percent: Int?) -> Color {
    guard let percent else { return .gray }
    return percent >= 90 ? Theme.danger : percent >= 70 ? Theme.warning : Theme.accent
}
