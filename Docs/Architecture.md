# Phase 1 架构决策

## 1. 平台与模块

Swift、SwiftUI、iOS 17+、NavigationStack、async/await。FootballCore 是独立 Swift Package，只依赖 Foundation，不引用 SwiftUI、供应商 SDK 或网络库。iOS target 负责视图和主线程 UI 状态。Android 将来复用后端合同与领域语义，不承诺直接复用 Swift 源码。

UI → 主线程 ViewModel → FootballDataProvider → Mock。AppDependencies 统一组装依赖；后续将 Mock 替换成 BackendFootballDataProvider，视图不读取供应商 DTO，也不知道 API-Football 的 ID。

FootballDataProvider 的四个方法分别用于比赛列表、积分榜、详情、球队目录。第一阶段不添加未被页面使用的球员或转会查询；扩展时增加对应协议能力和 ViewModel。Player / ConfirmedTransfer 已为 V0.1 后续阶段定义。

## 2. MVVM 与并发

ResourceViewModel<Value> 是可复用的异步页面 ViewModel，持有 value、isLoading、errorMessage。View 提供当前查询条件并渲染状态；供应商查询和 Mock 生成均在数据层。FavoritesStore 管理关注集合及写入操作。

所有 UI 状态对象和页面在 MainActor；provider 与领域数据 Sendable。模型 Codable，为后端 JSON 解码预留边界。每次加载使用新的 requestID，只有最后一次请求可写入状态；取消不显示错误。手动刷新失败时保留已有内容并显示重试，不将错误伪装成空数据。

轮询绑定 SwiftUI task 生命周期、当前 Tab、导航状态及 scenePhase；切到后台或隐藏页面时取消。进行中的列表和详情 45 秒刷新，未开始列表 5 分钟，详情按状态策略刷新。Mock 仅提供固定数据，轮询不会使比分变化。日期判断每次使用 Asia/Shanghai 重新计算；客户端的轮询不会成为第三方限流机制，后端另行去重与缓存。

## 3. 标识与中文本地化

LeagueID 是封闭五联赛枚举，固定顺序英超、西甲、德甲、意甲、法甲，不支持任意供应商联赛直接穿透 UI。

所有整数 ID 属于我们的域，示例 ID 不是 API-Football 的真实 ID。后端必须维护 `entity_id ↔ supplier + supplier_entity_id`，更换供应商时保持收藏 ID 不变。

FootballEntityName 包含 id、officialName、zhHansName、shortName。Team 和 League 组合这个值对象，避免复制命名逻辑。Player 直接包含要求的全部字段。

FootballEntityLocalization 是独立显示层。球队与球员允许人工维护的 ID → 中文名映射覆盖原记录；空白名称按缺失处理。球队优先显示已审核中文名，缺失显示中文占位和 ID，而不是英文。球员中文名缺失则原样显示 officialName，绝不生成音译。shortName 不能绕过中文优先规则。Mock 内中文名为种子数据，正式覆盖表未来由后端版本化维护。

## 4. 时间与比赛状态

后端未来统一传 UTC ISO 8601 时间；App 使用北京时间定义昨天 / 今天 / 明天，设备时区改变不会改变比赛归属。日期区间使用 `[start, end)`，防止午夜比赛重复归入两天。

未开赛 score 为 nil，与真正的 0:0 区分。状态包含上下半场、中场、加时、点球、结束、推迟、取消、中断；不将延期视为结束。供应商未知状态需在后端接入阶段制定保守映射，不得把未知状态当作已结束。V0.1 五大联赛通常无需加时或点球，但模型避免将比赛状态硬编码为三个字符串。

## 5. 本地关注

UserDefaultsFavoritesRepository 保存域内 Team ID 集合，键含版本号。存储与 UI 分离，可在测试中替换成内存实现；Preview 使用独立内存收藏，不污染用户偏好。球队目录来自 provider，不在关注 UI 中硬编码。

关注比赛查询按双方球队任一命中筛选，一场比赛只展示一次。范围为北京时间过去 7 天、今天、未来 7 天；无收藏时不查询比赛。不包含账号、云同步或通知。

## 6. 页面与交互

Tab 严格为比赛、关注、更多。首次启动进入比赛 / 今天；联赛标题和顶部积分榜菜单均可进入积分榜，确保无比赛日期也可查看榜单。用标准 List、Section、Picker、NavigationStack 构建独立原生界面。

详情只显示双方、比分、比赛时间 / 状态、进球 / 红黄牌 / 换人、首发及五项基础统计。没有高级分析。未开赛缺少首发或统计时显示“暂未公布 / 暂无”，不显示伪造的 0 值。

系统语义颜色、动态字体、可访问性组合标签，不强制浅色。积分榜保留八个字段并允许横向滚动；尚需在真实模拟器检查窄屏、最大字号和 VoiceOver。三秒找比赛是产品目标，本阶段无法在 Linux 上测量或宣称达成。

## 7. 范围取舍与发布边界

Phase 1 只做所列页面。球队 / 球员详情、转会信息展示与完整联赛页是后续 V0.1 的工作，没有放置失效的入口。更多只有四项，语言只有中文说明页，不新增切换英文的功能。

没有远端资源加载或第三方依赖。示例球员 photoURL 为 nil，不加载未经授权的球员照片或球队徽标。正式 App 图标、照片 / 徽标授权、隐私政策及正式品牌命名仍待发布阶段处理。

## 8. 数据缓存位置

用户给出的“API-Football → Backend → Cache → iOS”按数据流实现；部署时缓存由 Backend 管理。iOS 只请求 Backend，不直接连接 Redis 或供应商。Phase 1 CachePolicy 仅定义策略与客户端轮询参考值，不冒充已实现的分布式缓存。
