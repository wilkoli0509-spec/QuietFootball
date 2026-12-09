# 静球：换源前对比（不接入生产）

现有欧洲赛程、积分榜和比分继续使用 football-data.org。中超和足协杯中转仍未部署。此目录只提供候选数据源的后端验证工具；不更改 App、既有缓存、账号、套餐和 TestFlight。

## 顺序
1. 先试 [PitchAPI 免费档](https://pitchapi.dev/free-football-api)，对照 [赛事目录](https://pitchapi.dev/leagues)、[阵容文档](https://pitchapi.dev/docs/lineups)、[实时文档](https://pitchapi.dev/docs/live)。先只验证候选源；通过后也只在内部验收给欧洲单场补阵容、射门图及 xG。未确认的首发要标「预计阵容」；未知与零值分开。
2. 用 [API-Football 免费档](https://www.api-football.com/pricing) 在既有中转架构之外先核对 [覆盖](https://www.api-football.com/coverage)：中超及中国足协杯当季是否能取，事件、阵容、统计分别记录。返回空、HTTP 429 和套餐限制分别记录，不自动视为没有比赛。免费档 100 次/日，不能作为全量比分轮询；六小时每分钟只打一条聚合请求也需 360 次，尚未计详情。
3. 付费分两条：只要欧洲比分更快且保持低改造成本，考虑 football-data.org Livescores（官网 €12/月）；需要现有赛事和国内赛事统一接入、且真实样本通过，优先 API-Football Pro（官网目前 $16/月、7,500 次/日，结账前核价）。不因 PitchAPI 提供付费档就买；免费档已提供主要字段，付费主要是推送和提高限额。

## 只读验证
Node 20+，无需安装包。通过后端环境或受限密钥管理提供 `FOOTBALL_DATA_TOKEN`、`PITCHAPI_API_KEY` 或 `APISPORTS_KEY`。不要把密钥塞到客户端、仓库、命令参数、日志或聊天。缺哪把密钥就跳过该服务。

```bash
node --test Backend/ProviderCheck/probe.test.mjs
node Backend/ProviderCheck/probe.mjs 2026-12-09
node Backend/ProviderCheck/probe.mjs <北京时间日期> <PitchAPI-ID或-> <API-Football-ID或-> <football-data-ID或->
```

第一条运行离线模拟测试。第二条取当日候选赛程、提供各家 ID。第三条只对手工确认的同场 ID 查详情，每次最多 10 个只读请求；不含自动轮询和自动重试，遇到限额或供应商错误停止该供应商。字段和样本数量不等于赛季覆盖率；HTTP 响应速度不是比赛比分延迟。探针返回 UTC 观察时间，比分以人工核对的官方比赛中心为准。

## 放行条件
- 对照本周一轮欧冠和一个五大联赛周末，先跑 6–10 场（涵盖跨北京时间零点、开赛、进球、完场），另选至少一场中超、一场足协杯历史样本核对国内覆盖；赛程、同场身份与最终比分必须一致，有差异先解释，不自动切源。
- 对选中的比赛记进球和终场「首次被观察到」的时间；样本需要定频观测才能比较，报告必须写采样周期，不能靠接口响应耗时替代。另看两队首发的 confirmed、时间戳、逐脚 xG 是否存在及异常缺失。
- 不在 App 使用供应商 ID 联结赛况。先用赛事、赛季、UTC 开球和主客队做人工审核的 ID 对照；32 强/预选轮等不同赛制不可硬匹配。保留球队关注 ID 与中文名。切换前用服务器开关，仅内部让候选源补详情，保留旧源比分、缓存和回滚开关。同一场不将两个来源的相冲数据拼成一个比分。额度共享、缓存与限速需服务端生效。
- 内部样本验证不是公开授权。公开上线前核对 [PitchAPI 条款](https://pitchapi.dev/terms) 和 [API-Football 条款](https://www.api-football.com/terms) 以及数据和队徽等所需权利；供应商并不保证你取得第三方权利。

当前状态：工具的离线测试通过；未使用真实候选 Key，未验证可用赛季、进球延迟、数据齐全程度，未部署或切换。
