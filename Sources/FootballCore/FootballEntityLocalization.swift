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
        nonempty(teamChineseNames[name.id]) ?? nonempty(name.zhHansName) ??
            Self.clubNames[Self.key(name.officialName)] ?? nonempty(name.shortName) ??
            nonempty(name.officialName) ?? "球队 #\(name.id)"
    }

    public func filterTeams(_ teams: [Team], matching query: String) -> [Team] {
        let original = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty else { return teams }
        let needle = Self.key(original)
        guard !needle.isEmpty else { return [] }
        let possiblePinyin = needle.unicodeScalars.allSatisfy { (97...122).contains($0.value) }
        return teams.filter { club in
            let label = team(club.name)
            let names = [label, club.name.officialName, club.name.shortName].compactMap { $0 }
                + (Self.fanAliases[label] ?? [])
            if names.contains(where: { Self.key($0).contains(needle) }) { return true }
            // Only index pinyin for Latin-letter searches. Never change the displayed team name.
            guard possiblePinyin, needle.count >= 2,
                  label.unicodeScalars.contains(where: { (0x3400...0x9FFF).contains($0.value) }),
                  let latin = label.applyingTransform(.mandarinToLatin, reverse: false) else { return false }
            let initials = latin.split(whereSeparator: \.isWhitespace).compactMap { $0.first }.map(String.init).joined()
            return Self.key(latin).hasPrefix(needle) || Self.key(initials).hasPrefix(needle)
        }
    }

    public func player(_ player: Player) -> String {
        if let title = nonempty(playerChineseNames[player.id]) ?? nonempty(player.zhHansName) { return title }
        if let known = Self.pitchNames[player.id] { return known }
        let key = Self.key(player.officialName)
        if let name = Self.playerNames[key] { return name }
        if let exact = PlayerDisplayNames.entries[player.id]?[player.officialName] { return exact }
        return Self.uniqueFullNames[key] ?? player.officialName
    }

    // Other providers use different IDs. Only reuse a complete multi-part name
    // when it has a single owner. Never guess from an initial, surname or fragment.
    private static let uniqueFullNames: [String: String] = {
        var values: [String: String] = [:]
        var owners: [String: Int] = [:]
        var ambiguous = Set<String>()
        for (id, aliases) in PlayerDisplayNames.entries {
            for (name, label) in aliases {
                let words = name.split(separator: " ")
                guard words.count >= 2, words[0].count > 1, !name.contains(".") else { continue }
                let normalized = key(name)
                if let previous = owners[normalized], previous != id { ambiguous.insert(normalized) }
                owners[normalized] = id
                values[normalized] = label
            }
        }
        for name in ambiguous { values.removeValue(forKey: name) }
        return values
    }()

    public static func preparePlayerNames() {
        _ = uniqueFullNames.count
    }

    public func venue(_ providerName: String?) -> String? {
        guard let name = nonempty(providerName) else { return nil }
        return Self.venueNames[Self.key(name)] ?? name
    }

    // Unknown or missing stages are left out instead of guessing from date or score.
    public func round(for match: FootballMatch) -> String? {
        let day = match.matchday.flatMap { $0 > 0 ? "第\($0)轮" : nil }
        switch match.stage?.uppercased() {
        case "REGULAR_SEASON": return day
        case "LEAGUE_STAGE", "LEAGUE_PHASE": return ["联赛阶段", day].compactMap { $0 }.joined(separator: " ")
        case "GROUP_STAGE":
            let modernChampionsLeague = match.leagueID == .championsLeague &&
                (match.seasonStartYear.map { $0 >= 2024 } ?? false)
            return [modernChampionsLeague ? "联赛阶段" : "小组赛", day].compactMap { $0 }.joined(separator: " ")
        case "PLAYOFFS": return "附加赛"
        case "LAST_32": return "32强"
        case "LAST_16": return "1/8决赛"
        case "QUARTER_FINALS": return "1/4决赛"
        case "SEMI_FINALS": return "半决赛"
        case "FINAL": return "决赛"
        default: return match.leagueID.hasStandings && match.leagueID != .championsLeague && match.stage == nil ? day : nil
        }
    }

    private static func key(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX"))
        // Ø does not consistently decompose to O under Unicode diacritic folding.
        let scalars = folded.replacingOccurrences(of: "ø", with: "o").unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func lookup(_ groups: [(String, [String])]) -> [String: String] {
        Dictionary(groups.flatMap { name, aliases in aliases.map { (key($0), name) } },
                   uniquingKeysWith: { first, _ in first })
    }

    // UEFA names and exact provider variants; never infer a team from a city substring.
    private static let clubNames = lookup([
        ("本菲卡", ["SL Benfica", "Benfica"]),
        ("波尔图", ["FC Porto", "Porto"]),
        ("葡萄牙体育", ["Sporting CP", "Sporting Clube de Portugal", "Sporting Lisbon"]),
        ("布鲁日", ["Club Brugge", "Club Brugge KV", "Club Brugge K.V."]),
        ("圣吉罗斯联合", ["Union Saint-Gilloise", "Royale Union Saint-Gilloise", "Union SG", "R. Union Saint-Gilloise"]),
        ("博德闪耀", ["Bodø/Glimt", "FK Bodø/Glimt", "Bodo Glimt"]),
        ("哥本哈根", ["FC København", "FC Copenhagen", "Copenhagen"]),
        ("卡拉巴赫", ["Qarabağ", "Qarabağ FK", "Qarabag Agdam FK"]),
        ("帕福斯", ["Pafos", "Pafos FC"]),
        ("阿拉木图凯拉特", ["Kairat Almaty", "FC Kairat Almaty", "FC Qairat"]),
        ("布拉格斯拉维亚", ["Slavia Praha", "SK Slavia Praha", "Slavia Prague"]),
        ("奥林匹亚科斯", ["Olympiacos", "Olympiacos FC", "Olympiakos SFP"]),
        ("加拉塔萨雷", ["Galatasaray", "Galatasaray SK", "Galatasaray AŞ"]),
        ("费内巴切", ["Fenerbahçe", "Fenerbahçe SK"]),
        ("阿贾克斯", ["Ajax", "AFC Ajax"]),
        ("埃因霍温", ["PSV", "PSV Eindhoven"]),
        ("费耶诺德", ["Feyenoord", "Feyenoord Rotterdam"]),
        ("顿涅茨克矿工", ["Shakhtar", "Shakhtar Donetsk", "FC Shakhtar Donetsk"]),
        ("布拉迪斯拉发", ["Slovan Bratislava", "ŠK Slovan Bratislava"]),
        ("萨巴赫", ["Sabah", "Sabah FC"]),
        ("林茨", ["LASK", "LASK Linz"]),
        ("维京", ["Viking FK", "Viking Stavanger"]),
        ("雅典AEK", ["AEK Athens", "AEK Athens FC"]),
        ("毕尔巴鄂竞技", ["Athletic Club", "Athletic Club Bilbao", "Athletic Bilbao"]),
        ("瓦伦西亚", ["Valencia CF", "Valencia"]),
        ("巴黎圣日耳曼", ["Paris Saint-Germain", "Paris Saint-Germain FC", "PSG"]),
        ("拜仁慕尼黑", ["FC Bayern München", "Bayern Munich", "Bayern München"])
    ])

    private static let fanAliases: [String: [String]] = [
        "皇家马德里": ["皇马", "白衣军团", "hm"],
        "巴塞罗那": ["巴萨", "巴塞", "Barça", "bs"],
        "曼城": ["曼彻斯特城", "蓝月亮", "Man City", "MCFC"],
        "曼联": ["曼彻斯特联", "红魔", "Man Utd", "MUFC"],
        "阿森纳": ["枪手", "兵工厂"], "切尔西": ["蓝军"], "利物浦": ["红军"],
        "托特纳姆热刺": ["托特纳姆", "热刺", "Spurs"],
        "马德里竞技": ["马竞", "Atlético"], "拜仁慕尼黑": ["拜仁", "Bayern"],
        "多特蒙德": ["多特", "大黄蜂", "BVB"], "勒沃库森": ["药厂"],
        "巴黎圣日耳曼": ["大巴黎", "巴黎圣日门", "PSG"],
        "国际米兰": ["国米", "蓝黑军团", "Inter"], "AC米兰": ["AC Milan", "红黑军团"],
        "尤文图斯": ["尤文", "斑马军团"], "葡萄牙体育": ["里斯本竞技", "葡体"],
        "瓦伦西亚": ["巴伦西亚"], "巴伦西亚": ["瓦伦西亚"], "博德闪耀": ["波杜基林特"],
        "上海海港": ["海港", "上港", "上海上港"], "上海申花": ["申花"], "大连英博": ["英博"],
        "北京国安": ["国安"], "山东泰山": ["泰山", "鲁能"], "成都蓉城": ["蓉城"]
    ]

    // Full-name or unambiguous intended spelling only, no guesses from a surname or initials.
    private static let pitchNames: [Int: String] = [
        -56970268989: "贝恩德·莱诺",
        -59777418283: "肯尼·泰特",
        -59197490737: "阿芬格鲁伯",
        -57254594562: "卡尔文·巴锡",
        -59369656827: "卡斯塔涅",
        -59042811743: "桑德·贝格",
        -56865716241: "哈里森·里德",
        -57685615576: "泽帕",
        -57024696273: "曼努埃尔·安赫尔",
        -60450742517: "伊沃比",
        -59533172508: "穆尼斯",
        -59376119145: "凯尔尼",
        -60245932962: "帕拉西奥斯",
        -57088957495: "贡萨洛·加西亚",
        -60468672438: "雨果·拉松",
        -57414031261: "迪诺·凯泽",
        -58678801048: "约阿希姆·安德森",
        -58156517200: "豪尔赫·昆卡",
        -58406842898: "史密斯·罗",
        -59907552091: "凯文",
        -59462016564: "维尔布鲁根",
        -60229699851: "卡迪奥卢",
        -58314142500: "武什科维奇",
        -61032091317: "斯特鲁伊克",
        -61029987669: "博斯卡利",
        -58087368830: "切马·安德烈斯",
        -59403948805: "格罗斯",
        -56909777452: "迭戈·戈麦斯",
        -60520210788: "欣谢尔伍德",
        -57655280380: "德屈佩",
        -60361277121: "科斯图拉斯",
        -57075489129: "哈贾姆",
        -59396720443: "科斯蒂尼亚",
        -60105993748: "阿亚里",
        -59246275683: "魏费尔",
        -57381002651: "明特",
        -58302363943: "斯蒂尔",
        -58702623537: "斯沃博达",
        -60257068851: "吕特",
        -60137869796: "易卜拉欣·奥斯曼"
    ]
    private static let playerNames = lookup([
        ("布卡约·萨卡", ["Bukayo Saka"]), ("科尔·帕尔默", ["Cole Palmer"]), ("赖斯", ["Declan Rice"]),
        ("布鲁诺·费尔南德斯", ["Bruno Fernandes"]), ("范戴克", ["Virgil van Dijk"]), ("福登", ["Phil Foden"]),
        ("奥德高", ["Martin Ødegaard"]), ("萨利巴", ["William Saliba"]), ("罗德里", ["Rodrigo Hernández"]),
        ("登贝莱", ["Ousmane Dembélé"]), ("穆西亚拉", ["Jamal Musiala"]), ("维尔茨", ["Florian Wirtz"]),
        ("莱万多夫斯基", ["Robert Lewandowski"]), ("库尔图瓦", ["Thibaut Courtois"]), ("多纳鲁马", ["Gianluigi Donnarumma"]),
        ("基利安·姆巴佩", ["Kylian Mbappé", "Kylian Mbappé Lottin"]),
        ("裘德·贝林厄姆", ["Jude Bellingham", "Jude Victor William Bellingham"]),
        ("维尼修斯", ["Vinícius Júnior", "Vinícius José Paixão de Oliveira Júnior"]),
        ("拉明·亚马尔", ["Lamine Yamal", "Lamine Yamal Nasraoui Ebana"]),
        ("佩德里", ["Pedri", "Pedro González López"]),
        ("拉菲尼亚", ["Raphinha", "Raphael Dias Belloli"]),
        ("埃尔林·哈兰德", ["Erling Haaland", "Erling Braut Haaland"]),
        ("穆罕默德·萨拉赫", ["Mohamed Salah", "Mohamed Salah Hamed Mahrous Ghaly"]),
        ("凯文·德布劳内", ["Kevin De Bruyne"]), ("哈里·凯恩", ["Harry Kane", "Harry Edward Kane"]),
        ("利昂内尔·梅西", ["Lionel Messi", "Lionel Andrés Messi Cuccittini"]),
        ("克里斯蒂亚诺·罗纳尔多", ["Cristiano Ronaldo", "Cristiano Ronaldo dos Santos Aveiro"]),
        ("南野拓实", ["Takumi Minamino"]), ("久保建英", ["Takefusa Kubo"]),
        ("远藤航", ["Wataru Endo"]), ("三笘薰", ["Kaoru Mitoma"]),
        ("孙兴慜", ["Son Heung-min", "Heung-Min Son"]), ("李刚仁", ["Kang-in Lee", "Lee Kang-in"]),
        ("武磊", ["Wu Lei", "Lei Wu"]), ("张玉宁", ["Zhang Yuning", "Yuning Zhang"])
    ])

    private static let venueNames = lookup([
        ("诺坎普球场", ["Camp Nou", "Spotify Camp Nou"]),
        ("圣地亚哥·伯纳乌球场", ["Santiago Bernabéu", "Estadio Santiago Bernabéu"]),
        ("酋长球场", ["Emirates Stadium"]), ("伊蒂哈德球场", ["Etihad Stadium", "City of Manchester Stadium"]),
        ("老特拉福德球场", ["Old Trafford"]), ("安菲尔德球场", ["Anfield"]),
        ("斯坦福桥球场", ["Stamford Bridge"]), ("安联球场", ["Allianz Arena"]),
        ("王子公园球场", ["Parc des Princes"]), ("圣西罗球场", ["San Siro"]),
        ("朱塞佩·梅阿查球场", ["Stadio Giuseppe Meazza", "Giuseppe Meazza"]),
        ("梭鱼湾足球场", ["Dalian Suoyuwan Football Stadium", "Suoyuwan Football Stadium"])
    ])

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
