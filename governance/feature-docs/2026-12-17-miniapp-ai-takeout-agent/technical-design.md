# 技术设计：小程序外卖智能 Agent（一期）

## 设计目标

为点餐推荐和本人外卖订单查询提供统一对话入口，同时将认证、租户过滤、商品可售判断和订单归属校验留在后端。Agent 只负责理解问题、选择只读工具和组织自然语言；商品卡及订单卡的数据由后端工具结果生成。

## 模块影响

| 模块 | 变更 |
|---|---|
| `yshop-agent-service`（新增独立部署应用） | 提供 `/app-api/agent/chat`；负责会话、提示词、MCP 客户端、模型调用、工具 allowlist、输出组装和脱敏。与业务后端分开扩缩容。 |
| `yshop-module-agent-tools-biz`（新增，挂入现有 `yshop-server`） | 提供仅供 Higress 访问的窄化 REST 工具适配端点；经 `*-api` 调用商品、会员和订单领域能力，统一执行上下文校验并返回安全 DTO。 |
| `yshop-module-product-api/biz` | 提供按租户和已校验商圈检索实时可售商品的通用查询能力；搜索不受画像精选池 `maxTotal` 限制。 |
| `yshop-module-member-api/biz` | 提供按当前用户 ID 读取最小推荐画像摘要的内部查询能力。 |
| `yshop-module-order-api/biz` | 提供本人外卖订单摘要/详情查询，包含订单类型与用户归属过滤，返回专用窄 DTO。 |
| Higress | 将 Agent 工具 REST 端点映射为 MCP 工具；入口认证、工具 allowlist、限流和路由由网关配置承担，业务授权仍由后端执行。 |
| 小程序 | 调用 `/app-api/agent/chat`，按响应渲染文本、单商品卡或订单卡；加购仍走现有购物车流程。 |

Agent 编排服务独立部署，匹配用户已确认的 chat 服务拆分方向，并允许模型调用与商城 API 独立扩缩容。业务工具适配仍留在现有后端模块中，避免新服务直接读业务表、复制商品/订单规则或依赖 `biz` 模块。Agent 服务不解析请求体里的身份字段；会话使用入站凭证的 HMAC 指纹做主体绑定，原始凭证仅在当前请求内存中用于 Higress MCP 凭证透传，不落 Redis 或日志。订单和画像工具的最终身份校验仍由现有后端验证用户令牌完成。

## 关键决策

### 1. Agent 编排放在现有后端模块

小程序只调用一次同步 JSON 对话接口。Agent 服务负责选择 `TAKEOUT_RECOMMENDATION` 或 `ORDER_SUPPORT` 工具集、加载有限会话历史、调用模型、处理工具调用并输出 `AgentChatRespVO`。Higress 是唯一入口，校验调用客户端/可选用户令牌并限制后端 Agent 服务网络来源；已登录会话按当前 `Authorization` 凭证的 HMAC 指纹绑定，租户范围从可信网关路由上下文取得。模型和请求体均不能指定 `userId` 或 `tenantId`，用户凭证不作为模型上下文。

本期不增加 AG-UI、SSE 或 WebSocket。一次请求内模型调用和工具调用设置总截止时间；若后续实测同步等待不符合小程序体验，再单独评审流式契约。

### 2. 模型调用采用受控工具循环

新 Agent 服务采用 Spring AI 提供的 `ChatClient` 与 MCP Client：Chat Model 使用 OpenAI 兼容接口连接百炼，MCP Client 连接 Higress；模型工具调用、MCP 工具发现及工具结果回填由 Spring AI 承载。使用项目现有的百炼 endpoint/model/key 配置值，但在新服务维护独立配置前缀，不跨应用复用商品画像 LLM 客户端实现。

模型只拿到当前 Agent 类型的工具定义。Agent 从 Higress 读取 MCP 工具清单，与本地按 Agent 类型维护的 allowlist 取交集，并从模型可见 schema 中移除仅供服务端传递的 `conversationId` / `businessRegionCode` 等字段；收到模型的 `tool_calls` 后先校验可见参数，再由编排层注入已校验会话上下文，最后调用 Higress。点餐 Agent 只注册商品检索和当前用户画像工具；客服 Agent 只注册本人外卖订单检索/详情工具。服务端执行时再按 allowlist 拒绝未登记工具、校验参数 JSON Schema、限制工具轮数和单请求调用数；工具输出中的 ID、价格、状态作为结构化响应来源，不从模型回复中反解析。

