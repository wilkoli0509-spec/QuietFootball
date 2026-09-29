# 静球 / QuietFootball — V0.1 Phase 1

面向中国足球迷的极简 iOS 比分应用。`QuietFootball / 静球` 是工程占位名称。
**本阶段全部为 Mock 数据，不是真实赛程、排名、阵容或比分。未连接任何足球 API。**

## 当前交付状态

- 已编写 SwiftUI App Shell、比赛首页、五大联赛积分榜、比赛详情、关注页面及本地收藏。
- 已提供可直接打开的 Xcode 工程、共享 Scheme、本地 Swift Package 和 17 个 XCTest 测试方法（含 3 个原生页面验收测试）。
- 已通过 Linux 可运行的工程结构静态检查；**未验证 Swift 编译、XCTest 执行或 SwiftUI Preview 渲染**。交付环境没有 Swift、Xcode 或模拟器，不能将静态检查视为编译通过。
- 此交付是待 Mac 验收的 Phase 1 源码，不能视为已验证可发布的 App。

## 在 Mac 上打开

1. 使用支持 iOS 17 SDK 的 Xcode 15 或更新版本，并安装一个 iOS 17+ 模拟器。
2. 打开 `QuietFootball.xcodeproj`，选择共享 Scheme `QuietFootball`。
3. 选择 iPhone 模拟器并运行。模拟器无需填写 Team；真机运行需设置自己的签名 Team / Bundle Identifier。
4. 无第三方 Swift 包、无 API Key、无服务端启动步骤。FootballCore 是本地 package。
5. 命令行完整检查：`bash Scripts/verify_macos.sh`。脚本依次运行核心测试、模拟器构建、App 层及 UI 测试，并导出原生截图。远程验证采用 Xcode 16+ 的截图导出工具。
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
└── .github/workflows/ios.yml     # Mac 构建与测试；未在本次交付执行
```

## 本阶段范围

| 内容 | 状态 |
|---|---|
| 三个 Tab：比赛 / 关注 / 更多 | 已实现 |
| 昨天 / 今天 / 明天，按五大联赛分组 | 已实现；启动默认今天 |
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

页面方向已获得产品确认，当前不追加新功能。已增加手动触发的 macOS 验证、原生 UI 测试、运行日志、截图导出与离线画面审核页。只有连接代码仓库并真正运行远程任务后，才能给出编译 / 测试结果；当前均未运行。工作流不在每次 push 自动启动，避免未经检查就消耗构建额度。

新增详细阶段状态见 `Docs/NativeMilestone.md`。模拟器输出无法直接安装在 iPhone；签名及 TestFlight 是模拟器验证通过后的单独步骤。
