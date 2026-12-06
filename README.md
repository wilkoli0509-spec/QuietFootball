# 静球 / QuietFootball — V0.1 Phase 1

面向中国足球迷的极简 iOS 比分应用。`QuietFootball / 静球` 是工程占位名称。
TestFlight 内测可用 football-data.org v4 获取五大联赛及欧冠当前赛季数据（免费版比分延迟更新）。在 GitHub Actions 配置可选 Secret `FOOTBALL_DATA_TOKEN`；构建将其写入 App 内的 `FootballDataToken` 数据资源。内测包中的凭据可被提取。空 token、Preview 和 UI 测试使用演示数据。

比赛列表按所选北京日合并查询五大联赛和欧冠。打开或回到今日比赛时先显示可用快照，同时请求新比分；在前台观看时，进行中约每 45 秒请求一次，今日没有进行中赛事约每 60 秒检查一次。比赛详情也会在前台自动更新，完场后停止轮询。刷新频率不等于数据源的比分延迟。打开积分榜时读取该联赛的榜单，缓存 4 小时。进入详情才请求事件和阵容。比赛列表和详情遇到网络错误时尽量保留可用快照，没有数据时显示重试入口，不用虚构比分填补。积分榜和关注也在单页显示错误，不因补充数据源失败切到演示。每台设备串行调用并持久化最近一分钟的请求记录，同一 token 在多台设备上的总配额由供应商统一执行。

