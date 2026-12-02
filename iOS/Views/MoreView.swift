import SwiftUI

@MainActor
struct MoreView: View {
    let dependencies: AppDependencies
    var select: ((FootballDestination?) -> Void)? = nil
    var body: some View {
        List {
            FootballLink(destination: .virtualMatch, select: select) {
                Label("最终版界面预览（虚拟数据）", systemImage: "sportscourt")
            }
            NavigationLink("数据来源") {
                InfoPage(title: "数据来源", text: dependencies.isDemo ? "当前显示本地演示数据。" : "Football data provided by the Football-Data.org API. 比分延迟更新，时间均为北京时间。")
            }
            NavigationLink("关于我们") {
                InfoPage(title: "关于我们", text: "静球 · V\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")\n为中国足球迷提供简洁、快速的足球比赛信息。无广告、无社区。")
            }
            NavigationLink("语言") { InfoPage(title: "语言", text: "简体中文\n当前版本仅支持简体中文。") }
            NavigationLink("隐私政策") {
                InfoPage(title: "隐私政策", text: "收藏球队保存在本机。使用 football-data.org 时会向该服务请求比赛数据，并在本机缓存响应。")
            }
            if dependencies.canRetry {
                Button("数据源暂不可用 · 重试 football-data.org") { dependencies.retryConfiguredSource() }
            } else if !dependencies.isDemo {
                Text("数据来源：football-data.org · 比分延迟更新").font(.footnote).foregroundStyle(.secondary)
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
