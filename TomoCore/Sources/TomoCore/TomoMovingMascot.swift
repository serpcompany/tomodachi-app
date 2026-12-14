import SwiftUI

// MARK: - The mascot moving where iOS only shows still pictures (Lock Screen, Dynamic Island, Home Screen)
//
// iOS draws a widget or Live Activity once and only keeps its timers ticking. So Tomo is a timer counting
// seconds, set in a font whose digits 0–9 are ten frames of Tomo's own drawing (TOMO_RENDER_CARD_FRAMES on
// the Mac app, packed by ios-demo/scripts/make-frame-font.py into the widget extension's
// Widgets/Fonts/Tomo<Ready|Sleep><age>.ttf; the extension registers them, and TOMO_RENDER_WIDGETS on the Mac). Only
// the timer's last digit shows, so Tomo changes pose once a second and loops every ten seconds.
// decisions-2026-10-06.md. A font is made ahead of time, so it can't be each learner's own Tomo: these
// places show the Tomodachi mascot (`TomoLook.mascot`) at the learner's age, up to 3さい (2026-10-07).

public struct TomoMovingMascot: View {
    let glance: TomoGlance
    /// Something is waiting: Tomo asks over. Otherwise it sleeps until the next words.
    let ready: Bool
    let size: CGFloat

    public init(glance: TomoGlance, ready: Bool, size: CGFloat) { self.glance = glance; self.ready = ready; self.size = size }

    private var font: String { "Tomo\(ready ? "Ready" : "Sleep")\(Self.fontAge(glance))" }

    /// The age step the fonts go up to (0…2); older Tomos show the 3さい mascot.
    public static func fontAge(_ glance: TomoGlance) -> Int { min(max(Int(glance.growth.rounded()), 0), 2) }

    public var body: some View {
        Text(timerInterval: glance.updated...Date.distantFuture, countsDown: false)
            .font(.custom(font, size: size))
            .contentTransition(.identity)
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
            // Wide enough for "12:00:00" (the colon takes no room), then clipped to the last digit.
            .frame(width: size * 8, alignment: .trailing)
            .frame(width: size, height: size, alignment: .trailing)
            .clipped()
            .id(ready)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}
