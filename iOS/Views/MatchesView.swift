import SwiftUI
import FootballCore

@MainActor
struct MatchesView: View {
    let dependencies: AppDependencies
    let isActive: Bool
    let usesSidebarDates: Bool
    let select: ((FootballDestination?) -> Void)?
    @ObservedObject private var favorites: FavoritesStore

    init(dependencies: AppDependencies, isActive: Bool = true, usesSidebarDates: Bool = false,
         select: ((FootballDestination?) -> Void)? = nil) {
        self.dependencies = dependencies
        self.isActive = isActive
        self.usesSidebarDates = usesSidebarDates
        self.select = select
        _favorites = ObservedObject(wrappedValue: dependencies.favorites)
    }
    @StateObject private var model = ResourceViewModel<[FootballMatch]>()
    @State private var selectedOffset = 0
    @GestureState(resetTransaction: Transaction(animation: .easeOut(duration: 0.18))) private var dragX: CGFloat = 0
    @State private var forward = true
    @State private var datePage = 0
    @State private var dayAnchor = Date()
    @State private var showCalendar = false
    @State private var calendarDraft = Date()
    @State private var isVisible = true
    @State private var selectedCompetition: LeagueID?
    @State private var liveOnly = false
    @State private var requestedScope: QueryScope?
    private struct QueryScope: Hashable {
        let start: Date
        let competition: LeagueID?
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .headline) private var tabWidth: CGFloat = 76
    @ScaledMetric(relativeTo: .headline) private var stripHeight: CGFloat = 58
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
                Image(systemName: "soccerball").font(.title2.bold()).foregroundStyle(QuietStyle.accent)
                Text("静球").font(.system(size: 24, weight: .bold)).tracking(1)
                Text("QuietFootball").font(.system(size: 16, weight: .semibold, design: .rounded))
                    .italic().foregroundStyle(QuietStyle.accent)
                Spacer(minLength: 2)
                Button {
                    calendarDraft = FootballCalendar.day(offset: selectedOffset, relativeTo: dayAnchor).start
                    showCalendar = true
                } label: {
                    Image(systemName: "calendar")
                        .font(.body.weight(.medium))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .quietSurface(22)
                .accessibilityLabel("打开比赛日历")
                .accessibilityIdentifier("match-calendar")
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 18).padding(.vertical, 10)
            dateTabs.padding(.horizontal, 12).padding(.bottom, 4)
            GeometryReader { viewport in
            ScrollView {
                LazyVStack(spacing: 12) {
                    competitionMenu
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
                        .offset(x: reduceMotion ? 0 : dragX)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.27), value: selectedOffset)
                    }
                }.frame(maxWidth: .infinity).padding(.horizontal, 12).padding(.vertical, 14)
                    .frame(minHeight: viewport.size.height, alignment: .top)
                    .background { dateSwipeSurface }
            }
            }
            .refreshable { await reload() }
        }
        .background(QuietStyle.canvas.ignoresSafeArea())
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

    private var dateSwipeSurface: some View {
        Color.clear
            .contentShape(Rectangle())
            .simultaneousGesture(dateSwipeGesture)
            .accessibilityHidden(true)
    }

    private var dateSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 25)
            .updating($dragX) { drag, delta, _ in
                let x = drag.translation.width
                guard abs(x) > abs(drag.translation.height) * 1.65,
                      FootballCalendar.matchDayOffsets.contains(selectedOffset + (x < 0 ? 1 : -1)) else { return }
                delta = min(88, max(-88, x * 0.45))
            }.onEnded { drag in
                let movement = drag.translation
                guard abs(movement.width) >= 55, abs(movement.width) > abs(movement.height) * 1.65 else { return }
                let next = selectedOffset + (movement.width < 0 ? 1 : -1)
                guard FootballCalendar.matchDayOffsets.contains(next) else { return }
                forward = next > selectedOffset
                selectedOffset = next
                datePage = Int((Double(next + 1) / 3).rounded(.down))
                select?(nil)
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
                      systemImage: "line.3.horizontal.decrease.circle")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.75)
                    .padding(.vertical, 7)
                    .padding(.horizontal, 10)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .layoutPriority(1)
            .accessibilityIdentifier("match-competition-filter")
            Color.clear
                .frame(minWidth: 2, maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .simultaneousGesture(dateSwipeGesture)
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
        datePage = Int((Double(offset + 1) / 3).rounded(.down))
        showCalendar = false
    }

    private var dateTabs: some View {
        GeometryReader { geometry in
            if usesSidebarDates || geometry.size.width < 335 {
                compactDateTabs
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(FootballCalendar.matchDayOffsets, id: \.self) { offset in
                                dayButton(offset, width: geometry.size.width / 5).id(offset)
                            }
                        }
                        .padding(.horizontal, max(0, geometry.size.width * 0.4))
                    }
                    .scrollIndicators(.hidden)
                    .onAppear { proxy.scrollTo(selectedOffset, anchor: .center) }
                    .onChange(of: selectedOffset) {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.27)) { proxy.scrollTo(selectedOffset, anchor: .center) }
                        select?(nil)
                    }
                    .onChange(of: geometry.size.width) { proxy.scrollTo(selectedOffset, anchor: .center) }
                }
            }
        }
        .frame(height: stripHeight)
        .quietSurface(22)
    }

    // A fixed three-date page leaves equal margins without showing clipped weekdays.
    // Swiping still opens earlier/later days in the original 181-day window.
    private var compactDateTabs: some View {
        TabView(selection: $datePage) {
            ForEach(-30...30, id: \.self) { page in
                HStack(spacing: 0) {
                    ForEach((page * 3 - 1)...(page * 3 + 1), id: \.self) { offset in
                        if FootballCalendar.matchDayOffsets.contains(offset) {
                            dayButton(offset, expands: true)
                        } else {
                            Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .tag(page)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .accessibilityIdentifier("compact-date-strip")
        .onAppear { datePage = Int((Double(selectedOffset + 1) / 3).rounded(.down)) }
        .onChange(of: selectedOffset) { select?(nil) }
    }

    private func dayButton(_ offset: Int, expands: Bool = false, width: CGFloat? = nil) -> some View {
        let day = FootballCalendar.day(offset: offset, relativeTo: dayAnchor).start
        let title = FootballCalendar.matchDayTitle(offset: offset, date: day)
        let date = FootballTime.day(day)
        let selected = offset == selectedOffset
        return Button { forward = offset > selectedOffset; selectedOffset = offset } label: {
            VStack(spacing: 3) {
                Text(title).font(.caption.weight(.medium))
                Text(date).font(.subheadline.weight(.medium)).monospacedDigit()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(selected ? Color.white : .primary)
            .frame(minWidth: expands ? 0 : (width ?? tabWidth), maxWidth: expands ? .infinity : (width ?? tabWidth))
            .frame(height: stripHeight)
            .background {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(QuietStyle.forest.opacity(selected ? 1 : 0))
                    .padding(4)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.19), value: selected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(date)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func leagueCard(_ league: LeagueID, matches: [FootballMatch]) -> some View {
        let name = dependencies.localization.league(league)
        return VStack(spacing: 0) {
            leagueHeading(name)
            if !matches.isEmpty {
                Divider()
                fixtureRows(matches, showsLeague: false)
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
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
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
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

    private func leagueHeading(_ name: String) -> some View {
        HStack(spacing: 4) {
            Text(name).font(.headline.bold()).foregroundStyle(.primary)
            Spacer()
        }
        .padding(.horizontal, 14).frame(minHeight: 44).contentShape(Rectangle())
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
                return cached?.filter { competition == nil || $0.leagueID == competition }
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
                    return try await combined.browseMatchDay(interval, relativeTo: anchor, competition: competition)
                }
                return try await combined.query(in: interval, competition: competition, fresh: refresh)
            }
            let matches: [FootballMatch]
            if refresh { matches = try await provider.refreshMatches(in: interval, teamIDs: nil) }
            else { matches = try await provider.matches(in: interval, teamIDs: nil) }
            return matches.filter { competition == nil || $0.leagueID == competition }
        }
    }
}
#Preview("比赛首页") { NavigationStack { MatchesView(dependencies: .preview()) } }
