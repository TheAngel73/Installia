import AppKit
import SwiftUI

/// Colori, caratteri e pulsanti con lo stile delle altre app della suite.
enum Theme {
    static let background = Color(hex: 0x1e1e1f)
    static let panel = Color(hex: 0x262628)
    static let raised = Color(hex: 0x2e2e31)
    static let hover = Color(hex: 0x3a3a3e)
    static let field = Color(hex: 0x18181a)
    static let line = Color(hex: 0x3a3a3d)
    static let text = Color(hex: 0xd4d4d6)
    static let dim = Color(hex: 0x9a9aa0)
    static let accent = Color(hex: 0x4a90e2)
    static let accentFill = Color(hex: 0x2d6cc0)
    static let accentHover = Color(hex: 0x3a78c9)
    static let link = Color(hex: 0x8fb8ea)
    static let yellow = Color(hex: 0xe0b93a)
    static let red = Color(hex: 0xf0837c)

    /// Aspetto sempre scuro, anche per menu e finestre di sistema.
    @MainActor
    static func install() {
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        if let url = Bundle.main.url(forResource: "inter", withExtension: "woff2") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// Inter, incluso nell'app. Se manca si usa il carattere di sistema.
    static func font(_ size: Double, _ weight: NSFont.Weight = .regular) -> Font {
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: "Inter", .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue],
        ])
        guard let font = NSFont(descriptor: descriptor, size: size), font.familyName == "Inter" else {
            return Font(NSFont.systemFont(ofSize: size, weight: weight) as CTFont)
        }
        return Font(font as CTFont)
    }
}

extension Color {
    fileprivate init(hex: UInt32) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

/// Dall'SDK di macOS 27 `@State` è una macro inclusa solo in Xcode: con questo alias bastano i Command Line Tools.
typealias ViewState = SwiftUI.State

struct ThemeButtonStyle: ButtonStyle {
    var isPrimary = false

    func makeBody(configuration: Configuration) -> some View { Label(isPrimary: isPrimary, configuration: configuration) }

    private struct Label: View {
        let isPrimary: Bool
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @ViewState private var isHovered = false

        var body: some View {
            configuration.label
                .font(Theme.font(12))
                .lineLimit(1)
                .foregroundStyle(isPrimary ? .white : Theme.text)
                .padding(.horizontal, 12)
                .frame(minHeight: 27)
                .background(fill, in: RoundedRectangle(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(isPrimary ? .clear : Theme.line) }
                .contentShape(Rectangle())
                .brightness(configuration.isPressed ? -0.06 : 0)
                .opacity(isEnabled ? 1 : 0.5)
                .onHover { isHovered = $0 }
        }

        private var fill: Color {
            let isHovered = isHovered && isEnabled
            if isPrimary { return isHovered ? Theme.accentHover : Theme.accentFill }
            return isHovered ? Theme.hover : Theme.raised
        }
    }
}

extension ButtonStyle where Self == ThemeButtonStyle {
    static var themed: ThemeButtonStyle { ThemeButtonStyle() }
    static var themedPrimary: ThemeButtonStyle { ThemeButtonStyle(isPrimary: true) }
}
