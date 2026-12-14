import SwiftUI
import TomoCore
import WidgetKit

// MARK: - Home Screen and Lock Screen widgets (issues #52, #88, #249)
//
// They say what Tomo is doing, never how many words are waiting (decisions.md, 2026-10-11): it wants to play, lit in
// the moment's amber as small Tomo glows on the Mac (TomoMoment), or it rests until a time ("Back at 10:12").
// What each family draws is TomoCore's TomoWidgetFace; the Lock Screen ones are where the first run's widget how-to
// points. The app writes a TomoGlance to the App Group whenever progress changes and asks WidgetKit to reload; when
// Tomo rests, a later entry has it want to play when something counts again (`cameDue`), and one at midnight has the
// lines give the time as today's (`pastMidnight`): the inline widget's "Back tomorrow" (#301), and every family's
// "Back tomorrow, 4:58 AM" (#320). Before the app has ever run there's none, and the widgets show a new Tomo wanting to
// play (`TomoGlance.forWidgets`), never a blank.

@main
struct TomoWidgetBundle: WidgetBundle {
    var body: some Widget {
        TomoWidget()
        TomoVisitLiveActivity()
    }
}

struct TomoWidget: Widget {
    static let kind = "TomoWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: TomoTimeline()) { entry in
            TomoWidgetView(glance: entry.glance)
        }
        .configurationDisplayName(appName)
        .description(TomoGlance.forWidgets.about)
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

/// The app's name in the widget gallery, from the bundle (it's a name, not text to translate): "Tomodachi Debug" for a
/// Debug build (#54), so the owner can tell its widgets from their own. The widget itself draws `TomoIdentity.appName`.
let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""

struct TomoEntry: TimelineEntry {
    let date: Date
    let glance: TomoGlance
}

struct TomoTimeline: TimelineProvider {
    // Every glance here is `TomoGlance.forWidgets`, checked in TomoCore (`TomoGlance.shown`); check-swift-text.mjs
    // fails on any other.
    func placeholder(in context: Context) -> TomoEntry { TomoEntry(date: .now, glance: TomoGlance.forWidgets) }

    func getSnapshot(in context: Context, completion: @escaping (TomoEntry) -> Void) {
        completion(TomoEntry(date: .now, glance: TomoGlance.forWidgets))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TomoEntry>) -> Void) {
        let glance = TomoGlance.forWidgets
        // Resting, "Back tomorrow" turns into today's time at midnight, then Tomo wants to play (TomoGlance.timeline).
        let entries = glance.timeline(from: .now).map { TomoEntry(date: $0.date, glance: $0.glance) }
        completion(Timeline(entries: entries, policy: .never))   // the app reloads it when progress changes
    }
}

/// The widget's face for its family (TomoWidgetFace, in TomoCore, so the Mac can render it), on its background.
struct TomoWidgetView: View {
    let glance: TomoGlance
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let face = TomoWidgetFace(glance: glance, family: Self.face(family))
        face.containerBackground(for: .widget) { face.background }
    }

    static func face(_ family: WidgetFamily) -> TomoWidgetFace.Family {
        switch family {
        case .systemMedium: .medium
        case .accessoryRectangular: .rectangular
        case .accessoryCircular: .circular
        case .accessoryInline: .inline
        default: .small
        }
    }
}
