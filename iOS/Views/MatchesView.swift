import SwiftUI
import FootballCore

@MainActor
struct MatchesView: View {
    let dependencies: AppDependencies
    var isActive = true
    var usesSidebarDates = false
    var select: ((FootballDestination?) -> Void)? = nil
    @StateObject private var model = ResourceViewModel<[FootballMatch]>()
    @State private var selectedOffset = 0
    @State private var datePage = 0
    @State private var dayAnchor = Date()
    @State private var isVisible = true
    @State private var requestedDayStart: Date?
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .headline) private var tabWidth: CGFloat = 76
    @ScaledMetric(relativeTo: .headline) private var stripHeight: CGFloat = 58
    private var taskKey: String { "\(isActive)-\(isVisible)-\(selectedOffset)-\(scenePhase)" }
    var body: some View {
        VStack(spacing: 0) {
            dateTabs
            Divider()
            ScrollView {
                LazyVStack(spacing: 12) {
                    if dependencies.isDemo { MockNotice() }
                    if let message = model.errorMessage {
                        ErrorRow(message: message) { Task { await reload() } }
                    }
                    if let matches = model.value, !matches.isEmpty {
                        ForEach(LeagueID.allCases) { league in
                            let group = matches.filter { $0.leagueID == league }
                            if !group.isEmpty { leagueCard(league, matches: group) }
                        }
                    } else {
                        if model.value == nil && (model.isLoading || model.errorMessage == nil) {
                            ProgressView("加载比赛").font(.caption).padding()
                        } else {
                            ContentUnavailableView("暂无比赛", systemImage: "sportscourt",
                                                   description: Text("所选日期暂无五大联赛比赛"))
                        }
                    }
                }.frame(maxWidth: .infinity).padding(.horizontal, 12).padding(.vertical, 14)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .refreshable { await reload() }
        }
        .navigationTitle("比赛")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .task(id: taskKey) {
            guard isActive, isVisible, scenePhase == .active else { return }
            await reload(refresh: selectedOffset == 0)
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
    private var dateTabs: some View {
        GeometryReader { geometry in
            if usesSidebarDates || geometry.size.width <= 360 {
                compactDateTabs
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(FootballCalendar.matchDayOffsets, id: \.self) { offset in
                                dayButton(offset).id(offset)
                            }
                        }
                        .padding(.horizontal, max(0, (geometry.size.width - tabWidth) / 2))
                    }
                    .scrollIndicators(.hidden)
                    .onAppear { proxy.scrollTo(selectedOffset, anchor: .center) }
                    .onChange(of: selectedOffset) {
                        withAnimation { proxy.scrollTo(selectedOffset, anchor: .center) }
                        select?(nil)
                    }
                    .onChange(of: geometry.size.width) { proxy.scrollTo(selectedOffset, anchor: .center) }
                }
            }
        }
        .frame(height: stripHeight)
        .background(Color(uiColor: .systemBackground))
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

    private func dayButton(_ offset: Int, expands: Bool = false) -> some View {
        let day = FootballCalendar.day(offset: offset, relativeTo: dayAnchor).start
        let title = FootballCalendar.matchDayTitle(offset: offset, date: day)
        let date = FootballTime.day(day)
        let selected = offset == selectedOffset
        return Button { selectedOffset = offset } label: {
            VStack(spacing: 3) {
                Text(title).font(.headline.weight(selected ? .bold : .regular))
                Text(date).font(.caption).monospacedDigit()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(selected ? Color.primary : .secondary)
            .frame(minWidth: expands ? 0 : tabWidth, maxWidth: expands ? .infinity : tabWidth)
            .frame(height: stripHeight)
            .overlay(alignment: .bottom) {
                if selected { Capsule().fill(.primary).frame(width: 28, height: 3) }
            }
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
            FootballLink(destination: .standings(league), select: select) {
                HStack(spacing: 4) {
                    Text(name).font(.headline.bold()).foregroundStyle(.primary)
                    Spacer()
                    Text("积分榜").font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(name)积分榜")
            Divider()
            ForEach(matches) { match in
                if match.id != matches.first?.id { Divider().padding(.horizontal, 12) }
                FootballLink(destination: .match(match.id), select: select) {
                    MatchRow(match: match, localization: dependencies.localization)
                        .padding(.horizontal, 10)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("match-\(match.id)")
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func reload(refresh: Bool = true, showCache: Bool = true) async {
        dayAnchor = Date()
        let interval = FootballCalendar.day(offset: selectedOffset, relativeTo: dayAnchor)
        let clear = requestedDayStart != interval.start
        requestedDayStart = interval.start
        let provider = dependencies.provider
        let loadCache: (() async -> [FootballMatch]?)?
        if clear || (showCache && model.value == nil) {
            loadCache = { await provider.cachedMatches(on: interval) }
        } else { loadCache = nil }
        await model.load(clear: clear, cached: loadCache) {
            if refresh { return try await provider.refreshMatches(in: interval, teamIDs: nil) }
            return try await provider.matches(in: interval, teamIDs: nil)
        }
    }
}
#Preview("比赛首页") { NavigationStack { MatchesView(dependencies: .preview()) } }
