import Foundation

public struct FootballEntityLocalization: Sendable {
    private let teamChineseNames: [Int: String]
    private let playerChineseNames: [Int: String]
    private let preferOfficialTeamName: Bool
    public init(teamChineseNames: [Int: String] = [:], playerChineseNames: [Int: String] = [:], preferOfficialTeamName: Bool = false) {
        self.preferOfficialTeamName = preferOfficialTeamName
        self.teamChineseNames = teamChineseNames; self.playerChineseNames = playerChineseNames
    }
    private func nonempty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }
    public func team(_ name: FootballEntityName) -> String {
        nonempty(teamChineseNames[name.id]) ?? nonempty(name.zhHansName) ?? (preferOfficialTeamName ? nonempty(name.officialName) : nil) ?? "球队 #\(name.id)"
    }
    public func player(_ player: Player) -> String {
        nonempty(playerChineseNames[player.id]) ?? nonempty(player.zhHansName) ?? player.officialName
    }
    public func league(_ id: LeagueID) -> String {
        switch id {
        case .premierLeague: return "英超"
        case .laLiga: return "西甲"
        case .bundesliga: return "德甲"
        case .serieA: return "意甲"
        case .ligue1: return "法甲"
        }
    }
    public func status(_ status: MatchStatus, minute: Int?) -> String {
        switch status {
        case .scheduled: return "未开始"
        case .firstHalf, .secondHalf: return minute.map { "\($0)′" } ?? "进行中"
        case .halfTime: return "中场" + (minute.map { " \($0)′" } ?? "")
        case .extraTime: return "加时" + (minute.map { " \($0)′" } ?? "")
        case .penalties: return "点球大战" + (minute.map { " \($0)′" } ?? "")
        case .finished: return "已结束"
        case .postponed: return "已推迟"
        case .cancelled: return "已取消"
        case .suspended: return "已中断"
        case .unknown: return "状态待确认"
        }
    }
    public func position(_ value: Position) -> String {
        switch value {
        case .goalkeeper: return "门将"
        case .defender: return "后卫"
        case .midfielder: return "中场"
        case .forward: return "前锋"
        case .unknown: return "位置待定"
        }
    }
    public func event(_ value: EventKind) -> String {
        switch value {
        case .goal: return "进球"
        case .yellowCard: return "黄牌"
        case .redCard: return "红牌"
        case .substitution: return "换人"
        }
    }
    public func statistic(_ value: StatisticKind) -> String {
        switch value {
        case .possession: return "控球率 %"
        case .shots: return "射门"
        case .shotsOnTarget: return "射正"
        case .corners: return "角球"
        case .fouls: return "犯规"
        }
    }
}
