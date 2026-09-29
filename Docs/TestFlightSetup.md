# 静球 · iPhone 内测安装准备

当前阶段仅提供 Mock 数据。TestFlight 是安装到 iPhone 后验证手感的渠道，不代表已接入真实比分或对公众上架。

## 目前状态

- iOS 18.6 模拟器的原生画面和导航已由产品经理确认可进入下一步；细节待后续打磨。
- 工程已加入临时 App 图标和手动触发的 TestFlight 上传工作流；图标可以在正式品牌确定后替换。
- Apple Developer Program 尚未开通，故无法签名上传，也没有可安装邀请。
- App Store Connect 自 2026-04-28 起要求上传使用 Xcode 26 / iOS 26 SDK。验证工作流已在 Xcode 26.6 / iOS 26 模拟器通过 17 项测试及 11 张截图；签名上传仍须会员开通后实测。

## 未来转向 TestFlight 时

当前先走 [Windows 免费真机试装](FreeWindowsDeviceTest.md)，无需现在支付年费。将来需要 TestFlight 邀请和稳定分发时，再用计划持有此 App 的 Apple Account 在 [Apple Developer Program 官方页面](https://developer.apple.com/programs/enroll/)开通会员。Apple 标价每年 99 美元，实际金额按地区显示。请保留账号控制权；不要在聊天中发送密码、双重验证代码或私钥。

## 会员开通后的工程步骤

1. 在 Apple Developer / App Store Connect 注册唯一 Bundle ID，并建立“静球”iOS App 记录。记录中的 Bundle ID 必须与打包输入一致。此操作固定首个 App 身份，先由产品经理确认账号归属。
2. 在 App Store Connect 的“用户和访问 > 集成”生成具有必要权限的团队 API Key，记下 Issuer ID 与 Key ID，下载一次 `.p8`。在 GitHub 仓库 Settings > Secrets and variables > Actions 中设置 `APPLE_TEAM_ID`、`ASC_ISSUER_ID`、`ASC_KEY_ID`、`ASC_API_KEY_P8`。私钥只进入 GitHub Actions Secret，不进仓库和聊天。
3. 工程方已经运行仓库 Actions 的 **Native iPhone validation**，确认 Xcode 26 编译、17 个测试与截图导出；后续改动仍应重跑。
4. 手动运行 **TestFlight internal build**，填入已注册的 Bundle ID。工作流用 Xcode 26 云端签名、上传到 App Store Connect；不把签名包作为公开 GitHub 附件保存。
5. 待 Apple 处理完构建，在 App Store Connect > TestFlight 将构建分配给内部测试人员。产品经理收到邀请后在 iPhone 安装 TestFlight，接受邀请并安装静球。

签名能力和上传流程须在会员开通后用实际账号验证；当前不将工作流存在视为已分发成功。

## 真机体验重点

打开比赛、切换日期与联赛、进入详情、收藏并重启、后台恢复、浅色与深色模式。所有赛况有演示数据标记，体验结论集中在交互和可读性。
