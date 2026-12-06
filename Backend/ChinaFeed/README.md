# 静球中国赛事中继
中超和中国足协杯走独立的 API-Football 数据源。欧冠仍使用 App 已接入的 football-data.org；现有账户不必为了欧冠升档。API-Football 的[覆盖页](https://www.api-football.com/coverage/)列出 China / Super League 和 China / FA Cup（不是 England / FA Cup），每赛季、每场可用字段可能不同；[套餐](https://www.api-football.com/pricing)的免费额度为 100 次/日，有赛季限制。未实测的实时覆盖、供应商对中国大陆的可达性或公开展示所需权限不能由本项目保证，公开发布前还需核实[供应商条款](https://www.api-football.com/terms)。

## 本地验证与部署
- 本地：本目录运行 `node --test worker.test.mjs`。测试使用模拟应答，无供应商账户。
- 需要部署时：由项目负责人确认供应商与托管账户后，在本目录运行 `npx wrangler deploy`，再用 `npx wrangler secret put API_FOOTBALL_KEY` 保存仅服务端可见的凭据。不要发到对话、写进 App、仓库或 `wrangler.toml`。
- 将中继的 HTTPS 根 URL 配到 iOS 项目（不是上游地址，末尾不加 `/v1/china`）。先验实际赛程、赛果和中超积分榜，抽查一场足协杯细节；没有供应商数据时不显示虚构比分。
- 先用默认免费额度测试。设置的全局防护是每日 90 次、每分钟 8 次，并缓存共享快照；跨日区间或个别详情仍会多次调用。免费档不是全天直播配置，遇到 429 将尽力保留之前的快照，不能解读为数据不存在。预算使用 UTC 日期，按北京时间查询赛程。对公众开放前推荐在自有域名配置限流与用量监控。
- 指向这份中继的网络环境能访问时再启用。现有外测包不变，本目录不做部署、不生成令牌，也不触发 TestFlight。

## 接口
只接受 GET：`/v1/china/fixtures?from=YYYY-MM-DD&to=YYYY-MM-DD`（北京时间、两端日期包含、最多跨度 15 天）、`/v1/china/standings`（只含中超）、`/v1/china/detail?id=上游比赛整数ID`（须已从允许的赛程找到）。成功返回数字秒数 `fetchedAt` 和 `response`；错误不返回供应商密钥或原始报错。每日预算和共享响应由同一 Durable Object 保管。赛程读取时按目录确认赛季及赛事 ID；详情利用先前已获准的 ID，保护额度并阻止代理变成通用的第三方 API 转发器。
