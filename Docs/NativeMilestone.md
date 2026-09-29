# 原生测试版里程碑 · 2026-09-29

## 节点 A：原生画面已确认

GitHub Actions [第 5 次运行](https://github.com/wilkoli0509-spec/QuietFootball/actions/runs/36555905575) 在 macOS、Xcode 16.4、iPhone SE / iOS 18.6 模拟器上通过：原生构建、核心单元测试 10 项、App 状态测试 4 项、UI 测试 3 项，并导出 11 张真实截图。产品经理看过原生画面，确认当前状态可进入下一步；细节留待后续改善。数据仍为显著标记的 Mock。

## 节点 B：iPhone 可安装版进行中

- 已增加 1024×1024 临时 App 图标及资源引用。它服务于内测包，正式品牌视觉可再修改。
- 已将手动验证工作流改为 macOS 26。GitHub Actions [第 6 次运行](https://github.com/wilkoli0509-spec/QuietFootball/actions/runs/36558019043) 使用 Xcode 26.6 / iOS 26 iPhone Air 模拟器，通过原生编译、17 项测试与 11 张截图导出；新系统浮动 Tab 栏的细节留待真机体验阶段观察。
- 已准备手动 TestFlight 上传工作流；签名能力仍须会员开通后用实际账号验证。
- 产品经理目前没有 Apple Developer Program 会员，现有 Windows 电脑与 iPhone、iPad。先尝试免费个人账号配合 AltServer 的本机侧载；工程侧提供不含凭据的未签名设备 IPA。详见 [FreeWindowsDeviceTest.md](FreeWindowsDeviceTest.md)。
- App Store Connect 签名上传与 TestFlight 邀请均未完成，后续会员步骤见 [TestFlightSetup.md](TestFlightSetup.md)。真实设备体验要检查找比赛、返回、滚动、收藏、重启和后台恢复。

## 节点 C：真实数据尚未开始

真机原生交互验收后，再进入 Backend / API-Football。球队、球员、转会独立页面仍留在后续 V0.1 范围。当前不追加功能。
