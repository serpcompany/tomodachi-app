import SwiftUI

// MARK: - The first run's iPhone steps (issue #88)
//
// How Tomo comes to you on the iPhone, following the reference app (#83) screen for screen: a reminder from Tomo on
// the Lock Screen; "Set your rhythm" (how often a reminder may come, with how many times that is in a year); quiet
// hours; "Let words find you", whose button is the only place the iOS notification prompt appears; how to add a
// widget, on the Lock Screen or the Home Screen; and Tomo's Lock Screen card, yes or not now. The flow and its
// choices are in TomoOnboarding; what the reminders do with them is TomoReminders. The sketches of the iPhone's
// screens are drawn here, and the one live Tomo of the flow moves into them (`tomoOffset`). The pages' text grows with
// Dynamic Type (`font`, `textScale`); the sketches are pictures, sized with the hero (`fit`).

enum WidgetTab: Hashable { case lockScreen, homeScreen }

/// Sizes and Tomo's place in the sketches, before they're scaled to the screen (`fit`).
enum PhoneSketches {
    static let notificationHero: CGFloat = 164
    static let notificationTomo: CGFloat = 50
    static let cardHero: CGFloat = 178
    static let cardTomo: CGFloat = 64
    static let phoneHero: CGFloat = 232
    static let phoneX: CGFloat = -40                 // the phone sits left of centre, Tomo beside it

    /// The sketch's width: the screen's, up to 340, before scaling.
    static func width(_ available: CGFloat, fit: CGFloat) -> CGFloat { min(available / max(fit, 0.1), 340) }
    static func notificationSlot(width: CGFloat, fit: CGFloat) -> CGSize {
        CGSize(width: (-Self.width(width, fit: fit) / 2 + 36) * fit, height: 34 * fit)
    }
    static func cardSlot(width: CGFloat, fit: CGFloat) -> CGSize {
        CGSize(width: (-Self.width(width, fit: fit) / 2 + 46) * fit, height: 38 * fit)
    }
    static func besidePhone(fit: CGFloat) -> CGSize { CGSize(width: 88 * fit, height: 56 * fit) }
}

extension TomoOnboardingView {

    // MARK: Hero: the iPhone's screens, sketched

