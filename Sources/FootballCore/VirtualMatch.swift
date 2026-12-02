import Foundation

/// A self-contained, fictional match. Accessed only from the explicit interface preview.
public enum VirtualMatch {
    public static let detail: MatchDetail = {
        func team(_ id: Int, _ official: String) -> Team {
            Team(id: id, leagueID: .laLiga, name: FootballEntityName(
                id: id, officialName: official, zhHansName: FootballDataClubIDs.chineseNames[id], shortName: official))
        }
        let home = team(560, "Deportivo La Coruña")
        let away = team(81, "Barcelona")
        func player(_ side: Team, _ shirt: Int, _ name: String, _ chinese: String, _ role: Position) -> Player {
            Player(id: side.id * 100 + shirt, officialName: name, zhHansName: chinese,
                   nationality: nil, position: role, shirtNumber: shirt)
        }

        let auba = player(home, 9, "Pierre-Emerick Aubameyang", "奥巴梅扬", .forward)
        let villares = player(home, 8, "Diego Villares", "比利亚雷斯", .midfielder)
        let mella = player(home, 11, "David Mella", "梅利亚", .forward)
        let yeremay = player(home, 10, "Yeremay Hernández", "耶雷迈", .forward)
        let maffeo = player(home, 2, "Pablo Maffeo", "马费奥", .defender)
        let soriano = player(home, 21, "Mario Soriano", "索里亚诺", .midfielder)
        let lucas = player(home, 7, "Lucas Pérez", "卢卡斯·佩雷斯", .forward)
        let homeRows = [
            [player(home, 1, "Germán Parreño", "帕雷尼奥", .goalkeeper)],
            [player(home, 3, "Rafael Obrador", "奥夫拉多尔", .defender),
             player(home, 5, "Pablo Vázquez", "巴斯克斯", .defender),
             player(home, 4, "Dani Barcia", "巴尔西亚", .defender), maffeo],
            [villares, player(home, 6, "José Ángel Jurado", "胡拉多", .midfielder)],
            [yeremay, player(home, 20, "Hugo Rama", "乌戈·拉马", .midfielder), mella],
            [auba]
        ]
        let homeBench = [player(home, 13, "Helton Leite", "埃尔顿·莱特", .goalkeeper),
                         player(home, 15, "Ximo Navarro", "希莫·纳瓦罗", .defender),
                         player(home, 23, "Pablo Martínez", "巴勃罗·马丁内斯", .defender),
                         soriano, player(home, 18, "Charlie Patiño", "查理·帕蒂诺", .midfielder),
                         lucas, player(home, 17, "Christian Herrera", "克里斯蒂安·埃雷拉", .forward)]

        let yamal = player(away, 10, "Lamine Yamal", "亚马尔", .forward)
        let olmo = player(away, 20, "Dani Olmo", "奥尔莫", .midfielder)
        let raphinha = player(away, 11, "Raphinha", "拉菲尼亚", .forward)
        let pedri = player(away, 8, "Pedri", "佩德里", .midfielder)
        let lewa = player(away, 9, "Robert Lewandowski", "莱万多夫斯基", .forward)
        let kounde = player(away, 23, "Jules Koundé", "孔德", .defender)
        let fermin = player(away, 16, "Fermín López", "费尔明", .midfielder)
        let ferran = player(away, 7, "Ferran Torres", "费兰·托雷斯", .forward)
        let awayRows = [
            [player(away, 13, "Joan García", "霍安·加西亚", .goalkeeper)],
            [player(away, 3, "Alejandro Balde", "巴尔德", .defender),
             player(away, 5, "Pau Cubarsí", "库巴西", .defender),
             player(away, 24, "Eric García", "埃里克·加西亚", .defender), kounde],
            [pedri, player(away, 21, "Frenkie de Jong", "德容", .midfielder), olmo],
            [raphinha, lewa, yamal]
        ]
        let awayBench = [player(away, 25, "Wojciech Szczęsny", "什琴斯尼", .goalkeeper),
                         player(away, 4, "Ronald Araújo", "阿劳霍", .defender),
                         player(away, 18, "Gerard Martín", "赫拉德·马丁", .defender),
                         player(away, 6, "Gavi", "加维", .midfielder),
                         player(away, 17, "Marc Casadó", "卡萨多", .midfielder), fermin, ferran]

        func lineup(_ side: Team, _ formation: String, _ rows: [[Player]], _ bench: [Player], _ coach: String) -> Lineup {
            Lineup(teamID: side.id, formation: formation, starters: rows.flatMap { $0 },
                   pitchRows: rows.map { $0.map(\.id) }, substitutes: bench, coach: coach)
        }
        // All events in this fixture happen in distinct minutes.
        func event(_ minute: Int, _ side: Team, _ kind: EventKind, _ actor: Player,
                   added: Int? = nil, assist: Player? = nil, incoming: Player? = nil) -> MatchEvent {
            MatchEvent(id: minute, minute: minute, addedMinute: added, teamID: side.id, kind: kind,
                       player: actor, incomingPlayer: incoming, assist: assist)
        }
        let events = [
            event(2, away, .goal, yamal, assist: lewa),
            event(9, home, .goal, auba),
            event(20, away, .goal, olmo, assist: pedri),
            event(33, home, .yellowCard, maffeo),
            event(50, away, .goal, raphinha),
            event(55, away, .yellowCard, kounde),
            event(62, home, .substitution, villares, incoming: soriano),
            event(65, away, .substitution, olmo, incoming: fermin),
            event(73, home, .substitution, mella, incoming: lucas),
            event(77, away, .substitution, lewa, incoming: ferran),
            event(83, away, .goal, raphinha, assist: yamal),
            event(90, away, .goal, raphinha, added: 1)
        ]
        let values: [(StatisticKind, Int, Int)] = [
            (.possession, 32, 68), (.shots, 7, 18), (.shotsOnTarget, 3, 9), (.corners, 2, 7),
            (.fouls, 12, 9), (.offsides, 1, 3), (.yellowCards, 1, 1), (.passes, 342, 689), (.passAccuracy, 78, 89)
        ]
        // Fixed timestamps keep this demo independent of the clock and current fixtures.
        let kickoff = Date(timeIntervalSince1970: 1_795_965_300)
        let match = FootballMatch(id: -1, leagueID: .laLiga, home: home, away: away, kickoff: kickoff,
                                  status: .finished, minute: nil, score: Score(home: 1, away: 5),
                                  updatedAt: kickoff.addingTimeInterval(7200), halfTimeScore: Score(home: 1, away: 2))
        return MatchDetail(match: match, events: events,
                           lineups: [lineup(home, "4-2-3-1", homeRows, homeBench, "伊马诺尔·伊迪亚克斯"),
                                    lineup(away, "4-3-3", awayRows, awayBench, "弗里克")],
                           statistics: values.map { MatchStatistic(kind: $0.0, home: $0.1, away: $0.2) },
                           venue: "里亚索球场")
    }()
}
