import SwiftUI
import FootballCore

enum FootballTime {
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
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(showDate ? FootballTime.date(match.kickoff) : FootballTime.time(match.kickoff))
                    .font(.caption).monospacedDigit()
                Text(localization.status(match.status, minute: match.minute))
                    .font(.caption).foregroundStyle(match.status.isLive ? Color.accentColor : .secondary)
            }
            .frame(width: showDate ? 92 : 60, alignment: .leading)
            VStack(alignment: .leading, spacing: 7) {
                Text(localization.team(match.home.name))
                Text(localization.team(match.away.name))
            }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 7) {
                Text(match.score.map { String($0.home) } ?? "–")
                Text(match.score.map { String($0.away) } ?? "–")
            }.font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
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
