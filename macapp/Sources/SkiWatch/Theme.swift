import SwiftUI

// The "Lift board" look: near-black slate, condensed uppercase lettering, one accent.

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

enum T {
    static let ground = Color(hex: 0x0E1318)
    static let panel = Color(hex: 0x161D24)
    static let line = Color(hex: 0x26313B)
    static let edge = Color(hex: 0x33404C)
    static let buttonEdge = Color(hex: 0x3A4856)
    static let text = Color(hex: 0xEEF2F5)
    static let muted = Color(hex: 0x9AA7B2)
    static let chipText = Color(hex: 0x8E9CA8)
    static let dashed = Color(hex: 0x4B5C6B)
    static let bar = Color(hex: 0x7E93A6)
    static let accent = Color(hex: 0xFF8A3D)
}

enum F {
    /// Condensed lettering for headings, labels and numbers.
    static func board(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }

    static func body(_ size: CGFloat = 14, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

/// Small spaced-out caption above a block: "STATUS", "NEXT CHECK".
struct BoardLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(F.board(13, .semibold))
            .tracking(1.8)
            .foregroundStyle(T.muted)
    }
}

struct Panel: ViewModifier {
    var padding: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(T.panel))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(T.line))
    }
}

extension View {
    func panel(padding: CGFloat = 22) -> some View { modifier(Panel(padding: padding)) }
}

struct BoardButton: ButtonStyle {
    var primary = false
    var height: CGFloat = 42
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(F.board(16, primary ? .bold : .semibold))
            .tracking(1.5)
            .textCase(.uppercase)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(primary ? T.ground : T.text)
            .background(RoundedRectangle(cornerRadius: 10).fill(primary ? T.accent : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(primary ? Color.clear : T.buttonEdge))
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

/// Rounded outline tag: "NO MEDIUM", "MEN'S M".
struct Badge: View {
    let text: String
    var filled = false
    var colour = T.muted

    var body: some View {
        Text(text.uppercased())
            .font(F.board(13, filled ? .bold : .semibold))
            .tracking(1.5)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .foregroundStyle(filled ? T.ground : colour)
            .background(Capsule().fill(filled ? T.accent : Color.clear))
            .overlay(Capsule().strokeBorder(filled ? Color.clear : (colour == T.muted ? T.edge : colour)))
            .fixedSize()
    }
}

/// One size on the board.
struct SizeChip: View {
    @EnvironmentObject var store: Store
    let variant: Variant

    var body: some View {
        let available = variant.available == true
        let wanted = variant.wanted == true
        let muted = variant.muted != nil

        let fill: Color = available ? (wanted && !muted ? T.accent : T.text) : .clear
        let ink: Color = available ? T.ground : (wanted && !muted ? T.text : T.chipText)
        let edge: Color = available ? .clear : (wanted ? (muted ? T.dashed : T.accent) : T.edge)
        let width: CGFloat = (wanted && !muted && !available) ? 2 : 1

        Button {
            if available { store.open(variant.cart) }
        } label: {
            Text(variant.size ?? "?")
                .font(F.board(14, wanted ? .bold : .semibold))
                .tracking(0.8)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .frame(minWidth: 42, minHeight: 30)
                .foregroundStyle(ink)
                .background(RoundedRectangle(cornerRadius: 6).fill(fill))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(edge, style: StrokeStyle(lineWidth: width, dash: muted && !available ? [4, 3] : [])))
        }
        .buttonStyle(.plain)
        .help(tip(available: available, muted: variant.muted))
    }

    private func tip(available: Bool, muted: String?) -> String {
        var text = available ? "In stock. Click to open the checkout." : "Sold out."
        if let muted { text += " Muted by a rule: \(muted)." }
        return text
    }
}

/// A sample chip for the legend.
struct LegendSwatch: View {
    var fill: Color = .clear
    var edge: Color = .clear
    var width: CGFloat = 1
    var dashed = false
    let text: String

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 4)
                .fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(edge, style: StrokeStyle(lineWidth: width, dash: dashed ? [3, 2] : [])))
                .frame(width: 22, height: 15)
            Text(text).font(F.body(12)).foregroundStyle(T.muted)
        }
    }
}