    @ViewBuilder func phoneSketch(in size: CGSize) -> some View {
        let w = PhoneSketches.width(size.width, fit: fit)
        switch step {
        case .visits:
            NotificationSketch(width: w, app: appName, title: reminderLine?.say ?? lang.target.lines.invite ?? "",
                               message: reminderMessage, now: ui("onboarding.sketch.now"))
                .scaleEffect(fit)
        case .lockScreen:
            LockCardSketch(width: w, status: ui("glance.wants"), age: game.age, level: ui("level", ["n": "\(game.level)"]),
                           progress: game.levelProgress)
                .scaleEffect(fit)
        case .widget:
            PhoneScreenSketch(tab: widgetTab, app: appName, age: game.age, level: ui("level", ["n": "\(game.level)"]),
                              status: ui("glance.wants"), progress: game.levelProgress)
                .scaleEffect(fit)
                .offset(x: PhoneSketches.phoneX * fit)
        case .notify:
            Image(systemName: "bell.fill")
                .font(.system(size: 30 * fit, weight: .bold))
                .foregroundStyle(Paint.accent)
                .symbolEffect(.wiggle, options: .repeating)
                .offset(x: 64 * fit, y: -36 * fit)
        case .login:
            Image(systemName: "sunrise.fill")
                .font(.system(size: 30 * fit, weight: .bold))
                .foregroundStyle(Paint.accent)
                .symbolEffect(.breathe, options: .repeating)
                .offset(x: 66 * fit, y: -34 * fit)
        case .quiet:
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 28 * fit, weight: .bold))
                .foregroundStyle(Color(hex: "#C4B5FD"))
                .symbolEffect(.breathe, options: .repeating)
                .offset(x: -66 * fit, y: -34 * fit)
        default:
            EmptyView()
        }
    }

    /// Which how-to the widget step shows.
    var widgetTab: WidgetTab { model.widgetOnHomeScreen ? .homeScreen : .lockScreen }

    private var appName: String { TomoIdentity.appName }
    private var reminderLine: TargetPack.SpokenLine? { lang.target.reminderLines(age: game.stage).first }
    private var reminderMessage: String {
        let status = ui("glance.new")
        guard let line = reminderLine else { return status }
        return ui("reminder.body", ["line": line.translation(lang.learner.id), "status": status])
    }

    // MARK: Pages

    var phoneVisitsPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("onboarding.visits.title")
            bodyText(ui("onboarding.visits.phone.body"))
            VStack(alignment: .leading, spacing: 10) {
                row(icon: "bell.badge.fill", ui("onboarding.visits.phone.notify"))
                row(icon: "lock.iphone", ui("onboarding.visits.phone.lock"))
                row(icon: "moon.zzz.fill", ui("onboarding.visits.phone.quiet"))
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var phoneRhythmPage: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("onboarding.rhythm.title")
            bodyText(ui("onboarding.rhythm.phone.body"))
            VStack(spacing: 6) {
                ForEach(TomoReminders.choices.indices, id: \.self) { i in
                    let c = TomoReminders.choices[i]
                    RhythmRow(title: ui("reminders.every.\(c.key)"), tag: ui("reminders.tag.\(c.key)"),
                              selected: model.reminders.every == c.every, height: 36 + 6 * fit, scale: textScale) {
                        model.reminders.every = c.every
                    }
                }
            }
            .padding(.top, 2)
            yearPanel.padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The reference's "4,745 words in the next year": how many times Tomo can find you, at most.
    private var yearPanel: some View {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: lang.learner.id)
        let year = f.string(from: NSNumber(value: TomoReminders.perDay(model.reminders) * 365)) ?? ""
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(year).font(.system(size: 26 * headingScale, weight: .heavy, design: .rounded)).foregroundStyle(Paint.accent)
                    .contentTransition(.numericText())
                    .lineLimit(1).fixedSize()
                Text(ui("onboarding.rhythm.year")).font(font(13, .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(TomoReminders.summary(model.reminders)).font(font(12)).foregroundStyle(Paint.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paint.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        .animation(.easeInOut(duration: 0.25), value: model.reminders.every)
    }

    /// Quiet hours: a switch, like Settings', then the times. Off (from = until, as the learner may have saved them)
    /// reads as off, never as a span from midnight to midnight; turning it on brings back the learner's saved hours,
    /// or the usual 9 PM to 8 AM. The flow saves them only if the learner changed them (TomoOnboarding.setQuietHours,
    /// quietHoursToSave).
    var quietPage: some View {
        let on = model.reminders.hasQuietHours
        return VStack(alignment: .leading, spacing: 12) {
            title("onboarding.quiet.title")
            bodyText(ui(isPhone ? "onboarding.quiet.body" : "onboarding.quiet.body.mac"))
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(ui(isPhone ? "reminders.settings.quietOn" : "reminders.settings.quietOn.mac"))
                        .font(font(15, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Toggle(ui(isPhone ? "reminders.settings.quietOn" : "reminders.settings.quietOn.mac"),
                           isOn: Binding(get: { model.reminders.hasQuietHours }, set: { model.setQuietHours($0) }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Paint.accent)
                }
                if on {
                    HStack(spacing: Self.timesSpacing) {
                        timeBox(ui(Self.timeKeys.from), minutes: $model.reminders.quietFrom)
                        timeBox(ui(Self.timeKeys.until), minutes: $model.reminders.quietUntil)
                    }
                    .transition(.opacity)
                }
            }
            .padding(Self.quietCardPadding)
            .background(Paint.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08)))
            Text(ui(on ? "onboarding.quiet.note" : isPhone ? "onboarding.quiet.off" : "onboarding.quiet.off.mac"))
                .font(font(13)).foregroundStyle(Paint.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.25), value: on)
    }

    /// The quiet hours' two times share their card (`quietCardPadding` inside it, `timesSpacing` between), each under
    /// its label (`timeLabel`). TomoLargeTextCheck measures the labels with these.
    static let timeKeys = (from: "onboarding.quiet.from", until: "onboarding.quiet.until")
    static let timeLabel = OneLineLabel(size: 11, weight: .heavy, capitals: true, kerning: 1)
    static let quietCardPadding: CGFloat = 14, timesSpacing: CGFloat = 12

    /// A time and its label. The picker is the system's: it follows Dynamic Type up to the first run's largest size
    /// (`largestType`), as the label does, so it never outgrows it (#246).
    private func timeBox(_ label: String, minutes: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Self.timeLabel.line(label, scale: textScale).foregroundStyle(Paint.faint)
            DatePicker(label, selection: TomoReminders.timeOfDay(minutes), displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
                .environment(\.locale, tomoClockLocale(lang.learner.id))
                .colorScheme(.dark)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var notifyPage: some View {
        let s = model.reminders
        return VStack(alignment: .leading, spacing: 12) {
            title("onboarding.notify.title")
            bodyText(ui("onboarding.notify.body", ["every": ui("reminders.phrase." + TomoReminders.key(for: s.every))]))
            VStack(alignment: .leading, spacing: 10) {
                if s.hasQuietHours {
                    row(icon: "moon.zzz.fill", ui("onboarding.notify.quiet", ["from": TomoReminders.clock(s.quietFrom),
                                                                             "until": TomoReminders.clock(s.quietUntil)]))
                }
                // Only Tomo's reminders come; nothing about streaks or guilt (#153: the rule is no growing to-do count)
                row(icon: "hand.raised.fill", ui("onboarding.notify.onlyTomo"))
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var widgetPage: some View {
        let tab = widgetTab == .lockScreen ? "lock" : "home"
        return VStack(alignment: .leading, spacing: 10) {
            title("onboarding.widget.title")
            HStack(spacing: Self.tabsSpacing) {
                tabButton(ui("onboarding.widget.tab.lock"), .lockScreen)
                tabButton(ui("onboarding.widget.tab.home"), .homeScreen)
            }
            .padding(Self.tabsPadding)
            .background(Paint.card, in: Capsule())
            VStack(alignment: .leading, spacing: 7) {
                ForEach(1...3, id: \.self) { n in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(n)").font(font(12, .heavy, design: .rounded))
                            .foregroundStyle(Paint.accent)
                            .frame(width: 20 * textScale, height: 20 * textScale)
                            .background(Paint.accent.opacity(0.16), in: Circle())
                        Text(ui("onboarding.widget.\(tab).\(n)")).font(font(14)).foregroundStyle(Paint.soft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .id(tab)
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.25), value: widgetTab)
    }

    /// The widget's two tabs share the column in a capsule (`tabsPadding` inside it, `tabsSpacing` between), each title
    /// (`tabLabel`, an `onboarding.widget.tab.*` key) inset `tabInset` from its tab's sides. TomoLargeTextCheck measures
    /// the titles with these.
    static let tabLabel = OneLineLabel(size: 13, weight: .bold, design: .rounded)
    static let tabsPadding: CGFloat = 3, tabsSpacing: CGFloat = 4, tabInset: CGFloat = 6

    private func tabButton(_ label: String, _ tab: WidgetTab) -> some View {
        Button { model.widgetOnHomeScreen = tab == .homeScreen } label: {
            Self.tabLabel.line(label, scale: textScale)
                .padding(.horizontal, Self.tabInset)
                .foregroundStyle(widgetTab == tab ? Color(hex: "#211A05") : Paint.soft)
                .frame(maxWidth: .infinity).frame(height: 14 + 16 * textScale)
                .background(widgetTab == tab ? Paint.accent : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Mac: "Let Tomo find you" is opening Tomodachi at login. The reason first, then the switch, on but shown. A Debug
    /// build has no switch (`offersLogin`, #54): the card says it never opens at login.
    var loginPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("onboarding.login.title")
            bodyText(ui("onboarding.login.body"))
            Group {
                if model.offersLogin {
                    HStack {
                        Text(ui("onboarding.login.toggle")).font(font(15, .semibold))
                        Spacer(minLength: 8)
                        Toggle(ui("onboarding.login.toggle"), isOn: $model.openAtLogin)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(Paint.accent)
                    }
                } else {
                    Text(ui("login.debug")).font(font(14)).foregroundStyle(Paint.soft)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Paint.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08)))
            if model.offersLogin {
                Text(ui("onboarding.login.note")).font(font(13)).foregroundStyle(Paint.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var lockScreenPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("onboarding.lock.title")
            bodyText(ui("onboarding.lock.body"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Sketches (drawn live; Tomo itself is the flow's one TomoBlobView, moved into place)

/// The time on a Lock Screen, big.
private struct LockTime: View {
    var size: CGFloat = 54
    var body: some View {
        TimelineView(.everyMinute) { t in
            Text(t.date, format: .dateTime.hour().minute())   // clock-ok: the phone's own Lock Screen clock, drawn
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.88))
        }
    }
}

/// A notification from Tomo on the Lock Screen. Tomo sits on the app icon's spot (`PhoneSketches.notificationSlot`).
private struct NotificationSketch: View {
    let width: CGFloat
    let app: String
    let title: String
    let message: String
    let now: String

    var body: some View {
        ZStack {
            LockTime().offset(y: -46)
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 11)
                    .fill(LinearGradient(colors: [Color(hex: "#7DD3FC"), Color(hex: "#38BDF8")], startPoint: .top, endPoint: .bottom))
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(app).font(.system(size: 13, weight: .semibold))
                        Spacer(minLength: 4)
                        Text(now).font(.system(size: 12)).foregroundStyle(Paint.faint)
                    }
                    Text(title).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Text(message).font(.system(size: 13)).foregroundStyle(Paint.soft).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(.horizontal, 14)
            .frame(width: width, height: 76)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color.white.opacity(0.13)))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.1)))
            .offset(y: 34)
        }
    }
}

/// Tomo's Lock Screen card (the Live Activity): what's waiting, age and level, the bar, and ▶.
private struct LockCardSketch: View {
    let width: CGFloat
    let status: String
    let age: String
    let level: String
    let progress: Double

    var body: some View {
        ZStack {
            LockTime().offset(y: -52)
            HStack(spacing: 12) {
                Color.clear.frame(width: 64, height: 64)            // Tomo's spot
                VStack(alignment: .leading, spacing: 6) {
                    Text(status).font(.system(size: 14, weight: .bold)).lineLimit(2).minimumScaleFactor(0.8)
                    HStack(spacing: 6) {
                        Text(age).font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(hex: "#FFD9A8"))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color(hex: "#4A3424"), in: Capsule())
                        Text(level).font(.system(size: 11, weight: .semibold)).foregroundStyle(Paint.soft)
                    }
                    TomoGrowthBar(progress: progress, standing: progress,
                                  colors: [Color(hex: "#FFE68C"), Color(hex: "#34D399")])
                        .frame(height: 5)
                }
                Circle().fill(Paint.accent).frame(width: 42, height: 42)
                    .overlay(Image(systemName: "play.fill").font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(hex: "#211A05")))
            }
            .padding(.horizontal, 14)
            .frame(width: width, height: 100)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color.black.opacity(0.45)))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.12)))
            .offset(y: 38)
        }
    }
}

