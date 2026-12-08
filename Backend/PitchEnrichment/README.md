# 静球 PitchAPI 可选详情补充（默认关闭）

只在 **已完赛**、手工核对的欧洲比赛详情中补射门图与逐脚 xG 合计。原有赛程、联赛、比分、阵容、事件和收藏编号不变。未启用、无对照、供应商故障、数据欠缺、比赛身份或终场比分不符均不显示；不请求点球大战或实时比分补充。客户端没有 PitchAPI Key，且不直接请求 PitchAPI。

## 内测准备（未部署）
1. 确认 PitchAPI 当期条款、数据权利与内测范围。用已有只读工具找实际赛况样本，并人工核对主客、赛事、北京时间/UTC 和终场比分。不同渠道 ID 不可互相推导。
2. 在专用测试 Worker 保存 `PITCHAPI_API_KEY` 加密 Secret；GitHub Actions Secret 不会自动同步。不得将 Key 写入代码、配置资产、命令参数或终端日志。
3. 由审核人向测试 Worker 提供 `PITCH_REVIEWED_MATCHES` JSON。键是静球已有 football-data.org 比赛数字 ID；每项需真实 PitchAPI 比赛 ID `match`、主客队 ID `home` / `away`、赛事 ID `league`、ISO 8601 开球时间 `kickoff`。不填未经验证的示例映射。确认 Worker 指向测试环境后再设置 `PITCH_ENABLED=true`；该地址只返回审核名单中的归一化射门小结，不做供应商通用代理。
4. 仅内部 App 的 `Assets.xcassets` 新增名为 `PitchEnrichmentURL` 的 Data Set，内容为该测试 Worker 的 HTTPS 基址（纯文本，无 Key、参数、账户信息）。验证原赛果未变，且同场比分一致才出现「射门图与预期进球」。失去任一道条件都回退到原界面。
5. 停用：在 Worker 将 `PITCH_ENABLED` 设回 `false`；后续构建拿掉该可选资源。无需切换主源或重置用户数据。

坐标按供应商进攻方向归一化定为 105 × 68 米，两队均从左往右攻；图上圆圈为主队、方块为客队，实心为进球，乌龙球不算射门 xG。无射门记录或字段不全不等于 0。Worker 带共享缓存及保守请求限速，密钥不会传出。

验证：
`node --test Backend/PitchEnrichment/worker.test.mjs`
`swift test --filter PitchShotSummaryTests`

官方合同：[PitchAPI Match](https://pitchapi.dev/docs/matches) · [Shots](https://pitchapi.dev/docs/shots) · [OpenAPI](https://pitchapi.dev/openapi.json)。本目录的离线测试不代表供应商实际样本已核对或已部署。
