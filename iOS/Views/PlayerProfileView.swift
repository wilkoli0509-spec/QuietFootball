import SwiftUI
import FootballCore

struct PlayerSelection: Identifiable {
    let player: Player
    let team: Team
    var id: Int { player.id }
}

struct PlayerProfileHost<Content: View>: View {
    let localization: FootballEntityLocalization
    var provider: (any FootballDataProvider)? = nil
    var isDemo: Bool
    var match: FootballMatch? = nil
    @ViewBuilder let content: (@escaping (Player, Team) -> Void) -> Content
    @State private var selection: PlayerSelection?

    var body: some View {
        content { selection = PlayerSelection(player: $0, team: $1) }
            .sheet(item: $selection) { selected in
                NavigationStack {
                    PlayerProfileView(selection: selected, localization: localization, provider: provider, isDemo: isDemo, match: match)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("完成") { selection = nil } }
                        }
                }
                .presentationDragIndicator(.visible)
            }
    }
}

private struct PlayerProfileView: View {
    let selection: PlayerSelection
    let localization: FootballEntityLocalization
    let provider: (any FootballDataProvider)?
    let isDemo: Bool
    let match: FootballMatch?
    @State private var stats: [String: Double] = [:]
    private struct Performance: Decodable {
        let matchID: Int
        let kickoff: Double
        let players: [String: [String: Double]]
    }
    private var measures: [String] {
        ["minutes_played", "goals", "assists", "saves", "total_shots", "accurate_passes", "chances_created", "touches", "recoveries", "tackles_won", "expected_goals"].filter { stats[$0] != nil }
    }
    private let labels = ["minutes_played":"出场分钟","goals":"进球","assists":"助攻","saves":"扑救","total_shots":"射门","accurate_passes":"成功传球","chances_created":"创造机会","touches":"触球","recoveries":"夺回球权","tackles_won":"抢断成功","expected_goals":"预期进球"]
    @State private var enriched: Player?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var player: Player { enriched ?? selection.player }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                PlayerAvatar(player: player, team: selection.team, diameter: 104)
                Text(localization.player(player)).font(.title2.bold())
                if localization.player(player) != player.officialName {
                    Text(player.officialName).font(.subheadline).foregroundStyle(.secondary)
                }
                Text(localization.team(selection.team.name)).font(.subheadline).foregroundStyle(.secondary)
                if isDemo { Text("虚拟数据演示").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.vertical, 24)
            if !measures.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("本场表现").font(.headline)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: 16) {
                        ForEach(measures, id: \.self) { key in
                            VStack(spacing: 4) {
                                Text((stats[key] ?? 0).formatted(.number.precision(.fractionLength(0...2))))
                                    .font(.system(.title2, design: .rounded).bold()).monospacedDigit()
                                Text(labels[key] ?? key).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }.padding(16).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal).frame(maxWidth: 600)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading),
                                     count: typeSize.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 12) {
                if let position = player.position { field("位置", localization.position(position)) }
                if let shirt = player.shirtNumber { field("球衣号码", String(shirt)) }
                if let h = player.heightCM { field("身高", "\(h) cm") }
                if let date = player.dateOfBirth { field("出生日期", date) }
                if let age = player.age() { field("年龄", "\(age) 岁") }
                if let nationality = player.nationality, !nationality.isEmpty { field("国籍", countryName(nationality)) }
                if let end = player.contractUntil { field("合同到期", end) }
            }
            .padding(.horizontal).frame(maxWidth: 600)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("球员情报").navigationBarTitleDisplayMode(.inline)
        .task(id: selection.id) {
            guard let match, match.status == .finished, selection.player.id < 0, !isDemo,
                  let report = await MatchInsights.fetch(Performance.self, group: "performance", id: match.id),
                  !Task.isCancelled, report.matchID == match.id, abs(report.kickoff - match.kickoff.timeIntervalSince1970) < 1 else { return }
            stats = report.players[String(selection.player.id)] ?? [:]
        }
        .task(id: selection.id) {
            guard let provider else { return }
            let result = await provider.playerProfile(selection.player, teamID: selection.team.id)
            if !Task.isCancelled { enriched = result }
        }
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.body.weight(.semibold)).monospacedDigit()
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private func countryName(_ value: String) -> String {
        if value == "England" { return "英格兰" }
        let english = Locale(identifier: "en_US")
        let region = value.count == 2 ? value.uppercased() : Locale.Region.isoRegions.first {
            english.localizedString(forRegionCode: $0.identifier)?.caseInsensitiveCompare(value) == .orderedSame
        }?.identifier
        return region.flatMap { Locale(identifier: "zh_Hans").localizedString(forRegionCode: $0) } ?? value
    }
}

struct PlayerAvatar: View {
    let player: Player
    let team: Team
    let diameter: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(teamColor)
            if let shirt = player.shirtNumber {
                Text("\(shirt)").font(.system(size: diameter * 0.42, weight: .bold)).monospacedDigit().foregroundStyle(.white)
            } else {
                Image(systemName: "person.fill").font(.system(size: diameter * 0.48)).foregroundStyle(.white)
            }
            if let url = player.photoURL {
                CachedPlayerPhoto(url: url).id(url)
            }
        }
        .frame(width: diameter, height: diameter).clipShape(Circle())
        .overlay { Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1.5) }
        .accessibilityHidden(true)
    }

    private var teamColor: Color {
        let color = team.clubColors?.components(separatedBy: "/").first?.trimmingCharacters(in: .whitespaces).lowercased()
        switch color {
        case "blue": return Color(red: 0.11, green: 0.30, blue: 0.63)
        case "claret": return Color(red: 0.53, green: 0.12, blue: 0.25)
        case "red": return Color(red: 0.65, green: 0.12, blue: 0.16)
        case "green": return Color(red: 0.06, green: 0.38, blue: 0.22)
        case "black": return .black
        default: return Color(uiColor: .darkGray)
        }
    }
}

private struct CachedPlayerPhoto: View {
    let url: URL
    @State private var image: UIImage?
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 48_000_000, diskPath: "qf-avatars")
        config.httpMaximumConnectionsPerHost = 5
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    var body: some View {
        Color.clear.overlay {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task(id: url) {
            let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 8)
            guard let (data, response) = try? await Self.session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  response.mimeType?.hasPrefix("image/") == true, data.count <= 1_500_000,
                  !Task.isCancelled, let photo = UIImage(data: data) else { return }
            image = photo
        }
    }
}

enum MatchInsights {
    static func fetch<T: Decodable & Sendable>(_ type: T.Type, group: String, id: Int) async -> T? {
        guard id > 0, ["season", "performance"].contains(group) else { return nil }
        let path = "wilkoli0509-spec/QuietFootball"
        for origin in ["https://raw.githubusercontent.com/\(path)/qf-insights-v016", "https://cdn.jsdelivr.net/gh/\(path)@qf-insights-v016"] {
            guard !Task.isCancelled, let url = URL(string: "\(origin)/\(group)/\(id).json") else { return nil }
            guard let (bytes, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 6)),
                  response.url == url, (response as? HTTPURLResponse)?.statusCode == 200, bytes.count < 300000,
                  let payload = try? JSONDecoder().decode(T.self, from: bytes) else { continue }
            return payload
        }
        return nil
    }
}
