import ActivityKit
import AppIntents
import SwiftUI
import TomoCore
import WidgetKit

// MARK: - Tomo on the Lock Screen and in the Dynamic Island (issue #52)
//
// Two rows beside Tomo, saying what it's doing and never how many words are waiting (decisions.md, 2026-10-11).
// Ready: "Tomo wants to play" over its age, level and experience bar, and a round Play button at the edge; the card,
// Tomo's glow and the Dynamic Island's rim light amber, as small Tomo does on the Mac (TomoMoment.waiting). Play opens
// one round right on the card: Tomo's word and its choices (TomoVisitActivity.swift); Tomo reacts, the card lights
// the answer's moment (green for a win, blue for practice), and a few seconds after a right answer the card invites
// again. Not yet: Tomo sleeps, unlit, and the first row says when it's back in the app's own line ("Back at 10:12",
// TomoGlance.back, on the person's clock; a ticking countdown there would lose its seconds on the Lock Screen, which
// shows "9:--"). That line never says "tomorrow" (TomoGlance.backLine, #320), so it's right after midnight with no
// redraw. It draws the glance as it stands when iOS draws it (TomoGlance.onTheCard). Tomo moves everywhere here
// (TomoMovingMascot); each update also swaps its pose with a short transition. The compact Dynamic Island keeps Tomo's
// call ("あそぼ！").
// Tapping anywhere else opens the app.

struct TomoVisitLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TomoVisitAttributes.self) { context in
            Group {
                if let round = shownRound(context) {
                    TomoRoundCard(glance: glance(context), round: round)
                } else {
                    TomoCardView(glance: glance(context), ready: isReady(context))
                }
            }
            .padding(14)
            .activityBackgroundTint(TomoGlanceLight.wash(Color(red: 0.06, green: 0.09, blue: 0.11), light(context)))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let g = glance(context), ready = isReady(context), round = shownRound(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if let round { TomoRoundMascot(glance: g, round: round, size: 64) }
                    else { TomoMovingMascot(glance: g, ready: ready, size: 64) }
                }
                DynamicIslandExpandedRegion(.center) {
                    if let round { TomoRoundLine(round: round) } else { TomoCardText(glance: g, ready: ready) }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if round == nil && ready { TomoPlayButton(glance: g, size: 44) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let round { TomoRoundChoices(round: round) }
                }
            } compactLeading: {
                TomoMovingMascot(glance: g, ready: ready, size: 26)
            } compactTrailing: {
                if ready {
                    Text(g.invite).font(.system(size: 13, weight: .bold, design: .rounded)).lineLimit(1)
                } else if let next = g.nextDue {
                    Text(timerInterval: Date.now...max(next, .now), countsDown: true)
                        .font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                        .frame(maxWidth: 56)
                }
            } minimal: {
                TomoMovingMascot(glance: g, ready: ready, size: 24)
            }
            .keylineTint(light(context)?.color)
        }
    }

    /// The card as iOS draws it now (`TomoGlance.onTheCard`): the app's glance as it stands now, so from `nextDue` on
    /// Tomo wants to play, and whether it's ready to play. iOS draws the card when the app updates it and at its stale
    /// date, `nextDue` (TomoLiveVisit). `check-swift-text.mjs` holds the card to reading its glance only here.
    private func card(_ context: ActivityViewContext<TomoVisitAttributes>) -> (glance: TomoGlance, ready: Bool) {
        context.state.glance.onTheCard(at: .now, stale: context.isStale, round: context.state.round != nil)
    }

    private func glance(_ context: ActivityViewContext<TomoVisitAttributes>) -> TomoGlance { card(context).glance }

    /// The moment's light, as on the Mac: a round's answer (a win or practice), else amber while Tomo wants to play.
    private func light(_ context: ActivityViewContext<TomoVisitAttributes>) -> TomoMoment? {
        if let round = shownRound(context) { return round.light }
        return isReady(context) ? .waiting : nil
    }

    /// The round on the card, until its stale date: a few seconds after a right answer, or an abandoned round.
    private func shownRound(_ context: ActivityViewContext<TomoVisitAttributes>) -> TomoVisitAttributes.CardRound? {
        context.isStale ? nil : context.state.round
    }

    /// Something is waiting, or the next words have come due since the last update (`card`).
    private func isReady(_ context: ActivityViewContext<TomoVisitAttributes>) -> Bool { card(context).ready }
}

struct TomoCardView: View {
    let glance: TomoGlance
    let ready: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            TomoMovingMascot(glance: glance, ready: ready, size: 84)
                .background { TomoGlanceLight.glow(ready ? .waiting : nil, size: 84) }
            TomoCardText(glance: glance, ready: ready)
            if ready { TomoPlayButton(glance: glance, size: 52) }
        }
        .foregroundStyle(.white)
    }
}

/// Opens one round on the card (TomoPlayIntent, run by the app): a round play button at the card's edge.
struct TomoPlayButton: View {
    let glance: TomoGlance
    let size: CGFloat

    var body: some View {
        Button(intent: TomoPlayIntent()) {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(Color(red: 0.12, green: 0.09, blue: 0.02))
                .offset(x: size * 0.04)                      // the triangle looks centered a little right
                .frame(width: size, height: size)
                .background(Color(red: 1, green: 0.8, blue: 0.3), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(glance.play)
    }
}

/// A round on the card: Tomo, what it says, and the choices (or, after a right answer, what it meant).
struct TomoRoundCard: View {
    let glance: TomoGlance
    let round: TomoVisitAttributes.CardRound

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            TomoRoundMascot(glance: glance, round: round, size: 72)
            VStack(alignment: .leading, spacing: 8) {
                TomoRoundLine(round: round)
                TomoRoundChoices(round: round)
            }
        }
        .foregroundStyle(.white)
    }
}

