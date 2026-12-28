# 静球赛后详情

适用于五大联赛与欧冠。football-data.org 负责赛程、主客队、比分和比赛状态。PitchAPI 只补充已完赛比赛。中国赛事、直播和推送保持原有逻辑。

## 数据流

1. 默认分支的 `.github/workflows/qf-pitch-cache.yml` 在 UTC 12–23 点每小时的 17、47 分及 0、3、6、9 点的 17 分计划刷新近三个 UTC 日，GitHub 可能延迟执行。脚本固定在 `62605edecfcf1c035a179e13306d3664a9e27640`。更新脚本后，需先验证新版本，再修改默认分支工作流中的固定提交。
2. 后台只用 GitHub Secrets 的 PITCHAPI_API_KEY 与 FOOTBALL_DATA_TOKEN。经赛事、双方队名、开球时间与终场比分匹配，重复候选跳过。事件需逐队对平进球数。射门图另核对射门数与各方进球数，含乌龙或数据不足时隐藏。阵型按坐标排序，阵型不合时仍提供名单。首发位置按阵型行推断，替补按供应商分类。
3. Swift 校验通过才向独立的 qf-match-cache 分支写入 v1/比赛编号.json。公开字段包括比赛信息、球员名字、头像链接、号码、位置、事件、统计与射门数据。不会存储图片文件或 PitchAPI 密钥。变为私有仓库后定时任务停止，需迁移公开读取入口。公开仓库的 GitHub 计划任务可能因长期无活动而停用。
4. 内测包在编译前运行 `python3 Scripts/bundle_pitch.py pitch-cache/v1`，读取固定快照的最近 140 场。已有本地数据时下拉刷新可请求线上更新。仅在原比分详情可用时补充。网络依次尝试 GitHub Raw 与 jsDelivr，头像从 PitchAPI CDN 获取，失败显示号码或默认图标。
5. 排查先核对主源比赛编号、UTC 时间、主客顺序和比分，再查缓存分支对应文件与审核日志。暂停更新可停用缓存工作流。已打包的数据仍留在已有安装包中，移除需发新版。

## 验证

- [113 场数据投影与 Swift 校验](https://github.com/wilkoli0509-spec/QuietFootball/actions/runs/52213034868)
- [在线增量刷新和 Swift 下载](https://github.com/wilkoli0509-spec/QuietFootball/actions/runs/52213389250)
- [数据快照](https://github.com/wilkoli0509-spec/QuietFootball/tree/c5c96ebb579584c3f677fa61e6a78f14dbec2cb8/v1)
- 内测样本为北京时间 2026-12-26 23:00 富勒姆对布莱顿，编号 560708。核对 0–4、22 位首发、18 位替补、9 项统计、19 个事件与 25 次射门。头像链接存在不代表每张都能下载或人物身份已核实。
