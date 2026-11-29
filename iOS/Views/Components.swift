import SwiftUI
import FootballCore

enum FootballTime {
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
    @ScaledMetric(relativeTo: .subheadline) private var centerWidth = 64
    var body: some View {
        HStack(spacing: 5) {
            teamLabel(match.home, home: true)
            TeamCrest(team: match.home)
            VStack(spacing: 2) {
                if showDate {
                    Text(FootballTime.day(match.kickoff)).font(.caption2).foregroundStyle(.secondary)
                }
                Text(resultText)
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(localization.status(match.status, minute: match.minute))
                    .font(.caption2)
                    .foregroundStyle(match.status.isLive ? Color(uiColor: .systemGreen) : .secondary)
            }
            .frame(width: centerWidth)
            TeamCrest(team: match.away)
            teamLabel(match.away, home: false)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 54)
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
            .font(.subheadline)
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
