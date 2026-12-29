import SwiftUI
import FootballCore

@MainActor
struct StandingsView: View {
    let leagueID: LeagueID
    let dependencies: AppDependencies
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var model = ResourceViewModel<[Standing]>()
    @State private var full = false
    @State private var discipline: CardBook?
    private struct CardBook: Decodable {
        struct Row: Decodable { let played, yellow, red: Int }
        let league, season: Int
        let rows: [String: Row]
    }

    var leaguePicker: (() -> AnyView)? = nil

    var body: some View {
        GeometryReader { geometry in
            let regular = horizontalSizeClass == .regular
            let tableWidth = regular ? min(geometry.size.width, 740) : geometry.size.width
            let rowHeight = regular ? min(48, max(39, (geometry.size.height - 172) / 20)) : 35
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    masthead
                    if dependencies.isDemo { MockNotice() }
                    if isVisualFixture {
                        Text("界面验收样例 · 非真实积分")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .accessibilityIdentifier("standings-visual-fixture")
                    }
                    if let message = model.errorMessage, model.value?.isEmpty != false {
                        ErrorRow(message: message) { Task { await reload(force: true) } }.padding(12)
                    }
                    if let rows = model.value, !rows.isEmpty {
                        modeBar
                        let showZones = hasPremierLeagueBaseline(rows)
                        table(rows, width: tableWidth, rowHeight: rowHeight, showZones: showZones)
                        if full {
                            Text("牌数按已核实场次统计，缺失显示 —。")
                                .font(.caption2).foregroundStyle(.secondary).padding(10)
                        }
                        tableFooter(count: rows.count, showZones: showZones)
                    } else if model.errorMessage == nil {
                        LoadingOrEmpty(loading: model.isLoading, title: "暂无积分榜", message: "稍后下拉刷新")
                    }
                }
                .frame(maxWidth: tableWidth, alignment: .topLeading)
                .background(Color(uiColor: .systemBackground))
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .accessibilityIdentifier("standings-scroll")
            .refreshable { await reload(force: true) }
        }
        .background(Color(uiColor: .systemBackground))
        .background(alignment: .top) {
            leagueColor.frame(height: 40).ignoresSafeArea(edges: .top)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(leaguePicker == nil ? .automatic : .hidden, for: .navigationBar)
        .task(id: "\(leagueID.rawValue)-\(full)") {
            guard full, !dependencies.isDemo, !leagueID.isChinaCompetition else { return }
            let id = leagueID.rawValue
            if let book = await MatchInsights.fetch(CardBook.self, group: "season", id: id),
               !Task.isCancelled, book.league == id { discipline = book }
        }
        .task(id: leagueID) { await reload(clear: true) }
    }