Spring AI 只用于独立的 Agent 服务，不升级现有 `yshop-server`（Spring Boot 3.2.2）。新服务单独使用 Spring Boot 3.5.x 和 Spring AI 1.1.x 兼容线；实现时再从该维护线锁定具体版本并检查 Java 17、Jackson 与 Higress MCP 协议兼容性。Higress 侧配置 REST-to-MCP，无须在业务应用内实现 MCP Server。

本功能暂不引入 AgentScope，也不与 Spring AI 叠加。当前只是两个短流程 Agent、只读工具调用和有限对话历史，不需要 AgentScope 面向长任务的运行时、子 Agent、工作区或持久执行能力；同时引入两套编排框架会重复承担工具循环、模型适配和会话管理。

Spring AI 的 MCP 工具接入必须采用请求级配置：按 `agentType` 过滤工具列表并显式传入当前请求的用户令牌/匿名服务凭证，禁止将含用户凭证的 MCP Client 或 ToolCallback 缓存为跨用户共享实例。若框架的 MCP 工具自动配置无法满足请求级凭证与工具隔离，应保留 Spring AI `ChatClient`，在 MCP 调用处使用请求级 MCP Client，而不改用全局共享客户端。

### 3. 工具 REST 适配端点由现有业务后端承载

Higress MCP 工具调用转发到 `yshop-server` 中 `yshop-module-agent-tools-biz` 的窄接口：

| 工具 | REST 适配端点 | 校验及调用 |
|---|---|---|
| `search_takeout_products` | `POST /app-api/agent/tools/products/search` | Agent 服务在 MCP 调用时注入当前会话固定的 `businessRegionCode`；后端校验商圈归属；经 `ProductAgentSearchApi` 搜索；最终复核商品实时可售状态，只返回一件商品或无匹配。 |
| `get_current_user_food_profile` | `GET /app-api/agent/tools/profile/me` | 要求有效用户令牌；从后端认证上下文取 userId；经 `MemberRecommendProfileApi` 读取最小画像摘要。 |
| `search_my_takeout_orders` | `GET /app-api/agent/tools/orders` | 要求有效用户令牌；从后端认证上下文取 userId 和 tenantId；经 `OrderAgentQueryApi` 查询本人外卖订单，最多 5 条。 |
| `get_my_takeout_order_detail` | `GET /app-api/agent/tools/orders/{orderId}` | 要求有效用户令牌；订单模块同时按 userId、tenantId、外卖类型过滤；仅返回安全详情 DTO。 |

Agent 服务先校验点餐会话的商圈，并将它作为服务端会话属性固定。模型不可见 `businessRegionCode`；Agent 服务收到模型工具调用后注入固定值。点餐工具后端按已验证租户校验该商圈；匿名点餐从商圈解析并限制租户范围。订单和画像的 userId、tenantId 始终从后端已验证的用户令牌中取得，不依赖模型填入的身份字段。Higress MCP 服务只接受 Agent 服务的网络来源和客户端凭证，客户端不能绕过编排器直接调用 MCP 工具。

Higress 配置将 Agent 服务传入的用户 `Authorization` 凭证提取并透传到受保护的后端工具接口；该透传只传递凭证，不替代入口鉴权或后端鉴权。Higress MCP 服务只允许 Agent 服务通过服务端网络和客户端凭证访问；后端工具 REST 路由仅允许 Higress 来源访问，避免小程序绕过编排器直接调用内部工具。后端仍按现有应用认证验证用户令牌，并校验租户和订单所有权。匿名点餐工具使用专用服务凭证访问仅开放商品检索的工具路由，商品端点仍校验商圈和租户，不能用该凭证访问画像或订单工具。服务凭证放 Higress Secret/部署密钥管理中，不进代码或工具参数。用户未登录时，Agent 服务不调用画像工具；客服 Agent 在入口/编排层拒绝未登录请求，订单接口仍再次验证令牌。

### 4. 画像用于排序，不能缩小点名商品召回

点餐工具先将本轮文本转为检索约束：菜品/商品概念、类目或食材、口味、价格上限、消费场景。若用户只问“今天吃什么”，执行开放式推荐；若明确说“炸鸡”，进入明确意图召回。字段抽取可由模型完成，但必须用结构化 DTO 校验，抽取失败时退回原始文本关键词检索，不把不确定值作为硬过滤条件。

