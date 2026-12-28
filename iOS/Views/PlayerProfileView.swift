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
    @ViewBuilder let content: (@escaping (Player, Team) -> Void) -> Content
    @State private var selection: PlayerSelection?

    var body: some View {
        content { selection = PlayerSelection(player: $0, team: $1) }
            .sheet(item: $selection) { selected in
                NavigationStack {
                    PlayerProfileView(selection: selected, localization: localization, provider: provider, isDemo: isDemo)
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
    @State private var enriched: Player?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var player: Player { enriched ?? selection.player }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                PlayerAvatar(player: player, team: selection.team, diameter: 88)
                Text(localization.player(player)).font(.title2.bold())
                Text(localization.team(selection.team.name)).font(.subheadline).foregroundStyle(.secondary)
                if isDemo { Text("虚拟数据演示").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.vertical, 24)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading),
                                     count: typeSize.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 12) {
                if let position = player.position { field("位置", localization.position(position)) }
                if let shirt = player.shirtNumber { field("球衣号码", String(shirt)) }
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
            guard selection.player.id > 0, let provider else { return }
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
