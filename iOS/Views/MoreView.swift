import SwiftUI

@MainActor
struct MoreView: View {
    let isDemo: Bool
    var body: some View {
        List {
            NavigationLink("数据来源") {
                InfoPage(title: "数据来源", text: isDemo ? "当前版本使用本地演示数据。" : "API-Football（API-Sports）提供五大联赛 2025/26 赛季的数据。时间均为北京时间；离线时优先显示已缓存的数据。")
            }
            NavigationLink("关于我们") {
                InfoPage(title: "关于我们", text: "静球 · V0.1 Phase 1\n为中国足球迷提供简洁、快速的足球比赛信息。无广告、无社区。")
            }
            NavigationLink("语言") { InfoPage(title: "语言", text: "简体中文\n当前版本仅支持简体中文。") }
            NavigationLink("隐私政策") {
                InfoPage(title: "隐私政策", text: isDemo ? "当前演示版本使用本地数据，收藏球队仅保存在本机。" : "App 向 API-Football 请求足球数据，缓存与收藏球队保存在本机。")
            }
            if !isDemo { Text("数据来源：API-Football").font(.footnote).foregroundStyle(.secondary) }
        }.navigationTitle("更多").navigationBarTitleDisplayMode(.inline)
    }
}
@MainActor
private struct InfoPage: View {
    let title: String
    let text: String
    var body: some View {
        ScrollView { Text(text).frame(maxWidth: .infinity, alignment: .leading).padding() }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
