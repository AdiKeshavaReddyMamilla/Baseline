import BaselineCore
import SwiftUI

/// Design tokens. Surfaces are a graphite ramp so the data carries the color; the only
/// hues are the three score colors, each meaning one thing everywhere.
enum Theme {
    // Graphite ramp
    static let page = Color(hex: 0x0E0E0F)
    static let card = Color(hex: 0x18181A)
    static let raised = Color(hex: 0x222224)
    static let hairline = Color.white.opacity(0.08)

    // Text roles
    static let text = Color(hex: 0xEDEDED)
    static let secondary = Color(hex: 0xA1A1A6)
    static let muted = Color(hex: 0x7C7C82)

    // Score colors, toned to sit on graphite
    static let recoveryHigh = Color(hex: 0x3FCF8E)
    static let recoveryModerate = Color(hex: 0xE8B64C)
    static let recoveryLow = Color(hex: 0xE5564E)
    static let strain = Color(hex: 0x4D93F0)
    static let sleep = Color(hex: 0x9AA6E8)

    // Sleep stages, light to dark so the hypnogram reads by depth
    static let stageAwake = Color(hex: 0xE8E2D6)
    static let stageREM = Color(hex: 0xB8C2F2)
    static let stageCore = Color(hex: 0x7385D6)
    static let stageDeep = Color(hex: 0x3D4DA8)

    static func recovery(_ band: RecoveryBand?) -> Color {
        switch band {
        case .high: recoveryHigh
        case .moderate: recoveryModerate
        case .low: recoveryLow
        case nil: muted
        }
    }

    static func stage(_ stage: SleepStage) -> Color {
        switch stage {
        case .awake, .inBed: stageAwake
        case .rem: stageREM
        case .core, .asleepUnspecified: stageCore
        case .deep: stageDeep
        }
    }

    // Spacing, on a 4pt grid
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let card: CGFloat = 16
        static let control: CGFloat = 10
    }

    static let ease = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.35)
}

// MARK: Type

extension Font {
    /// The single large figure on a screen.
    static let figureHero = Font.system(size: 56, weight: .medium).monospacedDigit()
    static let figureLarge = Font.system(size: 28, weight: .medium).monospacedDigit()
    static let figure = Font.system(size: 20, weight: .medium).monospacedDigit()
    static let screenTitle = Font.system(size: 22, weight: .medium)
    static let heading = Font.system(size: 17, weight: .medium)
    static let body15 = Font.system(size: 15)
    static let label = Font.system(size: 13)
    static let caption12 = Font.system(size: 12).monospacedDigit()
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: Surfaces

struct CardStyle: ViewModifier {
    var padding: CGFloat = Theme.Space.l

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 1)
            )
    }
}

extension View {
    func card(padding: CGFloat = Theme.Space.l) -> some View {
        modifier(CardStyle(padding: padding))
    }

    /// Screen background and readable width on iPad.
    func screen() -> some View {
        self
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .background(Theme.page)
            .scrollContentBackground(.hidden)
            .toolbarBackground(Theme.page, for: .navigationBar)
    }
}

/// A section heading inside a scroll view.
struct SectionLabel: View {
    var title: String
    var detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.heading).foregroundStyle(Theme.text)
            Spacer()
            if let detail {
                Text(detail).font(.caption12).foregroundStyle(Theme.muted)
            }
        }
        .padding(.top, Theme.Space.xl)
        .padding(.bottom, Theme.Space.s)
    }
}
