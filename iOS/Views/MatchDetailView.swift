import SwiftUI
import FootballCore

@MainActor
struct MatchDetailView: View {
    let id: Int
    let dependencies: AppDependencies
    var isActive = true
    var summary: FootballMatch? = nil
    @State private var selectedPanel: DetailPanel = .events
    @State private var supplement: PitchDetail?
    @State private var retry = 0
    @State private var pitchSummary: PitchShotSummary?
    @StateObject private var model = ResourceViewModel<MatchDetail>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        let primary = model.value.flatMap { resultIsSafe($0.match) ? $0 : nil }
        let detail = primary.map { supplement?.applying(to: $0) ?? $0 }
        let pitchMatch = primary?.match
        let verifiedPitch = pitchMatch.flatMap { match in pitchSummary.flatMap { $0.matches(match) ? $0 : nil } }
        let pitchTaskKey = pitchMatch.map { "\($0.id)-\($0.status)-\($0.score?.home ?? -1)-\($0.score?.away ?? -1)-\(isActive)-\(retry)" }
        let waiting = detail == nil && model.errorMessage == nil && (model.isLoading || model.value == nil)
        PlayerProfileHost(localization: dependencies.localization, provider: dependencies.isDemo ? nil : dependencies.provider,
                          isDemo: dependencies.isDemo, match: pitchMatch) { openPlayer in
            List {
                if dependencies.isDemo { MockNotice().listRowInsets(EdgeInsets()) }
                if let match = displayedMatch {
                    MatchDetailHeader(match: match, venue: model.value?.venue, localization: dependencies.localization,
                                      showResult: resultIsSafe(match))
                    FollowMatchTeams(home: match.home, away: match.away, favorites: dependencies.favorites,
                                     localization: dependencies.localization)
                }
                if let upcoming = displayedMatch, upcoming.status == .scheduled, upcoming.kickoff > Date() {
                    PreMatchPreview(match: upcoming, dependencies: dependencies, active: isActive && scenePhase == .active, retry: retry)
                        .id(upcoming.id)
                }
                if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } } }
                if let detail {
                    detailBody(detail, pitch: verifiedPitch, openPlayer: openPlayer)
                } else if model.errorMessage == nil {
                    if waiting {
                        ScoreLoadingCard(title: "正在加载比赛详情", showsLeague: false, rows: 2)
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    } else {
                        ErrorRow(message: "比赛详情暂未核实") { Task { await reload() } }
                    }
                }
            }
            .listSectionSpacing(8)
            .contentMargins(.top, 6, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(QuietSky().ignoresSafeArea())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: waiting)
        }
        .toolbar(.visible, for: .navigationBar)
        .tint(QuietStyle.accent)
        .navigationTitle("比赛详情").navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload(); retry += 1 }
        .task(id: pitchTaskKey) {
            guard isActive, !dependencies.isDemo, let pitchMatch,
                  pitchMatch.status == .finished else { return }
            if let bytes = NSDataAsset(name: "PitchFixture\(pitchMatch.id)")?.data,
               let local = try? JSONDecoder().decode(PitchDetail.self, from: bytes),
               local.matches(pitchMatch) {
                supplement = local
                pitchSummary = local.summary
                if retry == 0 { return }
            }
            let result = await PitchDetail.load(for: pitchMatch)
            guard !Task.isCancelled else { return }
            if let result {
                supplement = result
                if let chart = result.summary, chart.matches(pitchMatch) {
                    pitchSummary = chart
                    return
                }
            }
            guard let provider = dependencies.pitchShots else { return }
            let loaded = await provider.summary(for: pitchMatch)
            guard !Task.isCancelled else { return }
            pitchSummary = loaded
        }
        .task(id: "\(id)-\(scenePhase)-\(isActive)") {
            guard isActive, scenePhase == .active else { return }
            await reload()
            guard !dependencies.isDemo else { return }
            while !Task.isCancelled {
                let match = displayedMatch
                if let match, !resultIsSafe(match) { return }
                guard let delay = ScoreRefreshPolicy.detailInterval(status: match?.status, kickoff: match?.kickoff, now: Date()) else { return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard !Task.isCancelled else { return }
                await reload()
            }
        }
    }
    @ViewBuilder
    private func detailBody(_ detail: MatchDetail, pitch: PitchShotSummary?, openPlayer: @escaping (Player, Team) -> Void) -> some View {
        let basePanels = DetailPanel.available(for: detail)
        let panels = pitch == nil || basePanels.contains(.statistics) ? basePanels : basePanels + [.statistics]
        let selected = panels.contains(selectedPanel) ? selectedPanel : panels.first
        if panels.count > 1, let selected {
            Picker("比赛详情栏目", selection: Binding(get: { panels.contains(selectedPanel) ? selectedPanel : selected }, set: { next in
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { selectedPanel = next }
            })) {
                ForEach(panels, id: \.self) { panel in
                    Text(panel == .events ? "赛况" : panel.rawValue).tag(panel)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("real-match-panels")
            .listRowBackground(Color.clear)
        }
        if selected == .events {
            KeyMatchEvents(detail: detail, localization: dependencies.localization)
        }
        if selected == .statistics, let pitch {
            Section("射门图与预期进球") {
                PitchShotGraphic(summary: pitch)
            }
        }
        if let selected {
            MatchDetailSections(detail: detail, localization: dependencies.localization,
                                visiblePanel: selected, showsHeader: false, openPlayer: openPlayer)
        } else if model.errorMessage == nil && detail.match.status != .scheduled {
            Text("数据源暂未提供本场的事件、阵容或统计")
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
        }
    }

    private var displayedMatch: FootballMatch? {
        let seed = summary.flatMap { $0.id == id ? $0 : nil }
        guard let loaded = model.value?.match else { return seed }
        guard let seed else { return loaded }
        let seedSafe = resultIsSafe(seed)
        let loadedSafe = resultIsSafe(loaded)
        if seedSafe != loadedSafe { return seedSafe ? seed : loaded }
        if seed.status == .finished && loaded.status != .finished { return seed }
        if loaded.status == .finished && seed.status != .finished { return loaded }
        return seed.updatedAt > loaded.updatedAt ? seed : loaded
    }

    private func resultIsSafe(_ match: FootballMatch) -> Bool {
        dependencies.isDemo || !ScoreRefreshPolicy.needsResultRefresh(match, now: Date())
    }

    private func reload() async {
        let provider = dependencies.provider
        let readCache: (() async -> MatchDetail?)?
        if model.value == nil { readCache = { await provider.cachedMatchDetail(id: id) } }
        else { readCache = nil }
        await model.load(cached: readCache) { try await provider.refreshMatchDetail(id: id) }
    }
}
#Preview("比赛详情") { NavigationStack { MatchDetailView(id: 2010, dependencies: .preview()) } }


// Match details use the same persistent team list as the Following tab.
// Keep controls outside the scoreboard's combined accessibility element.
@MainActor
private struct FollowMatchTeams: View {
    let home: Team
    let away: Team
    @ObservedObject var favorites: FavoritesStore
    let localization: FootballEntityLocalization

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                followButton(home)
                followButton(away)
            }
            VStack(spacing: 6) {
                followButton(home)
                followButton(away)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowBackground(Color.clear)
    }

    private func followButton(_ team: Team) -> some View {
        let name = localization.team(team.name)
        let followed = favorites.teamIDs.contains(team.id)
        return Button {
            favorites.toggle(team.id)
        } label: {
            Label(followed ? "已关注\(name)" : "关注\(name)",
                  systemImage: followed ? "star.fill" : "star")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 8)
                .foregroundStyle(followed ? Color.accentColor : Color.primary)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("关注\(name)")
        .accessibilityValue(followed ? "已关注" : "未关注")
        .accessibilityAddTraits(followed ? .isSelected : [])
        .accessibilityIdentifier("detail-follow-team-\(team.id)")
    }
}

