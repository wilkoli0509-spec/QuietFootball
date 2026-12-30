import SwiftUI

@MainActor
struct MoreView: View {
    let dependencies: AppDependencies
    var select: ((FootballDestination?) -> Void)? = nil
    private var sourceDescription: String {
        if dependencies.isDemo { return "当前显示本地演示数据。" }
        let china = dependencies.hasChinaFeed ? "中超和中国足协杯：API-Football（静球数据服务）。" : "中超和中国足协杯：数据源尚未启用。"
        return "五大联赛和欧冠：Football data provided by the Football-Data.org API。\n\(china)\n比赛时间均为北京时间。比分时效取决于数据源。"
    }
    var body: some View {
        VStack(spacing: 0) {
            QuietMasthead {
                Text("v" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            List {
                Section {
                    NavigationLink { InfoPage(title: "数据来源", text: sourceDescription) } label: { Label("数据来源", systemImage: "server.rack") }
                    NavigationLink { InfoPage(title: "语言", text: "简体中文\n当前版本仅支持简体中文。") } label: { Label("语言", systemImage: "character.bubble") }
                    NavigationLink { InfoPage(title: "隐私政策", text: "收藏球队保存在本机。比赛数据来自 football-data.org 和启用后的静球数据服务，并可在本机缓存。") } label: { Label("隐私政策", systemImage: "hand.raised") }
                    NavigationLink { InfoPage(title: "关于我们", text: "静球 · V\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")\n为中国足球迷提供简洁、快速的足球比赛信息。无广告、无社区。") } label: { Label("关于我们", systemImage: "info.circle") }
                }
                Section {
                    FootballLink(destination: .virtualMatch, select: select) {
                        Label("最终版界面预览（虚拟数据）", systemImage: "sportscourt")
                            .accessibilityHint("打开一场虚构比赛，不会切换真实数据源。")
                    }
                    if dependencies.canRetry {
                        Button("数据源暂不可用 · 重试 football-data.org") { dependencies.retryConfiguredSource() }
                    } else if !dependencies.isDemo {
                        Text("比分时效取决于数据源").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .contentMargins(.top, 8, for: .scrollContent)
            .scrollContentBackground(.hidden).quietEntrance()
        }
        .background(QuietSky().ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}
@MainActor
private struct InfoPage: View {
    let title: String
    let text: String
    var body: some View {
        ScrollView { Text(text).frame(maxWidth: .infinity, alignment: .leading).padding() }
            .toolbar(.visible, for: .navigationBar).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
