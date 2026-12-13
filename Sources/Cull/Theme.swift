import AppKit
import SwiftUI

/// Cull's look: a dark, warm-tinted window where colour means one thing, heat. The longer an app
/// has sat unused, the hotter it reads. The window is always dark, whatever the system appearance.
enum Theme {
    static let background = Color(hex: 0x120D1A)
    static let text = Color(hex: 0xF4EEF7)
    static let secondary = Color(hex: 0xA99FB5)
    static let border = Color.white.opacity(0.09)
    static let hover = Color.white.opacity(0.06)
    static let panel = Color.white.opacity(0.04)
    /// Text on an ember fill.
    static let ink = Color(hex: 0x1B0E08)
    static let emberSolid = Color(hex: 0xFF8A4C)
    static let ember = LinearGradient(
        colors: [Color(hex: 0xFFB648), Color(hex: 0xFF6A3D)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let hero = LinearGradient(
        colors: [Color(hex: 0xFFD27A), Color(hex: 0xFF7A45), Color(hex: 0xF0406A)],
        startPoint: .leading, endPoint: .trailing)

    /// Security view: an app that was checked and has nothing against it, and one not checked.
    static let allClear = Color(hex: 0x1F6B5C)
    static let unchecked = Color(hex: 0x2F3445)

    static let radius: CGFloat = 14
    static let gutter: CGFloat = 24

    /// The heat scale, from just used to idle for three years or more. Position on the scale is
    /// logarithmic in idle days, so a month, six months and a year are each visibly apart.
    static let heatStops: [(position: Double, hex: Int)] = [
        (0.00, 0x2F3445),  // today: slate
        (0.49, 0x56467A),  // a month: violet
        (0.74, 0xB55420),  // six months: amber
        (0.84, 0xCF4326),  // a year: ember
        (1.00, 0xD62F52),  // three years: hot
    ]

    static func heat(idleDays: Int) -> Color {
        let (red, green, blue) = heatComponents(idleDays: idleDays)
        return Color(.sRGB, red: red, green: green, blue: blue)
    }

    static func heatComponents(idleDays: Int) -> (red: Double, green: Double, blue: Double) {
        let position = min(1, log(1 + Double(max(0, idleDays))) / log(1096))
        let upper = max(1, heatStops.firstIndex { $0.position >= position } ?? heatStops.count - 1)
        let (from, to) = (heatStops[upper - 1], heatStops[upper])
        let mix = (position - from.position) / (to.position - from.position)
        func channel(_ shift: Int) -> Double {
            let a = Double(from.hex >> shift & 0xFF), b = Double(to.hex >> shift & 0xFF)
            return (a + (b - a) * mix) / 255
        }
        return (channel(16), channel(8), channel(0))
    }

    /// Makes the fonts in the app bundle available to this process. Call once at launch.
    static func registerFonts() {
        _ = hasGeist
    }

    /// False when running outside the app bundle (`swift run`), where the system font stands in.
    /// Asking the font manager for every family on the Mac instead costs a third of a second.
    static let hasGeist: Bool = {
        let fonts = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? []
        return !fonts.isEmpty && fonts.allSatisfy { CTFontManagerRegisterFontsForURL($0 as CFURL, .process, nil) }
    }()
}

extension Color {
    init(hex: Int) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

enum GeistWeight: CGFloat {
    case regular = 400, medium = 500, semibold = 600

    var system: Font.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        }
    }
}

extension Font {
    static func geist(_ size: CGFloat, _ weight: GeistWeight = .regular) -> Font {
        guard Theme.hasGeist else { return .system(size: size, weight: weight.system) }
        let weightAxis = 0x7767_6874  // 'wght'
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: "Geist", .variation: [weightAxis: weight.rawValue],
        ])
        return Font(NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size))
    }

    /// For sizes, paths and file names: the data, as opposed to the words around it.
    static func geistMono(_ size: CGFloat) -> Font {
        Theme.hasGeist ? .custom("GeistMono-Regular", fixedSize: size) : .system(size: size, design: .monospaced)
    }

    static let heading = geist(20, .semibold)
    static let label = geist(14, .medium)
    static let body = geist(14)
    static let small = geist(12)
}

extension Int64 {
    var fileSize: String { formatted(.byteCount(style: .file, spellsOutZero: false)) }
}