/// A small iPhone showing where the widget goes: under the time on the Lock Screen, or on the Home Screen. The
/// Home Screen widget shows the mascot, like the real one, drawn live.
private struct PhoneScreenSketch: View {
    let tab: WidgetTab
    let app: String
    let age: String
    let level: String
    let status: String
    let progress: Double
    @State private var pulse = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28)
                .fill(LinearGradient(colors: [Color(hex: "#4C3A8F"), Color(hex: "#25407A"), Color(hex: "#101C36")],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 28).stroke(Color.white.opacity(0.3), lineWidth: 2)
            Capsule().fill(Color.black).frame(width: 44, height: 13).offset(y: -100)
            if tab == .lockScreen { lockScreen } else { homeScreen }
        }
        .frame(width: 140, height: 228)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    private var ring: some View {
        RoundedRectangle(cornerRadius: 12)
            .stroke(Paint.accent, lineWidth: 2)
            .opacity(pulse ? 0.95 : 0.25)
            .scaleEffect(pulse ? 1.06 : 1)
    }

    private var lockScreen: some View {
        ZStack {
            LockTime(size: 32).offset(y: -62)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(age) · \(level)").font(.system(size: 9, weight: .bold, design: .rounded))
                TomoGrowthBar(progress: progress, standing: progress, colors: [Color.white, Color.white], gap: 2)
                    .frame(height: 3)
                Text(status).font(.system(size: 8, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(6)
            .frame(width: 104, height: 42)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.18)))
            .overlay(ring)
            .offset(y: -22)
        }
    }

    private var homeScreen: some View {
        ZStack {
            VStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 10) {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.17)).frame(width: 20, height: 20)
                        }
                    }
                }
            }
            .offset(y: -48)
            HStack(spacing: 6) {
                TomoBlobView(state: .idle, growth: 0, look: .mascot, material: .classic).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app).font(.system(size: 9, weight: .bold, design: .rounded))
                    Text(status).font(.system(size: 8, weight: .semibold)).foregroundStyle(Paint.soft)
                        .lineLimit(2).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .frame(width: 116, height: 54)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: "#12202A")))
            .overlay(ring)
            .offset(y: 46)
        }
    }
}
