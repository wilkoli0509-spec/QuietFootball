import SwiftUI
import FootballCore

@MainActor
struct MatchesView: View {
    let dependencies: AppDependencies
    let isActive: Bool
    let usesSidebarDates: Bool
    let select: ((FootballDestination?) -> Void)?
    @ObservedObject private var favorites: FavoritesStore

    init(dependencies: AppDependencies, offset: Binding<Int>, filter: Binding<LeagueID?>, live: Binding<Bool>, isActive: Bool = true, usesSidebarDates: Bool = false,
         select: ((FootballDestination?) -> Void)? = nil) {
        self.dependencies = dependencies
        _selectedOffset = offset
        _selectedCompetition = filter
        _liveOnly = live
        self.isActive = isActive
        self.usesSidebarDates = usesSidebarDates
        self.select = select
        _favorites = ObservedObject(wrappedValue: dependencies.favorites)
    }
    @StateObject private var model = ResourceViewModel<[FootballMatch]>()
    @Binding private var selectedOffset: Int
    @State private var blockedUntil = Date.distantPast
    @State private var forward = true
    @State private var dayAnchor = Date()
    @State private var showCalendar = false
    @State private var calendarDraft = Date()
    @State private var isVisible = true
    @Binding private var selectedCompetition: LeagueID?
    @Binding private var liveOnly: Bool
    @State private var requestedScope: QueryScope?
    private struct QueryScope: Hashable {
        let start: Date
        let competition: LeagueID?
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    private var taskKey: String { "\(isActive)-\(isVisible)-\(selectedOffset)-\(selectedCompetition?.rawValue ?? 0)-\(scenePhase)" }
    private var selectedSourceMissing: Bool {
        selectedCompetition?.isChinaCompetition == true && !dependencies.hasChinaFeed
    }
    private var visibleScope: QueryScope {
        QueryScope(start: FootballCalendar.day(offset: selectedOffset, relativeTo: dayAnchor).start,
                   competition: selectedCompetition)
    }
    var body: some View {
        VStack(spacing: 0) {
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
                if selectedOffset != 0 {
                    Button("今天") { chooseDay(0) }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        .accessibilityLabel("回到今天")
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, usesSidebarDates ? 12 : 18).padding(.vertical, 10)
            dateTabs.padding(.horizontal, 12).padding(.bottom, 4)
            GeometryReader { viewport in
            ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 4) {
                    competitionMenu.id("top")
                    if dependencies.isDemo { MockNotice() }
                    if selectedSourceMissing {
                        ContentUnavailableView("数据源未接入", systemImage: "antenna.radiowaves.left.and.right.slash",
                                               description: Text("中超和中国足协杯需要配置独立的数据源。"))
                    } else {
                        VStack(spacing: 12) {
                            fixtureCards
                        }
                        .id(visibleScope)
                        .transition(reduceMotion ? .identity : .asymmetric(
                                    insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                    removal: .opacity))

                    }
                }.animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: selectedOffset)
                    .frame(maxWidth: .infinity).padding(.horizontal, 12).padding(.vertical, 3)
                    .frame(minHeight: viewport.size.height, alignment: .top)
                    .contentShape(Rectangle())
            }
            .onChange(of: selectedOffset) { reader.scrollTo("top", anchor: .top) }
            }
            }
            .simultaneousGesture(dateSwipeGesture)
            .refreshable { await reload() }
        }
        .background(QuietSky().ignoresSafeArea())
        .navigationTitle("")
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showCalendar) { matchCalendar }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .onChange(of: selectedCompetition) { select?(nil) }
        .task(id: taskKey) {
            guard isActive, isVisible, scenePhase == .active, !selectedSourceMissing else { return }
            // Recent dates share one cacheable window. Older dates still recheck
            // a source that might have missed full time at the last visit.
            await reload(refresh: selectedOffset < -1)
            guard !dependencies.isDemo else { return }
            while !Task.isCancelled {
                let now = Date()
                let selectedDay = FootballCalendar.day(offset: selectedOffset, relativeTo: dayAnchor)
                let delay = ScoreRefreshPolicy.listInterval(day: selectedDay, matches: model.value ?? [], now: now)
                    ?? (selectedOffset == 0 ? 60 : 0)
                guard delay > 0 else { return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard !Task.isCancelled else { return }
                await reload(showCache: false)
            }
        }
    }

    private func chooseDay(_ day: Int) {
        guard !showCalendar, day != selectedOffset,
              FootballCalendar.matchDayOffsets.contains(day) else { return }
        forward = day > selectedOffset
        selectedOffset = day
        select?(nil)
    }

    private var dateSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24).onEnded { gesture in
            let dx = gesture.translation.width
            let dy = gesture.translation.height
            guard gesture.startLocation.x > 24, !showCalendar, Date() >= blockedUntil,
                  abs(dx) >= 64, abs(dx) > 2 * abs(dy),
                  dx * gesture.predictedEndTranslation.width > 0 else { return }
            blockedUntil = Date().addingTimeInterval(0.25)
            chooseDay(selectedOffset + (dx < 0 ? 1 : -1))
        }
    }

    private var competitionMenu: some View {
        HStack {
            Menu {
                Picker("选择赛事", selection: $selectedCompetition) {
                    Text("全部赛事").tag(nil as LeagueID?)
                    ForEach(LeagueID.allCases) { league in
                        Text(dependencies.localization.league(league)).tag(Optional(league))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(selectedCompetition.map { dependencies.localization.league($0) } ?? "全部赛事",
                      systemImage: "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.75)
                    .padding(.vertical, 7)
                    .padding(.horizontal, 10)
                    
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .layoutPriority(1)
            .accessibilityIdentifier("match-competition-filter")
            Color.clear
                .frame(minWidth: 2, maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityElement()
                .accessibilityLabel("左右滑动切换日期")
                .accessibilityIdentifier("scores-date-swipe-space")
            if !selectedSourceMissing {
                Button {
                    liveOnly.toggle()
                    // Don't leave the detail for a filtered-out row open beside the list.
                    select?(nil)
                } label: {
                    Label("进行中", systemImage: liveOnly ? "dot.radiowaves.left.and.right" : "circle.dotted")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 8).frame(minHeight: 44)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(liveOnly ? Color(uiColor: .systemGreen) : .primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                .accessibilityLabel("只看进行中的比赛")
                .accessibilityValue(liveOnly ? "已开启" : "已关闭")
                .accessibilityAddTraits(liveOnly ? .isSelected : [])
                .accessibilityIdentifier("match-live-filter")
            }
        }.frame(minHeight: 44)
    }

    @ViewBuilder private var fixtureCards: some View {
        let isCurrentScope = requestedScope == visibleScope
        let entries = isCurrentScope ? model.value : nil
        let errorMessage = isCurrentScope ? model.errorMessage : nil
        if let errorMessage {
            ErrorRow(message: errorMessage) { Task { await reload() } }
        }
        let now = Date()
        let matches = entries?.filter {
            (selectedCompetition == nil || $0.leagueID == selectedCompetition) &&
            (dependencies.isDemo || !ScoreRefreshPolicy.needsResultRefresh($0, now: now))
        } ?? []
        let hasUnconfirmed = !dependencies.isDemo && (entries?.contains {
            (selectedCompetition == nil || $0.leagueID == selectedCompetition) &&
            ScoreRefreshPolicy.needsResultRefresh($0, now: now)
        } ?? false)
        let displayed = liveOnly ? matches.filter { $0.status.isLive } : matches
        let waiting = errorMessage == nil && (entries == nil || (matches.isEmpty && hasUnconfirmed && model.isLoading))
        Group {
            if waiting {
                ScoreLoadingCard(title: hasUnconfirmed ? "正在更新比分" : "正在加载比赛")
            } else if !displayed.isEmpty {
                let followed = displayed.filter { favorites.teamIDs.contains($0.home.id) || favorites.teamIDs.contains($0.away.id) }
                let preferredIDs = Set(followed.map(\.id))
                if !followed.isEmpty {
                    followedCard(followed).transition(.opacity)
                }
                ForEach(LeagueID.allCases) { league in
                    let allInLeague = displayed.filter { $0.leagueID == league }
                    let remaining = allInLeague.filter { !preferredIDs.contains($0.id) }
                    if !remaining.isEmpty {
                        leagueCard(league, matches: remaining).transition(.opacity)
                    }
                }
            } else if errorMessage == nil && (!hasUnconfirmed || liveOnly && !matches.isEmpty) {
                ContentUnavailableView(liveOnly ? "暂无进行中的比赛" : "暂无比赛",
                                       systemImage: liveOnly ? "dot.radiowaves.left.and.right" : "sportscourt",
                                       description: Text(liveOnly ? "关闭「进行中」可查看全部赛程" : "所选日期暂无该范围的比赛"))
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: waiting)
        if hasUnconfirmed && errorMessage == nil && !model.isLoading {
            ErrorRow(message: matches.isEmpty ? "赛果暂未核实，已隐藏旧比分" : "部分赛果暂未核实，已隐藏旧比分") {
                Task { await reload() }
            }
        }
    }

    private var matchCalendar: some View {
        let today = Date()
        let offsets = FootballCalendar.matchDayOffsets
        let first = FootballCalendar.day(offset: offsets.lowerBound, relativeTo: today).start
        let last = FootballCalendar.day(offset: offsets.upperBound, relativeTo: today).start
        return NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    DatePicker("比赛日期", selection: $calendarDraft, in: first...last, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                    Text("日期按北京时间计算")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.horizontal)
            }
            .navigationTitle("比赛日历")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showCalendar = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("查看") { selectCalendarDay(calendarDraft) }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("回到今天") { selectCalendarDay(Date()) }
                        .accessibilityIdentifier("calendar-back-to-today")
                }
            }
        }
        .environment(\.calendar, FootballCalendar.calendar)
        .environment(\.timeZone, FootballCalendar.calendar.timeZone)
    }

    private func selectCalendarDay(_ day: Date) {
        let now = Date()
        let offset = FootballCalendar.matchDayOffset(from: now, to: day)
        dayAnchor = now
        forward = offset > selectedOffset
        selectedOffset = offset
        showCalendar = false
    }

    private func presentCalendar() {
        calendarDraft = FootballCalendar.day(offset: selectedOffset, relativeTo: dayAnchor).start
        showCalendar = true
    }

    private var dateTabs: some View {
        GeometryReader { area in
            let count: CGFloat = area.size.width < 345 ? 3 : (area.size.width > 560 ? 7 : 5)
            let cell = max(1, area.size.width / count)
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(FootballCalendar.matchDayOffsets, id: \.self) { offset in
                            dateCell(offset).frame(width: cell).id(offset)
                        }
                    }.scrollTargetLayout()
                }
                .contentMargins(.horizontal, max(0, (area.size.width - cell) / 2), for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
                .onAppear { reader.scrollTo(selectedOffset, anchor: .center) }
                .onChange(of: area.size.width) { reader.scrollTo(selectedOffset, anchor: .center) }
                .onChange(of: selectedOffset) {
                    select?(nil)
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        reader.scrollTo(selectedOffset, anchor: .center)
                    }
                }
            }
        }
        .frame(height: 58).padding(4).quietSurface(23)
        .accessibilityIdentifier("compact-date-strip")
    }

    private func dateCell(_ offset: Int) -> some View {
        let date = FootballCalendar.day(offset: offset, relativeTo: dayAnchor).start
        let title = FootballCalendar.matchDayTitle(offset: offset, date: date)
        let selected = selectedOffset == offset
        return Button {
            if Date() >= blockedUntil { chooseDay(offset) }
        } label: {
            VStack(spacing: 2) {
                Text(title).font(.caption)
                Text(FootballTime.day(date)).font(.caption.weight(.semibold)).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.72)
            .foregroundStyle(selected ? Color.white : .primary)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(selected ? QuietStyle.forest : Color.clear, in: RoundedRectangle(cornerRadius: 17))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45, maximumDistance: 9).onEnded { _ in
            blockedUntil = Date().addingTimeInterval(0.6)
            presentCalendar()
        })
        .accessibilityLabel(title).accessibilityValue(FootballTime.day(date))
        .accessibilityHint("长按打开比赛日历")
        .accessibilityAction(named: "打开比赛日历") { presentCalendar() }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func leagueCard(_ league: LeagueID, matches: [FootballMatch]) -> some View {
        let name = dependencies.localization.league(league)
        return VStack(spacing: 0) {
            leagueHeading(name, count: matches.count, league: league)
            if !matches.isEmpty {
                Divider()
                fixtureRows(matches, showsLeague: false)
            }
        }
        
    }

    private func followedCard(_ matches: [FootballMatch]) -> some View {
        VStack(spacing: 0) {
            Label("关注球队的比赛", systemImage: "star.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 14)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("followed-matches-heading")
            Divider()
            fixtureRows(matches, showsLeague: true)
        }
        
    }

    @ViewBuilder
    private func fixtureRows(_ matches: [FootballMatch], showsLeague: Bool) -> some View {
        ForEach(matches) { match in
            if match.id != matches.first?.id { Divider().padding(.horizontal, 12) }
            FootballLink(destination: .matchSummary(match), select: select) {
                VStack(spacing: 0) {
                    if showsLeague {
                        Text(dependencies.localization.league(match.leagueID))
                            .font(.caption2).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    }
                    MatchRow(match: match, localization: dependencies.localization)
                }
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("match-\(match.id)")
        }
    }

    private func leagueHeading(_ name: String, count: Int, league: LeagueID) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "shield.lefthalf.filled")
                .foregroundStyle(league == .premierLeague ? Color.purple : QuietStyle.accent)
                .font(.title2).accessibilityHidden(true)
            Text(name).font(.title3.bold()).foregroundStyle(.primary)
            Spacer()
            Text("\(count) 场").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9).frame(minHeight: 48).contentShape(Rectangle())
    }

    nonisolated private static func uniqueGames(_ games: [FootballMatch]) -> [FootballMatch] {
        var indices = [Int: Int]()
        var result = [FootballMatch]()
        for game in games {
            if let index = indices[game.id] {
                if game.updatedAt > result[index].updatedAt { result[index] = game }
            } else {
                indices[game.id] = result.count
                result.append(game)
            }
        }
        return result
    }

    private func reload(refresh: Bool = true, showCache: Bool = true) async {
        guard !selectedSourceMissing else { return }
        dayAnchor = Date()
        let interval = FootballCalendar.day(offset: selectedOffset, relativeTo: dayAnchor)
        let competition = selectedCompetition
        let scope = QueryScope(start: interval.start, competition: competition)
        let clear = requestedScope != scope
        requestedScope = scope
        let provider = dependencies.provider
        let loadCache: (() async -> [FootballMatch]?)?
        if clear || (showCache && model.value == nil) {
            loadCache = {
                let cached = await provider.cachedMatches(on: interval)
                return cached.map { Self.uniqueGames($0.filter { competition == nil || $0.leagueID == competition }) }
            }
        } else { loadCache = nil }
        let anchor = dayAnchor
        let useNearbyWindow = showCache && !refresh && (-1...1).contains(selectedOffset)
        let retryAfter: Duration?
        #if DEBUG
        // XCTest’s slow-score gate must survive variable simulator launch/AX time.
        // Normal builds retain the eight-second recovery path.
        retryAfter = dependencies.uiScoreFixtureGate == nil ? .seconds(8) : nil
        #else
        retryAfter = .seconds(8)
        #endif
        await model.load(clear: clear, cached: loadCache, retryAfter: retryAfter) {
            if let combined = provider as? CompetitionFootballProvider {
                if useNearbyWindow {
                    return Self.uniqueGames(try await combined.browseMatchDay(interval, relativeTo: anchor, competition: competition))
                }
                return Self.uniqueGames(try await combined.query(in: interval, competition: competition, fresh: refresh))
            }
            let matches: [FootballMatch]
            if refresh { matches = try await provider.refreshMatches(in: interval, teamIDs: nil) }
            else { matches = try await provider.matches(in: interval, teamIDs: nil) }
            return Self.uniqueGames(matches.filter { competition == nil || $0.leagueID == competition })
        }
    }
}
#Preview("比赛首页") { NavigationStack { MatchesView(dependencies: .preview(), offset: .constant(0), filter: .constant(nil), live: .constant(false)) } }
