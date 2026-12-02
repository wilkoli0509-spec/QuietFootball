import Foundation

/// A self-contained, fictional match. Accessed only from the explicit interface preview.
public enum VirtualMatch {
    public static let detail: MatchDetail = {
        func team(_ id: Int, _ official: String) -> Team {
            Team(id: id, leagueID: .laLiga, name: FootballEntityName(
                id: id, officialName: official, zhHansName: FootballDataClubIDs.chineseNames[id], shortName: official),
                 clubColors: id == 560 ? "Blue / White" : "Claret / Blue")
        }
        let home = team(560, "Deportivo La Coruña")
        let away = team(81, "Barcelona")
        func player(_ side: Team, _ shirt: Int, _ name: String, _ chinese: String, _ role: Position,
                    _ birthday: String, _ nationality: String, until: String? = nil) -> Player {
            Player(id: side.id * 100 + shirt, officialName: name, zhHansName: chinese,
                   nationality: nationality, position: role, shirtNumber: shirt, dateOfBirth: birthday, contractUntil: until)
        }

        let auba = player(home, 9, "Pierre-Emerick Aubameyang", "奥巴梅扬", .forward, "1989-06-18", "Gabon", until: "2028-06")
        let villares = player(home, 8, "Diego Villares", "比利亚雷斯", .midfielder, "1996-06-17", "Spain", until: "2028-06")
        let mella = player(home, 11, "David Mella", "梅利亚", .forward, "2005-05-23", "Spain", until: "2029-06-30")
        let yeremay = player(home, 10, "Yeremay Hernández", "耶雷迈", .forward, "2002-12-10", "Spain", until: "2030-06")
        let maffeo = player(home, 2, "Pablo Maffeo", "马费奥", .defender, "1997-07-12", "Argentina")
        let soriano = player(home, 21, "Mario Soriano", "索里亚诺", .midfielder, "2002-04-22", "Spain")
        let lucas = player(home, 7, "Lucas Pérez", "卢卡斯·佩雷斯", .forward, "1988-09-10", "Spain")
        let homeRows = [
            [player(home, 1, "Germán Parreño", "帕雷尼奥", .goalkeeper, "1993-02-16", "Spain", until: "2028-06")],
            [player(home, 3, "Rafael Obrador", "奥夫拉多尔", .defender, "2004-02-24", "Spain"),
             player(home, 5, "Pablo Vázquez", "巴斯克斯", .defender, "1994-10-07", "Spain"),
             player(home, 4, "Dani Barcia", "巴尔西亚", .defender, "2003-01-19", "Spain", until: "2028-06"), maffeo],
            [villares, player(home, 6, "José Ángel Jurado", "胡拉多", .midfielder, "1992-06-21", "Spain")],
            [yeremay, player(home, 20, "Hugo Rama", "乌戈·拉马", .midfielder, "1996-11-22", "Spain"), mella],
            [auba]
        ]
        let homeBench = [player(home, 13, "Helton Leite", "埃尔顿·莱特", .goalkeeper, "1990-11-02", "Brazil"),
                         player(home, 15, "Ximo Navarro", "希莫·纳瓦罗", .defender, "1990-01-23", "Spain"),
                         player(home, 23, "Pablo Martínez", "巴勃罗·马丁内斯", .defender, "1989-02-21", "France"),
                         soriano, player(home, 18, "Charlie Patiño", "查理·帕蒂诺", .midfielder, "2003-10-17", "England"),
                         lucas, player(home, 17, "Christian Herrera", "克里斯蒂安·埃雷拉", .forward, "1991-03-13", "Spain")]

        let yamal = player(away, 10, "Lamine Yamal", "亚马尔", .forward, "2007-07-13", "Spain", until: "2031-06-30")
        let olmo = player(away, 20, "Dani Olmo", "奥尔莫", .midfielder, "1998-05-07", "Spain", until: "2030-06-30")
        let raphinha = player(away, 11, "Raphinha", "拉菲尼亚", .forward, "1996-12-14", "Brazil", until: "2030-06-30")
        let pedri = player(away, 8, "Pedri", "佩德里", .midfielder, "2002-11-25", "Spain", until: "2030-06-30")
        let lewa = player(away, 9, "Robert Lewandowski", "莱万多夫斯基", .forward, "1988-08-21", "Poland")
        let kounde = player(away, 23, "Jules Koundé", "孔德", .defender, "1998-11-12", "France", until: "2030-06-30")
        let fermin = player(away, 16, "Fermín López", "费尔明", .midfielder, "2003-05-11", "Spain", until: "2031-06-30")
        let ferran = player(away, 7, "Ferran Torres", "费兰·托雷斯", .forward, "2000-02-29", "Spain")
        let awayRows = [
            [player(away, 13, "Joan García", "霍安·加西亚", .goalkeeper, "2001-05-04", "Spain", until: "2031-06-30")],
            [player(away, 3, "Alejandro Balde", "巴尔德", .defender, "2003-10-18", "Spain", until: "2028-06-30"),
             player(away, 5, "Pau Cubarsí", "库巴西", .defender, "2007-01-22", "Spain", until: "2029-06-30"),
             player(away, 24, "Eric García", "埃里克·加西亚", .defender, "2001-01-09", "Spain", until: "2031-06-30"), kounde],
            [pedri, player(away, 21, "Frenkie de Jong", "德容", .midfielder, "1997-05-12", "Netherlands", until: "2029-06-30"), olmo],
            [raphinha, lewa, yamal]
        ]
        let awayBench = [player(away, 25, "Wojciech Szczęsny", "什琴斯尼", .goalkeeper, "1990-04-18", "Poland"),
                         player(away, 4, "Ronald Araújo", "阿劳霍", .defender, "1999-03-07", "Uruguay"),
                         player(away, 18, "Gerard Martín", "赫拉德·马丁", .defender, "2002-02-26", "Spain", until: "2028-06-30"),
                         player(away, 6, "Gavi", "加维", .midfielder, "2004-08-05", "Spain", until: "2030-06-30"),
                         player(away, 17, "Marc Casadó", "卡萨多", .midfielder, "2003-09-14", "Spain"), fermin, ferran]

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