@MainActor
private struct KeyMatchEvents: View {
    let detail: MatchDetail
    let localization: FootballEntityLocalization

    private var incidents: [MatchEvent] {
        detail.events
            .filter { ($0.kind == .goal || $0.kind == .redCard) &&
                ($0.teamID == detail.match.home.id || $0.teamID == detail.match.away.id) }
            .sorted { ($0.minute, $0.addedMinute ?? 0, $0.id) < ($1.minute, $1.addedMinute ?? 0, $1.id) }
    }

    var body: some View {
        let events = incidents
        if !events.isEmpty {
            Section("进球与红牌") {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        side(detail.match.home, incidents: events)
                        Divider()
                        side(detail.match.away, incidents: events)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        side(detail.match.home, incidents: events)
                        Divider()
                        side(detail.match.away, incidents: events)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityIdentifier("key-match-events")
            }
        }
    }

    private func side(_ team: Team, incidents: [MatchEvent]) -> some View {
        let events = incidents.filter { $0.teamID == team.id }
        return VStack(alignment: .leading, spacing: 8) {
            Text(localization.team(team.name)).font(.subheadline.weight(.semibold))
            if events.isEmpty {
                Text("暂无记录").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(events) { event in
                let minute = "\(event.minute)" + (event.addedMinute.map { "+\($0)" } ?? "") + "′"
                let name = event.player.map { localization.player($0) } ?? "球员待确认"
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: event.kind == .goal ? "soccerball" : "rectangle.portrait.fill")
                        .foregroundStyle(event.kind == .redCard ? Color.red : .secondary)
                        .accessibilityHidden(true)
                    Text(minute).monospacedDigit().fixedSize()
                    Text(name).fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(localization.event(event.kind))，\(minute)，\(name)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


private struct PitchShotGraphic: View {
    let summary: PitchShotSummary
    private let home = Color(uiColor: .systemBlue)
    private let away = Color(uiColor: .systemOrange)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("主队 xG \(summary.homeXG.formatted(.number.precision(.fractionLength(2))))")
                Spacer()
                Text("客队 xG \(summary.awayXG.formatted(.number.precision(.fractionLength(2))))")
            }
            .font(.subheadline.monospacedDigit().weight(.semibold))
            Canvas { context, size in
                let field = CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8)
                let chalk = Color(uiColor: .secondaryLabel)
                context.stroke(Path(field), with: .color(chalk), lineWidth: 1)
                for edge in [field.minX, field.maxX - field.width * 0.157] {
                    let area = CGRect(x: edge, y: field.minY + field.height * 0.2, width: field.width * 0.157, height: field.height * 0.6)
                    context.fill(Path(area), with: .color(chalk.opacity(0.07)))
                }
                let r = field.width * 9.15 / 105
                context.stroke(Path(ellipseIn: CGRect(x: field.midX-r, y: field.midY-r,width: 2*r,height: 2*r)), with: .color(chalk.opacity(0.6)))
                var center = Path()
                center.move(to: CGPoint(x: field.midX, y: field.minY))
                center.addLine(to: CGPoint(x: field.midX, y: field.maxY))
                context.stroke(center, with: .color(chalk), lineWidth: 1)
                for end in [field.minX, field.maxX - field.width * 16.5 / 105] {
                    let box = CGRect(x: end, y: field.minY + field.height * 0.2,
                                     width: field.width * 16.5 / 105, height: field.height * 0.6)
                    context.stroke(Path(box), with: .color(chalk), lineWidth: 0.75)
                }
                for shot in summary.shots where !shot.ownGoal {
                    let x = field.minX + CGFloat(shot.side == .home ? shot.x : 105 - shot.x) / 105 * field.width
                    let y = field.minY + CGFloat(shot.side == .home ? shot.y : 68 - shot.y) / 68 * field.height
                    let radius = 3 + CGFloat(shot.xg) * 5
                    let bounds = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    let color = shot.side == .home ? home : away
                    let point = shot.side == .home ? Path(ellipseIn: bounds) : Path(bounds)
                    if shot.goal { context.fill(point, with: .color(color)) }
                    else { context.stroke(point, with: .color(color), lineWidth: 1.4) }
                }
            }
            .aspectRatio(105.0 / 68, contentMode: .fit)
            .background(Color.teal.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
            Text("● 主队向右攻　■ 客队向左攻　实心为进球")
                .font(.caption)
            Text("xG 为射门机会质量；不含乌龙球。来源：PitchAPI。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("pitch-shot-summary")
    }
}

@MainActor
private struct PreMatchPreview: View {
    let match: FootballMatch
    let dependencies: AppDependencies
    let active: Bool
    let retry: Int
    @State private var ranks: [Standing] = []
    @State private var home: [FootballMatch] = []
    @State private var away: [FootballMatch] = []
    @State private var meetings: [FootballMatch] = []
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = 0
    @State private var showMeetings = false
    @State private var meetingsLoaded = false
    @State private var meetingsFailed = false
    private var key: String { "\(match.id)-\(retry)-\(attempt)-\(active)" }

    var body: some View {
        Section("赛前预览") {
            HStack {
                Label("距开球", systemImage: "clock")
                Spacer()
                Text(match.kickoff, style: .relative).monospacedDigit()
            }
            .accessibilityIdentifier("prematch-countdown")

            if ranks.count == 2 {
                ForEach(ranks) { row in
                    HStack {
                        TeamCrest(team: row.team)
                        Text(dependencies.localization.team(row.team.name))
                        Spacer()
                        Text("第\(row.rank)名 · \(row.played)场 \(row.points)分")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }.font(.subheadline)
                }
            }
        }
        .task(id: key) { await load() }
        Section("近期战绩 · 最近五场可用赛果") {
            if !home.isEmpty { form(match.home, home) }
            if !away.isEmpty { form(match.away, away) }
            if loading && (home.isEmpty || away.isEmpty) { Text("正在读取近期赛果…").font(.footnote).foregroundStyle(.secondary) }
            else if failed {
                Button("部分战绩未能加载，点此重试") { attempt += 1 }
            } else if home.isEmpty || away.isEmpty {
                Text("部分球队暂无可核实的近期赛果").font(.footnote).foregroundStyle(.secondary)
            }
        }
        Section {
            DisclosureGroup("历史交锋", isExpanded: $showMeetings) {
                if meetingsFailed {
                    Button("重新加载交锋记录") { attempt += 1 }
                } else if !meetingsLoaded {
                    Text("正在读取交锋记录…")
                } else if meetings.isEmpty {
                    Text("暂无可核实的交锋记录").foregroundStyle(.secondary)
                } else {
                    ForEach(meetings) { row in
                        if let score = row.score {
                            VStack(spacing: 4) {
                                Text(FootballTime.historyDay(row.kickoff))
                                    .font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    Text(dependencies.localization.team(row.home.name)).frame(maxWidth: .infinity)
                                    Text("\(score.home) - \(score.away)").monospacedDigit()
                                    Text(dependencies.localization.team(row.away.name)).frame(maxWidth: .infinity)
                                }.font(.subheadline)
                            }
                        }
                    }
                }
            }
            .task(id: "\(key)-\(showMeetings)") {
                guard showMeetings, active else { return }
                meetingsFailed = false
                do {
                    let source = dependencies.provider as? any MatchHistorySource
                    let rows = try await source?.history(before: match, teamID: nil) ?? []
                    try Task.checkCancellation()
                    meetings = rows
                    meetingsLoaded = true
                } catch { if !Task.isCancelled { meetingsFailed = true } }
            }
        }
    }

    private func form(_ team: Team, _ rows: [FootballMatch]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                TeamCrest(team: team)
                Text(dependencies.localization.team(team.name)).font(.subheadline.weight(.medium))
                Spacer()
                Text("左侧最新 · 主队在前").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 5) {
                ForEach(rows) { row in
                    if let score = row.score {
                        let local = row.home.id == team.id
                        let opponent = local ? row.away : row.home
                        let diff = local ? score.home - score.away : score.away - score.home
                        let result = diff == 0 ? "平" : (diff > 0 ? "胜" : "负")
                        let color: Color = diff == 0 ? .secondary : (diff > 0 ? QuietStyle.accent : .red)
                        VStack(spacing: 5) {
                            TeamCrest(team: opponent, size: 23)
                            Text("\(score.home)-\(score.away)").monospacedDigit()
                            Text((local ? "主" : "客") + result)
                                .foregroundStyle(color).frame(maxWidth: .infinity)
                                .padding(.vertical, 3).background(color.opacity(0.10), in: Capsule())
                        }
                        .font(.caption).frame(maxWidth: .infinity).lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(FootballTime.day(row.kickoff))，\(dependencies.localization.team(row.home.name)) \(score.home) 比 \(score.away) \(dependencies.localization.team(row.away.name))，\(result)")
                    }
                }
            }
        }
    }