中超及中国足协杯通过独立的静球数据服务接入。部署 `Backend/ChinaFeed/` 并验证供应商赛季权限后，把服务的公开 HTTPS 地址设为 GitHub Actions 仓库变量 `CHINA_FEED_BASE_URL`。API-Football Key 只放服务端，不进安装包。未部署或未配置时，选择国内赛事会看到「数据源未接入」，欧美比赛不受影响。中国足协杯是淘汰赛，不显示积分榜。生产联调时可用[2026 足协杯决赛](https://www.thecfa.cn/qttz/20261124/38495.html)作已知赛程样本（上海海港对云南玉昆，北京时间 12 月 6 日 19:00）；这个参考不是 App 实测结果。

## 演示版交付记录

- 已编写 SwiftUI App Shell、比赛首页、五大联赛积分榜、比赛详情、关注页面及本地收藏。
- 已提供可直接打开的 Xcode 工程、共享 Scheme、本地 Swift Package 和 17 个 XCTest 测试方法（含 3 个原生页面验收测试）。
- 已在 GitHub Actions 的 Xcode 16.4 / iOS 18.6 和 Xcode 26.6 / iOS 26 模拟器完成原生编译、17 个测试与 11 张截图导出；产品经理已确认前者画面可进入真机内测准备。新版系统的视觉细节留待后续打磨。
- Apple Developer Program 会员尚未开通。当前先完成无签名 Release 归档检查，再由负责人开通会员，使用 TestFlight 在 iPhone 上测试。

## 在 Mac 上打开

1. 使用 Xcode 26 或更新版本，并安装一个 iOS 17+ 模拟器；上传 App Store Connect 必须使用 iOS 26 SDK 或更新版本。
2. 打开 `QuietFootball.xcodeproj`，选择共享 Scheme `QuietFootball`。
3. 选择 iPhone 模拟器并运行。模拟器无需填写 Team；真机运行需设置自己的签名 Team / Bundle Identifier。
4. 无第三方 Swift 包、无 API Key、无服务端启动步骤。FootballCore 是本地 package。
5. 命令行完整检查：`bash Scripts/verify_macos.sh`。脚本依次运行核心测试、模拟器构建、App 层及 UI 测试，并导出原生截图。
6. 在 Xcode Canvas 打开 `AppShell.swift`、`MatchesView.swift`、`StandingsView.swift`、`MatchDetailView.swift`、`FollowingView.swift` 检查 `#Preview`；参考 `Docs/Validation.md`。

## 项目结构

```text
QuietFootball/
├── QuietFootball.xcodeproj/      # iOS App + App 单元测试 + UI 验收测试；共享 Scheme
├── Package.swift                # 本地 FootballCore 库及核心单元测试
├── Sources/FootballCore/
│   ├── Models.swift             # 供应商无关的领域模型
│   ├── FootballDataProvider.swift# async provider、北京时间和缓存策略常量
│   ├── MockFootballDataProvider.swift
│   ├── FootballEntityLocalization.swift
│   └── FavoritesRepository.swift
├── iOS/
│   ├── App/                     # Composition root、依赖注入
│   ├── ViewModels/               # 异步状态容器、收藏状态
│   ├── Views/                    # Shell、比赛、积分榜、详情、关注、更多
│   ├── Tests/                    # App 层状态与并发测试
│   └── UITests/                  # 原生页面流程与截图
├── Tests/FootballCoreTests/      # 领域、Mock、本地持久化测试
├── Scripts/                     # 工程生成、静态检查、Mac 验证
├── Docs/
│   ├── Architecture.md
│   ├── BackendPlan.md
│   └── Validation.md
└── .github/workflows/            # Mac 验证和手动 TestFlight 上传
```

## 演示版范围

| 内容 | 状态 |
|---|---|
| 三个 Tab：比赛 / 关注 / 更多 | 已实现 |
| 横向日期条，按五大联赛分组 | 前后各 90 天，启动默认今天 |
| 比赛状态、比分及前台刷新调度 | 已实现；Mock 比分固定，不宣称真实实时数据 |
| 五大联赛积分榜全部指定字段 | 已实现；演示节选，不是完整赛季榜单 |
| 比赛详情：事件、首发、基础统计 | 已实现；无高级分析 |
| 收藏球队及近期比赛 | 已实现；本机保存；过去 7 天至未来 7 天 |
| 数据来源 / 关于 / 语言 / 隐私占位 | 已实现；语言仅简体中文 |
| 球队及球员模型、已确认转会模型 | 已定义 |
| 球队独立页面、球员独立页面 | 留待后续 V0.1 阶段 |
| 联赛赛程 / 积分榜 / 转会三分段页面 | 当前只交付积分榜页面；完整联赛页面后续实现 |
| 真实 Backend、API-Football、共享缓存 | 仅设计；本阶段没有网络实现 |

没有增加新闻、社区、账号、推送、广告、订阅、AI、直播或博彩功能。没有复制 FotMob 的素材、代码、图标或界面。

## 演示说明

- 21 支示例球队、每个日期 10 场示例比赛。英超包含用户列举的五支球队，其他联赛各四支。
- 每个示例比赛日仅覆盖前三天窗口；收藏窗口更宽但不会生成窗口外比赛。
- 昨天全部结束；今天每个联赛一场进行中、一场未开始；明天全部未开始。状态是固定演示，不依据真实开球时间演进。
- 球员使用明确的“示例球员”数据，特意包含未翻译英文名以检验回退；不代表真实阵容或球员国籍。
- 球队中文名称缺失时显示 `球队 #ID`；球员缺少中文名称时显示 officialName，不自动音译。
- 大字模式下积分榜可横向滚动，以保留全部列。使用系统颜色与 SF Symbols，支持随系统浅色 / 深色切换。

详细技术决策见 `Docs/Architecture.md`；后端接入清单见 `Docs/BackendPlan.md`。

## 2026-09-29：进入原生测试版准备阶段

页面方向已获得产品确认，当前不追加新功能。GitHub Actions [第 6 次运行](https://github.com/wilkoli0509-spec/QuietFootball/actions/runs/36558019043)（commit `f759799`）用 Xcode 26.6 通过原生构建、17 个测试和 11 张截图导出。TestFlight 签名与上传尚未运行。工作流不在每次 push 自动启动。

阶段记录见 `Docs/NativeMilestone.md`；免年费 Windows 真机试装见 `Docs/FreeWindowsDeviceTest.md`，后续 TestFlight 见 `Docs/TestFlightSetup.md`。模拟器输出无法直接安装在 iPhone。
