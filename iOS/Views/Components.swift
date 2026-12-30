import SwiftUI
import FootballCore

enum FootballTime {
    static func historyDay(_ date: Date) -> String { formatted(date, pattern: "yyyy年M月d日") }
    static func day(_ date: Date) -> String { formatted(date, pattern: "M月d日") }
    static func time(_ date: Date) -> String { formatted(date, pattern: "HH:mm") }
    static func date(_ date: Date) -> String { formatted(date, pattern: "M月d日 HH:mm") }
    private static func formatted(_ date: Date, pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.timeZone = FootballCalendar.calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
@MainActor
struct MockNotice: View {
    var body: some View {
        Text("演示数据 · 非真实赛况 · 北京时间")
            .font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal).padding(.vertical, 6)
    }
}
@MainActor
struct MatchRow: View {
    let match: FootballMatch
    let localization: FootballEntityLocalization
    var showDate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var centerWidth: CGFloat = 70
    var body: some View {
        HStack(spacing: 5) {
            teamLabel(match.home, home: true)
            TeamCrest(team: match.home, size: 31)
            VStack(spacing: 2) {
                if showDate {
                    Text(FootballTime.day(match.kickoff)).font(.caption2).foregroundStyle(.secondary)
                }
                Text(resultText)
                    .font(.title2.weight(.regular)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: resultText)
                Text(localization.status(match.status, minute: match.minute))
                    .font(.caption2)
                    .foregroundStyle(match.status.isLive ? Color(uiColor: .systemGreen) : .secondary)
            }
            .frame(width: centerWidth)
            TeamCrest(team: match.away, size: 31)
            teamLabel(match.away, home: false)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 74)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var resultText: String {
        if match.status == .scheduled { return FootballTime.time(match.kickoff) }
        if let score = match.score { return "\(score.home) - \(score.away)" }
        return "–"
    }

    private func teamLabel(_ team: Team, home: Bool) -> some View {
        Text(localization.team(team.name))
            .font(.callout.weight(.medium)).minimumScaleFactor(0.8)
            .multilineTextAlignment(home ? .trailing : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: home ? .trailing : .leading)
    }
}
@MainActor
struct ErrorRow: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        HStack { Text(message).font(.footnote); Spacer(); Button("重试", action: retry) }
            .foregroundStyle(.secondary)
    }
}
@MainActor
struct LoadingOrEmpty: View {
    let loading: Bool
    let title: String
    let message: String
    var body: some View {
        if loading { ProgressView("加载中").frame(maxWidth: .infinity).padding() }
        else { ContentUnavailableView(title, systemImage: "sportscourt", description: Text(message)) }
    }
}


// In-place feedback must not replace a readable result or change scroll position.
@MainActor
struct ScoreUpdateBadge: View {
    let title: String

    var body: some View {
        Text(title).lineLimit(1).minimumScaleFactor(0.75)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("score-refresh-in-place")
    }
}

// Layout-shaped placeholders are decorative, never sample scores or tappable rows.
@MainActor
struct ScoreLoadingCard: View {
    let title: String
    var showsLeague = true
    var rows = 3
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 54
    @ScaledMetric(relativeTo: .subheadline) private var dot: CGFloat = 19

    var body: some View {
        VStack(spacing: 0) {
            ScoreUpdateBadge(title: title)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 14)
            if showsLeague {
                bar(88).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 9).accessibilityHidden(true)
            }
            ForEach(0..<rows, id: \.self) { _ in
                Divider().padding(.horizontal, 12)
                HStack(spacing: 8) {
                    bar(nil)
                    Circle().fill(fill).frame(width: dot, height: dot)
                    bar(39).frame(width: 57)
                    Circle().fill(fill).frame(width: dot, height: dot)
                    bar(nil)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: rowHeight)
                .accessibilityHidden(true)
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityIdentifier("score-loading-card")
        .transition(.opacity)
    }

    private var fill: Color { Color(uiColor: .tertiarySystemFill) }

    private func bar(_ width: CGFloat?) -> some View {
        Capsule().fill(fill).frame(width: width, height: 8)
    }
}

enum QuietStyle {
    static let forest = Color(red: 0.015, green: 0.43, blue: 0.30)
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.42, green: 0.87, blue: 0.73, alpha: 1)
            : UIColor(red: 0.015, green: 0.43, blue: 0.30, alpha: 1)
    })
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGroupedBackground
            : UIColor(red: 0.958, green: 0.970, blue: 0.978, alpha: 1)
    })
}

private struct QuietSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            content.background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.thinMaterial, in: shape)
        }
    }
}

extension View {
    func quietSurface(_ radius: CGFloat) -> some View {
        modifier(QuietSurface(radius: radius))
    }
}

struct QuietSky: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            if scheme == .light {
                LinearGradient(colors: [Color.cyan.opacity(0.075), Color.blue.opacity(0.018), Color.cyan.opacity(0.065)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color.mint.opacity(0.16), .clear], center: .topTrailing, startRadius: 0, endRadius: 230)
                RadialGradient(colors: [Color.mint.opacity(0.12), .clear], center: .bottomLeading, startRadius: 0, endRadius: 190)
            }
        }.allowsHitTesting(false)
    }
}

struct QuietMasthead<Action: View>: View {
    @ViewBuilder let action: () -> Action
    var body: some View {
            HStack(spacing: 7) {
                Image(systemName: "soccerball").font(.title.bold()).foregroundStyle(QuietStyle.accent)
                Text("静球").font(.system(size: 26, weight: .heavy)).italic().tracking(1).fixedSize(horizontal: true, vertical: false)
                ViewThatFits(in: .horizontal) {
                    Text("QuietFootball").font(.system(size: 15, weight: .semibold, design: .rounded))
                        .italic().fixedSize()
                    Text("QF").font(.subheadline.bold()).italic().fixedSize()
                    Color.clear.frame(width: 0, height: 1)
                }
                Spacer(minLength: 2)
                action()
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(minHeight: 44)
            .padding(.horizontal, 16).padding(.vertical, 5)
    }
}

private struct QuietPageEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var presented = false
    func body(content: Content) -> some View {
        content
            .opacity(presented || reduced ? 1 : 0.86)
            .offset(y: presented || reduced ? 0 : 5)
            .onAppear {
                withAnimation(reduced ? nil : .easeOut(duration: 0.19)) { presented = true }
            }
            .onDisappear { presented = false }
    }
}
extension View {
    func quietEntrance() -> some View { modifier(QuietPageEntrance()) }
}