候选召回范围固定为当前租户、已校验商圈中实时在售且符合外卖可购买条件的完整商品目录。一期使用商品名称、描述、商家分类、现有商品画像类目/食材/口味和受控同义词做词项召回，不新增向量数据库或逐商品 embedding。用户画像和现有精选候选池只作为排序信号；对明确菜品意图，画像筛选池的销量、价格、画像生成状态和 `maxTotal` 均不能削掉召回全集。

排序按硬条件过滤后的匹配程度、本轮明确意图、用户偏好、销量/热度依次决策；如无达到最低匹配阈值的商品，返回无匹配，不用热门或个性化商品硬凑。出卡前再做一次可售复核。开放式推荐在画像缺失时以商圈可售商品及热度冷启动。

### 5. 订单信息只在服务端收窄

订单列表工具只查询当前用户、当前租户、外卖类型；默认按下单时间倒序，最多 5 条。用户通过订单号指定订单时，再用安全详情接口确认归属。订单模块不可把 `AppStoreOrderQueryVo`、`AppStoreOrderDTO` 或原始配送对象直接返回 Agent；新 DTO 映射允许字段清单中的订单状态、商品摘要和系统已有配送进度。系统未提供配送轨迹时，返回空配送信息，不由模型补 ETA。

订单号不存在、非本人订单和非外卖订单统一映射为同一未找到语义，避免订单枚举攻击。模型上下文不包含电话、地址、支付凭证、骑手联系方式或未过滤的订单项扩展字段。

## 请求流程

```mermaid
sequenceDiagram
    participant Mini as 小程序
    participant Agent as yshop-agent-service
    participant Redis as Redis 会话
    participant LLM as 百炼 Chat Completions
    participant HG as Higress MCP
    participant Tool as yshop-server Agent 工具适配
    participant Domain as 商品/会员/订单 API

    Mini->>Agent: POST /app-api/agent/chat
    Agent->>Agent: 校验输入、登录要求、租户/商圈和 Agent 工具集
    Agent->>Redis: 读取并校验会话绑定，获取有限历史
    Agent->>LLM: 提交消息与当前 Agent 工具定义
    LLM-->>Agent: 最终文本或 tool_calls
    opt 模型请求只读工具
        Agent->>HG: MCP tools/call（固定会话商圈 + 用户令牌/匿名服务凭证）
        HG->>Tool: REST-to-MCP 转发
        Tool->>Tool: 校验会话主体、租户、Agent 类型及参数
        Tool->>Domain: 通过 *-api 查询
        Domain-->>Tool: 最小安全 DTO
        Tool-->>HG: 工具结果
        HG-->>Agent: MCP 工具结果
        Agent->>LLM: 工具结果 + 继续生成
    end
    Agent->>Redis: 保存有限上下文与已展示商品 ID
    Agent-->>Mini: CommonResult<AgentChatRespVO>
```

模型只生成 `reply` 文本。商品卡及订单卡从工具 DTO 直接构造；如模型未调用适用工具、工具失败或返回空结果，则返回可理解的引导/降级文本，响应卡片保持为空。

## 会话与并发

- 会话状态放 Redis，不创建持久业务聊天表。会话键按 `principalHash + agentType + businessRegionCode + conversationId` 隔离；已登录用户的 `principalHash` 是入站 Bearer 凭证经服务端密钥 HMAC 后的值，不保存明文令牌。令牌刷新后旧会话要求重新开始；点餐会话商圈固定，换商圈需新建会话；点餐与客服会话不可互换。订单工具仍由后端用户令牌校验防止会话标识被盗用后越权读取。
- 匿名点餐仅保存无画像的短期对话状态，并使用服务端签发的高熵 `conversationId`；匿名会话不调用画像/订单工具。身份/会话无法匹配時拒绝续聊并要求新建会话。
- Redis 保存最近有限轮次的用户文本和助手文本、当前会话已展示商品 ID、必要的订单引用；不保存完整工具原始响应、画像 JSON、凭证、完整订单详情。建议初始配置空闲 TTL 30 分钟、最近 8 轮，按 token 上限截断；二者配置化，依据联调压测和小程序体验调整。
- 同一会话同时只允许一个生成请求；使用短租约锁或版本号阻止并发续聊覆盖上下文。客户端重试通过请求幂等键避免重复追加同一轮对话；超时未完成轮次不写入成功历史。