/// Tomo asking (moving), or reacting to the answer: a hop for a right one, a shake-off for a miss.
struct TomoRoundMascot: View {
    let glance: TomoGlance
    let round: TomoVisitAttributes.CardRound
    let size: CGFloat

    var body: some View {
        Group {
            if let right = round.right {
                TomoBlobStill(state: right ? .finished : .error, emote: right ? .happy : nil,
                              growth: CGFloat(TomoMovingMascot.fontAge(glance)))
                    .frame(width: size, height: size)
            } else {
                TomoMovingMascot(glance: glance, ready: true, size: size)
            }
        }
        .id(round.right)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}

/// What Tomo says, and the result once answered ("Win +1", "Miss"), in its moment's colour (a miss has none: red).
struct TomoRoundLine: View {
    let round: TomoVisitAttributes.CardRound

    var body: some View {
        HStack(spacing: 8) {
            Text(round.say)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            if let result = round.result {
                Text(result)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((round.light?.color ?? Color(red: 0.96, green: 0.31, blue: 0.37)).opacity(0.4),
                                in: Capsule())
                    .transition(.scale.combined(with: .opacity))
            }
        }
    }
}

/// The choices as buttons (TomoAnswerIntent); after a right answer, the reading and meaning instead.
struct TomoRoundChoices: View {
    let round: TomoVisitAttributes.CardRound

    var body: some View {
        if round.right == true, let note = round.note {
            Text(note)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.8))
                .lineLimit(2).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                ForEach(round.choices, id: \.id) { choice in
                    Button(intent: TomoAnswerIntent(choice: choice.id)) {
                        Group {
                            if let emoji = choice.emoji {
                                Text(emoji).font(.system(size: 26))
                            } else {
                                Text(choice.label ?? "")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .lineLimit(2).minimumScaleFactor(0.6)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(choice.id == round.picked ? Color.red.opacity(0.35) : Color.white.opacity(0.1),
                                    in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Two rows: what Tomo's doing ("Tomo wants to play", in amber; until it's back, "Back at 10:12"), then its age, level
/// and experience bar.
struct TomoCardText: View {
    let glance: TomoGlance
    let ready: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if ready {
                    Text(glance.waiting ? glance.status : glance.statusLater)
                        .foregroundStyle(TomoMoment.waiting.color)
                        .contentTransition(.opacity)
                } else {
                    // The app's own line, written by the app on the person's clock (TomoGlance.line, its `back`): never
                    // a time formatted here, which iOS would put on another clock.
                    Text(glance.line)
                        .foregroundStyle(Color.white.opacity(0.8))
                }
            }
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 8) {
                Text(glance.age)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 1, green: 0.85, blue: 0.66))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Color(red: 0.29, green: 0.2, blue: 0.14), in: Capsule())
                Text(glance.level)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.7))
                ProgressView(value: min(max(glance.progress, 0), 1))
                    .tint(Color(red: 0.55, green: 0.85, blue: 0.45))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Xcode canvas previews: the Lock Screen card and each Dynamic Island shape, ready and waiting

#if DEBUG
@MainActor
private func previewGlance(waiting: Bool) -> TomoGlance {
    let ui = TomoLanguages.shared.learner, target = TomoLanguages.shared.target
    var g = TomoGlance(growth: 1, age: target.ageLabel(3), level: ui("level", ["n": "12"]), progress: 0.4,
                       waiting: false, status: "", nextDue: nil,
                       statusLater: ui(TomoGlance.state(somethingCounts: true).status),
                       about: ui("glance.about"), invite: target.lines.invite ?? target.lines.practice,
                       back: nil, play: ui("glance.play"), updated: .now.addingTimeInterval(-30 * 60))
    g.set(counts: waiting, until: TomoClock.now.addingTimeInterval(95 * 60), .shared)
    return g
}

/// The first picture round in the pack.
@MainActor
private var previewRound: TomoVisitAttributes.CardRound? {
    let rounds = TomoLanguages.shared.target.levels.flatMap { $0.rounds ?? [] }
    guard let r = rounds.first(where: { $0.choices != nil }), let choices = r.choices else { return nil }
    return .init(say: r.say, choices: choices.map { .init(id: $0, emoji: $0, label: nil) })
}

#Preview("Lock Screen", as: .content, using: TomoVisitAttributes()) {
    TomoVisitLiveActivity()
} contentStates: {
    TomoVisitAttributes.ContentState(glance: previewGlance(waiting: true))
    TomoVisitAttributes.ContentState(glance: previewGlance(waiting: false))
    TomoVisitAttributes.ContentState(glance: previewGlance(waiting: true), round: previewRound)
}

#Preview("Island, expanded", as: .dynamicIsland(.expanded), using: TomoVisitAttributes()) {
    TomoVisitLiveActivity()
} contentStates: {
    TomoVisitAttributes.ContentState(glance: previewGlance(waiting: true))
    TomoVisitAttributes.ContentState(glance: previewGlance(waiting: false))
}

#Preview("Island, compact", as: .dynamicIsland(.compact), using: TomoVisitAttributes()) {
    TomoVisitLiveActivity()
} contentStates: {
    TomoVisitAttributes.ContentState(glance: previewGlance(waiting: true))
    TomoVisitAttributes.ContentState(glance: previewGlance(waiting: false))
}

#Preview("Island, minimal", as: .dynamicIsland(.minimal), using: TomoVisitAttributes()) {
    TomoVisitLiveActivity()
} contentStates: {
    TomoVisitAttributes.ContentState(glance: previewGlance(waiting: true))
}
#endif
