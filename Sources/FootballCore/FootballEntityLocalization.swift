import Foundation

public struct FootballEntityLocalization: Sendable {
    private let teamChineseNames: [Int: String]
    private let playerChineseNames: [Int: String]
    public init(teamChineseNames: [Int: String] = [:], playerChineseNames: [Int: String] = [:]) {
        self.teamChineseNames = teamChineseNames; self.playerChineseNames = playerChineseNames
    }
    private func nonempty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }
    public func team(_ name: FootballEntityName) -> String {
        nonempty(teamChineseNames[name.id]) ?? nonempty(name.zhHansName) ?? nonempty(name.shortName) ?? "球队 #\(name.id)"
    }
    public func filterTeams(_ teams: [Team], matching query: String) -> [Team] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return teams }
        return teams.filter { club in
            [team(club.name), club.name.officialName, club.name.shortName].compactMap { $0 }.contains { name in
                name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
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
        case .championsLeague: return "欧冠"
        case .chineseSuperLeague: return "中超"
        case .chineseFACup: return "中国足协杯"
        }
    }
    public func status(_ status: MatchStatus, minute: Int?) -> String {
        switch status {
        case .scheduled: return "未开始"
        case .unknown: return "状态待确认"
        case .inPlay, .firstHalf, .secondHalf: return minute.map { "\($0)′" } ?? "进行中"
        case .halfTime: return "中场"
        case .extraTime: return "加时" + (minute.map { " \($0)′" } ?? "")
        case .penalties: return "点球大战"
        case .finished: return "已结束"
        case .postponed: return "已推迟"
        case .cancelled: return "已取消"
        case .suspended: return "已中断"
        }
    }
    public func position(_ value: Position) -> String {
        switch value {
        case .goalkeeper: return "门将"
        case .defender: return "后卫"
        case .midfielder: return "中场"
        case .forward: return "前锋"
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
        case .possession: return "控球率"
        case .shots: return "射门"
        case .shotsOnTarget: return "射正"
        case .corners: return "角球"
        case .fouls: return "犯规"
        case .offsides: return "越位"
        case .yellowCards: return "黄牌"
        case .passes: return "传球"
        case .passAccuracy: return "传球成功率"
        }
    }
}

extension FootballDataClubIDs {
    // Provider IDs and demo IDs use separate namespaces. Keep the Phase 1 translations.
    static let chineseNames: [Int: String] = {
        let phaseOne = MockFootballDataProvider.sampleTeams.compactMap { team -> (Int, String)? in
            guard let id = fromMock[team.id], let name = team.name.zhHansName else { return nil }
            return (id, name)
        }
        let additions = [
            // PL
            58: "阿斯顿维拉", 62: "埃弗顿", 63: "富勒姆", 67: "纽卡斯尔联",
            71: "桑德兰", 73: "托特纳姆热刺", 322: "赫尔城", 341: "利兹联",
            349: "伊普斯维奇", 351: "诺丁汉森林", 354: "水晶宫", 397: "布莱顿",
            402: "布伦特福德", 1044: "伯恩茅斯", 1076: "考文垂",
            // PD
            79: "奥萨苏纳", 80: "西班牙人", 82: "赫塔费", 84: "马拉加",
            87: "巴列卡诺", 88: "莱万特", 90: "皇家贝蒂斯", 92: "皇家社会",
            94: "比利亚雷亚尔", 95: "巴伦西亚", 263: "阿拉维斯", 285: "埃尔切",
            558: "塞尔塔", 559: "塞维利亚", 560: "拉科鲁尼亚", 5335: "桑坦德竞技",
            // BL1
            1: "科隆", 2: "霍芬海姆", 6: "沙尔克04", 7: "汉堡",
            10: "斯图加特", 12: "云达不莱梅", 15: "美因茨", 16: "奥格斯堡",
            17: "弗赖堡", 18: "门兴格拉德巴赫", 19: "法兰克福", 28: "柏林联合",
            29: "帕德博恩", 719: "埃尔弗斯贝格",
            // SA
            99: "佛罗伦萨", 100: "罗马", 102: "亚特兰大", 103: "博洛尼亚",
            104: "卡利亚里", 107: "热那亚", 110: "拉齐奥", 112: "帕尔马",
            115: "乌迪内斯", 454: "威尼斯", 470: "弗罗西诺内", 471: "萨索洛",
            586: "都灵", 5890: "莱切", 5911: "蒙扎", 7397: "科莫",
            // FL1
            511: "图卢兹", 512: "布雷斯特", 519: "欧塞尔", 521: "里尔",
            522: "尼斯", 525: "洛里昂", 529: "雷恩", 531: "特鲁瓦",
            532: "昂热", 533: "勒阿弗尔", 535: "勒芒", 546: "朗斯",
            576: "斯特拉斯堡", 1045: "巴黎FC",
        ]
        return Dictionary(uniqueKeysWithValues: phaseOne).merging(additions) { existing, _ in existing }
    }()
}