## 超时、重试与降级

- 对外单次聊天设置统一总超时（初始建议 20 秒，可配置）；内部为模型请求、MCP 调用分别设较短超时，确保总截止时间优先。
- 对模型/MCP 网络错误最多做一次带抖动的快速重试，且只对明确无副作用的读取调用重试；不无限重试。超出总时限返回统一暂不可用响应。
- MCP 不可用时，客服 Agent 不返回缓存订单或猜测状态；点餐可在后端拥有可信实时商品查询路径时降级到确定性检索，否则返回暂不可用。此降级实现取决于 Higress 与后端路由可用性，不能让 LLM 生成商品事实。
- 每个请求设置最大模型轮数、最大工具调用数和输出长度；未知工具、非法参数、重复调用超限均停止工具循环，返回安全错误。

## 迁移、兼容与回滚

- 首期新增独立 Agent Spring Boot 应用、后端工具适配模块、`*-api` 查询接口/DTO 及 Higress MCP 配置；不改变已有订单、商品或画像表，不增加 Flyway 迁移。
- Agent 服务不直接依赖商城 `biz` 模块或访问业务表；`yshop-module-agent-tools-biz` 仅通过 `product-api`、`member-api`、`order-api` 调用领域能力。
- 部署顺序：先部署具备新工具 REST 路由的后端版本，再部署 Agent 服务与 Redis 配置，再配置 Higress MCP 工具映射、私网访问和认证 allowlist，最后开放小程序入口。入口可通过功能开关控制。
- 回滚先关闭小程序入口和 Higress MCP 路由，再回滚 Agent 服务与后端工具适配版本；Redis 中会话键设置 TTL 自动清理。无数据库变更，无历史数据回滚。
- 在实现后同步更新 `governance/CONTRACT/` 的机器接口快照；本阶段不修改全局 `governance/CONTRACTS.md` 中已有条目。

## 风险与待实现前核对

1. **MCP 凭证透传**：Higress 文档明确说明凭证透传本身不校验客户端身份，身份校验需由网关认证/鉴权插件完成；需在当前部署版本上验证 Bearer 提取、透传和后端 JWT 解析的端到端行为。
2. **协议及 SDK 兼容性**：核对当前 Higress 版本支持的 MCP HTTP 协议版本与 Java SDK 版本、Java 17、Jackson 依赖冲突；未完成依赖树检查前不锁定 artifact 版本。
3. **匿名会话绑定**：匿名会话只能以不可猜测的高熵会话标识保护；若产品要求同设备强绑定，应在需求/契约中增加小程序匿名会话凭证后再实现。
4. **商品检索性能**：全量在售目录召回需依据实际商品量设计索引和查询计划。先测 SQL/索引及同义词扩展后的召回质量，再决定是否需独立搜索索引或向量化。
5. **低匹配阈值**：搜索阈值、意图抽取模型提示词和同义词维护责任需要用实际商品目录样本离线评估，避免炸鸡等常见意图漏召回或误召回。
6. **点餐匿名接口安全**：公开的商品工具需在 Higress 启用调用鉴权、速率限制和限额；商圈/租户校验必须在后端，不能依赖客户端或模型参数。

## 关联契约

- [`contract-changes.md`](contract-changes.md)
- [`requirements-spec.md`](requirements-spec.md)
- Higress MCP Server 插件认证、REST-to-MCP 与凭证透传：[官方文档](https://higress.cn/docs/ai/mcp-server/)
- Spring AI 与 Spring Boot 兼容矩阵：[官方仓库](https://github.com/spring-projects/spring-ai)
- Spring AI MCP Client、Streamable HTTP 与请求级客户端配置：[官方文档](https://docs.spring.io/spring-ai/reference/1.1/api/mcp/mcp-client-boot-starter-docs.html)
- AgentScope Java 的 MCP、DashScope 与长任务能力：[官方仓库](https://github.com/agentscope-ai/agentscope-java)
- 百炼 OpenAI 兼容 Chat Completions 工具调用：[官方文档](https://help.aliyun.com/zh/model-studio/qwen-api-via-openai-chat-completions)
