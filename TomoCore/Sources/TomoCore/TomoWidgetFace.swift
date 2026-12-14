import SwiftUI
import WidgetKit

// MARK: - What the iPhone's widgets draw (issues #52, #88, #249)
//
// The faces of the Home Screen and Lock Screen widgets, here rather than in the widget extension so the Mac can draw
// them headless with the same code (TOMO_RENDER_WIDGETS, `asOnTheIPhone`). The extension
// (ios-demo/Tomodachi/Widgets/TomoWidgets.swift) maps WidgetKit's family to `Family` and sets `background` as the
// widget's container background, nothing more. Small: Tomo, its age, and what it's doing. Medium: the same plus the
// level and its experience bar. On the Lock Screen: age and level with the bar and what Tomo's doing (rectangular),
// the bar around Tomo's age (circular), or that line alone (inline); iOS draws these in one tint, so they're text and a
// gauge. Tomo moves the way it does on the Lock Screen (TomoMovingMascot): asking when it wants to play, asleep
// otherwise.

public struct TomoWidgetFace: View {
    /// The widget's families, as WidgetKit names them on the iPhone: Home Screen small and medium, Lock Screen
    /// rectangular, circular and inline.
    public enum Family: String, CaseIterable, Sendable {
        case small, medium, rectangular, circular, inline
        public var onLockScreen: Bool { self == .rectangular || self == .circular || self == .inline }
    }

    public let glance: TomoGlance
    public let family: Family
    /// Drawn by ImageRenderer (`asOnTheIPhone`), which can't draw the system's linear gauge (on the Mac it draws a
    /// "can't draw this" box instead): a plain bar stands in for it there.
    var standInGauge = false

    public init(glance: TomoGlance, family: Family) { self.glance = glance; self.family = family }

    public var body: some View {
        switch family {
        case .small:
            small.foregroundStyle(Color.white)
        case .medium:
            medium.foregroundStyle(Color.white)
        case .circular:
            Gauge(value: bar) { Text(glance.level) } currentValueLabel: {
                Text(glance.age).font(.system(size: 13, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetAccentable()
        case .inline:
            glance.inline   // exactly what TomoGlance's check measures beside the date (#247): add nothing here
        case .rectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("\(glance.age) · \(glance.level)")
                    .font(.system(size: 15, weight: .bold, design: .rounded)).widgetAccentable()
                if standInGauge {
                    Capsule().fill(Color.white.opacity(0.25)).frame(height: 6)
                        .overlay(alignment: .leading) {
                            GeometryReader { g in Capsule().frame(width: g.size.width * bar) }
                        }
                } else {
                    Gauge(value: bar) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
                }
                TomoGlanceLine.text(glance).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The widget's container background: on the Home Screen a dark gradient washed toward the moment's light; none on
    /// the Lock Screen, where iOS draws the wallpaper.
    @ViewBuilder public var background: some View {
        if family.onLockScreen {
            Color.clear
        } else {
            LinearGradient(colors: [TomoGlanceLight.wash(Color(red: 0.07, green: 0.12, blue: 0.15), glance.light),
                                    Color(red: 0.04, green: 0.05, blue: 0.07)],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private var bar: Double { min(max(glance.progress, 0), 1) }

    /// Tomo, in the moment's light: an amber glow behind it while it wants to play, as on the Mac.
    private func tomo(_ size: CGFloat) -> some View {
        TomoMovingMascot(glance: glance, ready: glance.waiting, size: size)
            .background { TomoGlanceLight.glow(glance.light, size: size) }
    }

    private var small: some View {
        VStack(spacing: 2) {
            HStack {
                ageChip
                Spacer()
            }
            tomo(100).frame(maxWidth: .infinity, maxHeight: .infinity)
            TomoGlanceLine(glance: glance, size: 12, lines: 1)
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            tomo(120)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(TomoIdentity.appName).font(.system(size: 16, weight: .bold, design: .rounded)).lineLimit(1)
                    ageChip
                }
                Text(glance.level)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.7))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(LinearGradient(colors: [Color(red: 1, green: 0.9, blue: 0.55), Color(red: 0.2, green: 0.83, blue: 0.6)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, g.size.width * min(max(glance.progress, 0), 1)))
                    }
                }
                .frame(height: 6)
                TomoGlanceLine(glance: glance, size: 14, lines: 2)
            }
        }
    }

    @ViewBuilder private var ageChip: some View {
        if !glance.age.isEmpty {
            Text(glance.age)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 1, green: 0.85, blue: 0.66))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Color(red: 0.29, green: 0.2, blue: 0.14), in: Capsule())
        }
    }
}

extension TomoWidgetFace {
    /// About the room iOS gives each family on a 6.1-inch iPhone, in points: only for renders, since iOS sizes the real
    /// widgets itself (and the inline one by what's beside it).
    public var renderSize: CGSize {
        switch family {
        case .small: CGSize(width: 158, height: 158)
        case .medium: CGSize(width: 338, height: 158)
        case .rectangular: CGSize(width: 160, height: 72)
        case .circular: CGSize(width: 72, height: 72)
        case .inline: CGSize(width: 234, height: 26)
        }
    }

    /// The face as the iPhone shows it, near enough to look at headless (TOMO_RENDER_WIDGETS): a Home Screen face on
    /// its background inside the system's 16 pt margins, rounded; a Lock Screen face in white over whatever's behind
    /// it, the rectangular one's gauge a plain bar (`standInGauge`). Not WidgetKit's own drawing: no Lock Screen
    /// vibrancy or tint, no gallery around it.
    public var asOnTheIPhone: some View {
        let size = renderSize
        var face = self
        face.standInGauge = true
        return Group {
            if family.onLockScreen {
                face.foregroundStyle(Color.white).frame(width: size.width, height: size.height, alignment: .leading)
            } else {
                face.padding(16).frame(width: size.width, height: size.height)
                    .background { background }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }
}

/// What Tomo is doing, in one line: it wants to play (in the moment's colour), or it rests until a time ("Back at
/// 10:12", the app's own line, `TomoGlance.back`), else "Tomo is resting". Never how many words.
public struct TomoGlanceLine: View {
    let glance: TomoGlance
    let size: CGFloat
    let lines: Int

    public init(glance: TomoGlance, size: CGFloat, lines: Int) { self.glance = glance; self.size = size; self.lines = lines }

    public var body: some View {
        Self.text(glance)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .foregroundStyle(glance.waiting ? (glance.light?.color ?? .white) : Color.white.opacity(0.75))
            .lineLimit(lines).minimumScaleFactor(0.7)
    }

    /// The words alone (the Lock Screen draws them in its own tint): one Text, so iOS can still cut a longer line.
    public static func text(_ glance: TomoGlance) -> Text { Text(glance.line) }
}

/// The moment's light where iOS draws Tomo: the colours TomoMoment gives the Mac's card and notch.
public enum TomoGlanceLight {
    /// A soft glow behind Tomo, as small Tomo's call glow on the Mac: none without a moment.
    @ViewBuilder public static func glow(_ moment: TomoMoment?, size: CGFloat) -> some View {
        if let moment {
            RadialGradient(colors: [moment.color.opacity(0.5 * moment.strength), moment.color.opacity(0)],
                           center: .center, startRadius: 0, endRadius: size * 0.62)
                .frame(width: size * 1.3, height: size * 1.3)
        }
    }

    /// A background washed a little toward the moment's colour, as the Mac's island washes in it.
    public static func wash(_ base: Color, _ moment: TomoMoment?, amount: Double = 0.22) -> Color {
        guard let moment else { return base }
        return base.mix(with: moment.color, by: amount * moment.strength)
    }
}
