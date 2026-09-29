# 不付 Apple 年费的 Windows + iPhone / iPad 真机试装

此流程只供本人短期体验当前 Mock 数据版本。仓库云端生成**未签名** iOS 安装包；用户在自己的 Windows 电脑上让 AltServer 以自己的 Apple Account 为自己的设备签名。未签名包直接传到手机无法打开，且此路径尚待首次实机验证。2026-09-29 的[第 2 次设备构建](https://github.com/wilkoli0509-spec/QuietFootball/actions/runs/36563714465)已成功，工程方检查了 IPA 的格式、包名、arm64 编译、最低系统版本及设备类型；这仍不能代替真实侧载结果。

## 工程侧

1. 在私有 GitHub 仓库 Actions 手动运行 **Unsigned iPhone and iPad preview**。它使用 Xcode 26 的 `generic/platform=iOS` Release 构建，不读取 Apple 凭据，也不上传 App Store Connect。
2. 运行通过后下载 `QuietFootball-Unsigned-Device-IPA` 附件，解压得到 `QuietFootball-unsigned.ipa`。附件在仓库保留 7 天；它不是可直接安装的签名 App。
3. iPhone 和 iPad 共用这个构建（工程支持两种设备类型），每台设备由用户分别在本机侧载。测试包名为 `com.wilkoli0509spec.quietfootball.preview`，以后转 TestFlight 可能采用不同包名，届时本机收藏不自动迁移。第一次实机失败时以 AltServer 的确切错误排查，不把云端构建通过等同于安装成功。

## 用户的 Windows 电脑

1. 按 [AltStore 官方 Windows 安装说明](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)安装 AltServer 及其要求的 Apple 版 iTunes / iCloud，连接解锁的 iPhone 或 iPad，并在设备上信任电脑。
2. 按住 **Shift** 点击 Windows 通知区域的 AltServer 图标，选择 **Sideload .ipa…**，选取下载的 `QuietFootball-unsigned.ipa`，再选目标设备。[AltServer 官方说明](https://faq.altstore.io/release-notes/altserver)列出了 Windows 的 Shift 菜单和 iPhone / iPad 支持。
3. AltServer 如提示 Apple Account 登录，只在自己电脑上的该程序中完成；不要把密码、验证码或 IPA 发到聊天里。设备若要求信任开发者和开启开发者模式，依屏幕提示完成。可先只在 iPhone 试装，再决定是否装到 iPad。

## 限制

- Apple 免费账号的 Personal Team 设备签名会过期，约 7 天后需要重新安装。AltServer 直接侧载也说明要每 7 天手动重装。
- 这不是 TestFlight：没有邀请链接、自动分发或长期稳定的安装。系统、Apple 账号状态与 AltServer 版本可能影响首次安装；尚未在用户设备上完成验证。
- 此阶段数据仍全是 Mock；真机只验交互、滚动、重启持久化和可读性。