    private var masthead: some View {
        let season = model.value?.first?.seasonLabel
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 13) {
                AsyncImage(url: model.value?.first?.competitionEmblem) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(leagueColor)
                    }
                }
                .frame(width: 34, height: 34).padding(7)
                .background(.white, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(dependencies.localization.league(leagueID))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Text([region, season.map { "\($0) 赛季" }]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 0)
                if let leaguePicker { leaguePicker() }
            }
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            leagueColor.ignoresSafeArea(edges: .top)
        }
    }

    private var modeBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                modeHeading
                Spacer(minLength: 4)
                modePicker
            }
            VStack(alignment: .leading, spacing: 8) {
                modeHeading
                modePicker
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .systemBackground))
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder private var modeHeading: some View {
        Text(dependencies.isDemo ? "总排名 · 示例节选" : "总排名")
            .font(.subheadline.weight(.semibold))
        if full && !textSize.isAccessibilitySize {
            Text("右滑看详情 →").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var modePicker: some View {
        Picker("积分榜显示", selection: $full) {
            Text("精简").tag(false).accessibilityIdentifier("standings-mode-compact")
            Text("完整").tag(true).accessibilityIdentifier("standings-mode-full")
        }
        .pickerStyle(.segmented)
        .frame(minWidth: 130, idealWidth: 154, maxWidth: textSize.isAccessibilitySize ? 250 : 160)
    }

    private var region: String {
        switch leagueID {
        case .premierLeague: "英格兰"
        case .laLiga: "西班牙"
        case .bundesliga: "德国"
        case .serieA: "意大利"
        case .ligue1: "法国"
        case .championsLeague: "欧洲"
        case .chineseSuperLeague, .chineseFACup: "中国"
        }
    }

    private var isVisualFixture: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--ui-standings-visual")
        #else
        false
        #endif
    }

    private func cards(_ row: Standing) -> CardBook.Row? {
        guard let book = discipline, book.league == leagueID.rawValue,
              let season = row.seasonLabel, season == "\(book.season)/\(String(book.season + 1).suffix(2))",
              let c = book.rows[String(row.id)], (1...max(1,row.played)).contains(c.played),
              c.played <= row.played, c.yellow >= 0, c.red >= 0 else { return nil }
        return c
    }

    private func moreRecord(_ row: Standing) -> String {
        guard full else { return "" }
        guard let c = cards(row) else { return "，暂无牌数" }
        return "，已统计\(c.played)场，黄牌\(c.yellow)，红牌\(c.red)"
    }

    @ViewBuilder
    private func table(_ rows: [Standing], width: CGFloat, rowHeight: CGFloat, showZones: Bool) -> some View {
        let scale = min(1.6, max(0.8, width / 375))
        let digits = 186 * scale
        let height = rowHeight + 1
        if textSize.isAccessibilitySize {
            ForEach(rows) { row in
                VStack(alignment: .leading) {
                    Text("\(row.rank)  " + dependencies.localization.team(row.team.name)).bold()
                    Text(record(row) + moreRecord(row)).font(.callout)
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                Divider()
            }
        } else {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text("#").frame(width: 28 * scale)
                        Text("球队")
                        Spacer(minLength: 0)
                    }.padding(.leading, 12).font(.caption).foregroundStyle(.secondary)
                        .frame(height: 30).background(Color(uiColor: .systemGroupedBackground))
                    ForEach(rows) { row in
                        let zone = showZones ? RankZone.at(row.rank) : nil
                        HStack(spacing: 0) {
                            Capsule().fill(zone?.color ?? .clear).frame(width: 3, height: height * 0.56).frame(width: 7)
                            Text("\(row.rank)").fontWeight(row.rank == 1 ? .bold : .regular)
                                .foregroundStyle(row.rank == 1 ? leagueColor : .secondary).frame(width: 28 * scale)
                            standingsCrest(row.team)
                            Text(dependencies.localization.team(row.team.name))
                                .padding(.leading, 4).lineLimit(1).minimumScaleFactor(0.68)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }.font(.subheadline).padding(.horizontal, 5).frame(height: height)
                        .overlay(alignment: .bottom) { Divider() }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("第\(row.rank)名，\(dependencies.localization.team(row.team.name))")
                        .accessibilityValue(record(row) + moreRecord(row) + (zone.map { "，\($0.title)区" } ?? ""))
                        .accessibilityIdentifier("standings-team-\(row.id)")
                    }
                }.frame(width: max(0, width - digits))
                if full {
                    ScrollView(.horizontal) {
                        HStack(spacing: 0) {
                            numericPage(rows, scale: scale, height: height, extra: true)
                            numericPage(rows, scale: scale, height: height, extra: false)
                        }
                    }
                    .scrollTargetBehavior(.paging).defaultScrollAnchor(.trailing)
                    .scrollIndicators(.hidden)
                    .frame(width: digits, height: 30 + height * CGFloat(rows.count))
                    .overlay(alignment: .leading) { Divider() }
                    .accessibilityIdentifier("standings-details")
                    .id(leagueID)
                } else {
                    numericPage(rows, scale: scale, height: height, extra: false)
                }
            }.monospacedDigit()
        }
    }

    private func numericPage(_ rows: [Standing], scale: CGFloat, height: CGFloat, extra: Bool) -> some View {
        VStack(spacing: 0) {
            numbers(nil, scale: scale, extra: extra)
                .font(.caption).foregroundStyle(.secondary).frame(height: 30)
                .background(Color(uiColor: .systemGroupedBackground))
            ForEach(rows) { row in
                numbers(row, scale: scale, extra: extra)
                    .font(.subheadline).frame(height: height)
                    .overlay(alignment: .bottom) { Divider() }
                    .accessibilityHidden(true)
            }
        }.frame(width: 186 * scale)
    }

    private func numbers(_ row: Standing?, scale: CGFloat, extra: Bool) -> some View {
        let c = row.flatMap(cards)
        return HStack(spacing: 0) {
            if extra {
                cell("进球", row.map { $0.goalsFor.map(String.init) ?? "—" }, width: 30 * scale)
                cell("失球", row.map { $0.goalsAgainst.map(String.init) ?? "—" }, width: 30 * scale)
                cell("场均进球", row.map { r in
                    guard let goals = r.goalsFor, r.played > 0 else { return "—" }
                    return String(format: "%.2f", Double(goals) / Double(r.played))
                }, width: 48 * scale)
                cell("黄牌", row.map { _ in c.map { String($0.yellow) } ?? "—" }, width: 25 * scale)
                cell("红牌", row.map { _ in c.map { String($0.red) } ?? "—" }, width: 25 * scale)
                cell("统计场", row.map { _ in c.map { String($0.played) } ?? "—" }, width: 28 * scale)
            } else {
                statistics(row, scale: scale)
            }
        }.frame(width: 186 * scale)
    }

    private enum RankZone: String, CaseIterable {
        case champions, europa, relegation

        static func at(_ rank: Int) -> Self? {
            switch rank {
            case 1...4: .champions
            case 5: .europa
            case 18...20: .relegation
            default: nil
            }
        }

        var title: String {
            switch self {
            case .champions: "欧洲冠军联赛"
            case .europa: "欧洲联赛"
            case .relegation: "降级"
            }
        }

        var color: Color {
            switch self {
            case .champions: Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
                ? UIColor(red: 0.30, green: 0.80, blue: 0.56, alpha: 1)
                : UIColor(red: 0.08, green: 0.59, blue: 0.36, alpha: 1) })
            case .europa: Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
                ? UIColor(red: 0.40, green: 0.64, blue: 0.97, alpha: 1)
                : UIColor(red: 0.13, green: 0.34, blue: 0.65, alpha: 1) })
            case .relegation: Color(uiColor: .systemRed)
            }
        }
    }

    private func hasPremierLeagueBaseline(_ rows: [Standing]) -> Bool {
        // Explicit season and competition only. The provider exposes TOTAL rows;
        // performance places and cup redistribution are intentionally not inferred.
        // Official baseline: premierleague.com/en/news/373663; relegation FAQ: /en/news/4657245.
        !dependencies.isDemo && leagueID == .premierLeague && rows.count == 20 &&
            Set(rows.map(\.rank)) == Set(1...20) &&
            rows.allSatisfy { $0.team.leagueID == .premierLeague && $0.seasonLabel == "2026/27" }
    }

    private func tableFooter(count: Int, showZones: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if showZones {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { zoneLegend }
                    VStack(alignment: .leading, spacing: 7) { zoneLegend }
                }
                Text("欧战区按基础名额示意，实际资格以官方为准")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("共 \(count) 支球队")
                .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .accessibilityIdentifier("standings-table-footer")
    }

    @ViewBuilder private var zoneLegend: some View {
        ForEach(RankZone.allCases, id: \.self) { zone in
            Label {
                Text(zone.title).foregroundStyle(.primary)
            } icon: {
                Capsule().fill(zone.color).frame(width: 3, height: 13)
            }
            .font(.caption.weight(.medium))
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    // Header and numbers use the same column widths. The team name takes the remainder.
    @ViewBuilder
    private func statistics(_ row: Standing?, scale: CGFloat) -> some View {
        cell("场", row.map { String($0.played) }, width: 20 * scale)
        Group {
            cell("胜", row.map { String($0.won) }, width: 20 * scale)
            cell("平", row.map { String($0.drawn) }, width: 20 * scale)
            cell("负", row.map { String($0.lost) }, width: 20 * scale)
            cell("进失", row.map(goals), width: 45 * scale)
        }
        cell("净", row.map { difference($0.goalDifference) }, width: 31 * scale)
        cell("分", row.map { String($0.points) }, width: 30 * scale).fontWeight(.bold)
            .foregroundStyle(row == nil ? Color.secondary : Color.accentColor)
    }

    private func cell(_ heading: String, _ value: String?, width: CGFloat) -> some View {
        Text(value ?? heading).lineLimit(1).minimumScaleFactor(0.62)
            .monospacedDigit().frame(width: width)
    }
    private func standingsCrest(_ team: Team) -> some View {
        AsyncImage(url: team.crestURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else {
                Text(String(dependencies.localization.team(team.name).prefix(1)))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .tertiarySystemFill), in: Circle())
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }

    private func goals(_ row: Standing) -> String {
        guard let scored = row.goalsFor, let conceded = row.goalsAgainst else { return "—" }
        return "\(scored):\(conceded)"
    }
    private func difference(_ n: Int) -> String { n > 0 ? "+\(n)" : String(n) }

    private func record(_ row: Standing) -> String {
        var parts = ["\(row.played)场"]
        do {
            parts += ["\(row.won)胜", "\(row.drawn)平", "\(row.lost)负"]
            if let scored = row.goalsFor, let conceded = row.goalsAgainst {
                parts += ["进\(scored)球", "失\(conceded)球"]
            }
        }
        parts += ["净胜\(difference(row.goalDifference))", "\(row.points)分"]
        return parts.joined(separator: "，")
    }

    private var leagueColor: Color {
        switch leagueID {
        case .premierLeague: Color(red: 0.30, green: 0.13, blue: 0.43)
        case .laLiga: Color(red: 0.12, green: 0.34, blue: 0.67)
        case .bundesliga: Color(red: 0.62, green: 0.12, blue: 0.19)
        case .serieA: Color(red: 0.11, green: 0.22, blue: 0.54)
        case .ligue1: Color(red: 0.13, green: 0.34, blue: 0.36)
        default: Color(red: 0.17, green: 0.26, blue: 0.43)
        }
    }

    private func reload(clear: Bool = false, force: Bool = false) async {
        if dependencies.isDemo {
            await model.load(clear: clear) { try await dependencies.provider.standings(for: leagueID) }
            return
        }
        let cache = dependencies.standingsCache
        await model.load(clear: clear, cached: { cache.rows(leagueID) }, retryAfter: .seconds(8)) {
            try await cache.refresh(leagueID, provider: dependencies.provider, force: force)
        }
    }
}

#Preview("积分榜") {
    NavigationStack { StandingsView(leagueID: .premierLeague, dependencies: .preview()) }
}