    private func ordered(_ table: [Standing]) -> [Standing] {
        [match.home.id, match.away.id].compactMap { id in table.first { $0.team.id == id } }
    }

    private func load() async {
        guard active else { return }
        loading = true
        failed = false
        if match.leagueID.hasStandings {
            let cache = dependencies.standingsCache
            if let table = cache.rows(match.leagueID) {
                ranks = ordered(table)
            }
        }
        if let source = dependencies.provider as? any MatchHistorySource {
            async let first: Void = loadForm(source, team: match.home.id)
            async let second: Void = loadForm(source, team: match.away.id)
            _ = await (first, second)
        }
        guard !Task.isCancelled else { return }
        loading = false
        // Ranks already have a local snapshot. Reserve the first network slots for form.
        await loadTable()
    }

    private func loadForm(_ source: any MatchHistorySource, team: Int) async {
        if let rows = await source.cachedForm(before: match, teamID: team), !rows.isEmpty, !Task.isCancelled {
            if team == match.home.id { home = rows } else { away = rows }
        }
        guard !Task.isCancelled else { return }
        do {
            let rows = try await source.history(before: match, teamID: team)
            try Task.checkCancellation()
            if team == match.home.id { home = rows } else { away = rows }
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func loadTable() async {
        guard match.leagueID.hasStandings else { return }
        if let rows = try? await dependencies.standingsCache.refresh(match.leagueID, provider: dependencies.provider), !Task.isCancelled {
            ranks = ordered(rows)
        }
    }
}