/// The window's atmosphere: a deep violet-black with warmth rising from the corner the total sits in.
struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1B1327), Color(hex: 0x0C0911)], startPoint: .top, endPoint: .bottom)
            RadialGradient(
                colors: [Color(hex: 0xFF6A3D).opacity(0.22), .clear],
                center: .topLeading, startRadius: 0, endRadius: 620)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// The raised surface lists sit on.
    func panel() -> some View {
        background(Theme.panel)
            .clipShape(.rect(cornerRadius: Theme.radius))
            .overlay { RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.border) }
    }
}

/// Cull's mark at small sizes: an ember app tile shedding dust. The app icon is the same picture,
/// drawn by `scripts/make-icon.swift`.
struct BrandMark: View {
    var size: CGFloat = 11

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27)
            .fill(Theme.ember)
            .frame(width: size, height: size)
            .overlay(alignment: .leading) {
                ZStack(alignment: .leading) {
                    speck(0.32, x: 1.14, y: -0.2)
                    speck(0.24, x: 1.52, y: 0.16).opacity(0.75)
                    speck(0.16, x: 1.9, y: -0.08).opacity(0.5)
                }
            }
            .padding(.trailing, size * 1.06)
            .accessibilityHidden(true)
    }

    private func speck(_ scale: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: size * scale * 0.25)
            .fill(Theme.emberSolid)
            .frame(width: size * scale, height: size * scale)
            .offset(x: size * x, y: size * y)
    }
}

/// One of Cull's two views, as a word with a line under the one you are in.
struct ModeTab: View {
    let title: String
    var state: String?
    /// A count worth noticing, shown beside the title when above zero.
    var badge = 0
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 7) {
                    Text(title)
                        .font(.geist(14, isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Theme.text : Theme.secondary)
                    if badge > 0 {
                        Text("\(badge)")
                            .font(.geist(11, .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Color(hex: 0xD62F52), in: .capsule)
                    } else if let state {
                        Text(state).font(.geist(12)).foregroundStyle(Theme.secondary)
                    }
                }
                Capsule().fill(isSelected ? AnyShapeStyle(Theme.ember) : AnyShapeStyle(.clear)).frame(height: 2)
            }
            .fixedSize()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A feature by name, with where it stands: lit when it is on or has something for you.
struct FeatureChip: View {
    let symbol: String
    let title: String
    let state: String
    let isLit: Bool
    /// Leaves the state to the symbol's colour and the tooltip, where the top bar is short of room.
    var isCompact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isLit ? Theme.emberSolid : Theme.secondary)
                Text(title).font(.geist(13, .medium))
                if !isCompact {
                    Text(state)
                        .font(.geist(13))
                        .foregroundStyle(isLit ? Theme.emberSolid : Theme.secondary)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Theme.hover, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help("\(title): \(state)")
        .accessibilityLabel("\(title), \(state)")
    }
}

/// A round, quiet button in the top bar.
struct IconButton: View {
    let symbol: String
    let label: String
    var badge = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(Theme.hover, in: .circle)
                .overlay(alignment: .topTrailing) {
                    if badge { Circle().fill(Theme.ember).frame(width: 8, height: 8) }
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct Hairline: View {
    var body: some View {
        Theme.border.frame(height: 1)
    }
}

struct Checkbox: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(isOn ? AnyShapeStyle(Theme.ember) : AnyShapeStyle(.clear))
            .strokeBorder(isOn ? .clear : Color.white.opacity(0.28))
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                }
            }
            .frame(width: 16, height: 16)
            .animation(.snappy(duration: 0.18), value: isOn)
    }
}

/// The one glowing button on a screen: the action the screen exists for.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.geist(14, .semibold))
            .foregroundStyle(isEnabled ? Theme.ink : Theme.secondary)
            .padding(.horizontal, 22)
            .frame(height: 40)
            .background(isEnabled ? AnyShapeStyle(Theme.ember) : AnyShapeStyle(Theme.hover), in: .capsule)
            .shadow(color: Theme.emberSolid.opacity(isEnabled ? 0.38 : 0), radius: 16, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: isEnabled)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.label)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 18)
            .frame(height: 40)
            .background(configuration.isPressed ? Color.white.opacity(0.14) : Color.white.opacity(0.08), in: .capsule)
    }
}

struct AppIcon: View {
    let url: URL
    let size: CGFloat

    var body: some View {
        Icons.image(for: url, points: size)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
