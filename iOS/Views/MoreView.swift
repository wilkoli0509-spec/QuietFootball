import SwiftUI

@MainActor
struct MoreView: View {
    var body: some View {
        List {
            NavigationLink("数据来源") {
                InfoPage(title: "数据来源", text: "当前版本全部使用本地演示数据，比分、排名和球员信息均不代表真实赛况。后续计划经自有后端接入 API-Football / API-Sports。")
            }
            NavigationLink("关于我们") {
                InfoPage(title: "关于我们", text: "静球 · V0.1 Phase 1\n为中国足球迷提供简洁、快速的足球比赛信息。无广告、无社区。")
            }
            NavigationLink("语言") { InfoPage(title: "语言", text: "简体中文\n当前版本仅支持简体中文。") }
            NavigationLink("隐私政策") {
                InfoPage(title: "隐私政策", text: "此页面为占位内容，并非正式隐私政策。当前演示版本没有网络请求、账号或分析 SDK；收藏球队仅保存在本机。正式发布前将补充完整隐私政策。")
            }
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
