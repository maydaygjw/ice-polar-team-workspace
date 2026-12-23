# 技术设计：小程序外卖智能 Agent（一期）

> 状态（2026-12-23）：C 端 Agent 设计继续有效；管理端「商品 -> 智能选餐」专用入口已退役，配置和对话统一使用动态 Agent 管理。

## 设计目标

为点餐推荐和本人外卖订单查询提供统一对话入口，同时将认证、租户过滤、商品可售判断和订单归属校验留在后端。Agent 只负责理解问题、选择只读工具和组织自然语言；商品卡及订单卡的数据由后端工具结果生成。

## 模块影响

| 模块 | 变更 |
|---|---|
| `yshop-agent-service`（新增独立部署应用） | 提供 `/app-api/agent/chat`；负责会话、提示词、MCP 客户端、模型调用、工具 allowlist、输出组装和脱敏。与业务后端分开扩缩容。 |
| `yshop-module-agent-tools-biz`（新增，挂入现有 `yshop-server`） | 提供受 OAuth2 `client_credentials`（`scope=agent`）保护的 `/open-api/agent/tools/**` 只读工具适配端点；经 `*-api` 调用商品、会员和订单领域能力；另提供 `/admin-api/agent/takeout/context/verify` 供直连的 `yshop-agent-service` 校验管理端权限、商圈与会员归属。 |
| `yshop-module-product-api/biz` | 提供按租户和已校验商圈检索实时可售商品的通用查询能力；搜索不受画像精选池 `maxTotal` 限制。 |
| `yshop-module-member-api/biz` | 提供按当前用户 ID 读取最小推荐画像摘要的内部查询能力。 |
| `yshop-module-order-api/biz` | 提供本人外卖订单摘要/详情查询，包含订单类型与用户归属过滤，返回专用窄 DTO。 |
| Higress | 将 Agent 工具 REST 端点映射为 MCP 工具；入口认证、工具 allowlist、限流和路由由网关配置承担，业务授权仍由后端执行。 |
| C 端点餐客户端 | 可调用 `/app-api/agent/chat/stream`，展示工具阶段并按最终结果渲染文本、单商品卡或订单卡；加购仍走现有购物车流程。 |
| 管理端（`admin/`） | 在「商品」菜单下新增「智能选餐」页面，通过独立域名直连 `yshop-agent-service` 的 `/admin-api/agent/takeout/chat/stream`，展示工具阶段、对话文本、单商品卡及调试摘要。 |

Agent 编排服务独立部署，匹配用户已确认的 chat 服务拆分方向，并允许模型调用与商城 API 独立扩缩容。业务工具适配仍留在现有后端模块中，避免新服务直接读业务表、复制商品/订单规则或依赖 `biz` 模块。点餐推荐的 C 端与后台动态 Agent 均读取 Agent 配置表中 `code=takeout_recommendation` 的 `systemPrompt`；运行时按服务端解析得到的会话变量替换模板，不维护另一份硬编码提示词。Agent 服务不解析请求体里的身份字段；会话使用入站凭证的 HMAC 指纹做主体绑定，原始凭证仅在当前请求内存中用于 Higress MCP 凭证透传，不落 Redis 或日志。订单和画像工具的最终身份校验仍由现有后端验证用户令牌完成。

## 关键决策

### 1. Agent 编排放在现有后端模块

Agent 服务保留同步 JSON 接口并新增 SSE 流式接口。流只传输实际工具调用的开始、完成/失败状态及最终结构化结果，不传模型内部推理、工具参数或原始工具响应。工具名通过服务端白名单映射为用户文案。Agent 服务负责选择 `TAKEOUT_RECOMMENDATION` 或 `ORDER_SUPPORT` 工具集、加载有限会话历史、调用模型、处理工具调用并输出响应 DTO。Higress 是唯一入口，校验调用客户端/可选用户令牌并限制后端 Agent 服务网络来源；已登录会话按当前 `Authorization` 凭证的 HMAC 指纹绑定，租户范围从可信网关路由上下文取得。模型和请求体均不能指定 `userId` 或 `tenantId`，用户凭证不作为模型上下文。

SSE 使用 POST JSON 请求，通过 fetch 流读取，以保留请求体和认证头。管理端需在创建 SSE 响应前完成权限与归属校验；流建立后的异常通过 `error` 事件返回。连接断开时不支持恢复，停止后续推送并释放会话租约。当前只需服务端单向事件，因此不采用 WebSocket；事件内容为固定工具状态和现有结构化卡片，不引入 A2UI。

### 2. 模型调用采用受控工具循环

新 Agent 服务采用 Spring AI 提供的 `ChatClient` 与 MCP Client：Chat Model 使用标准 OpenAI Chat Completions 协议（`/v1/chat/completions`）直连 Higress 模型网关，MCP Client 连接 Higress；模型工具调用、MCP 工具发现及工具结果回填由 Spring AI 承载。新服务维护独立的模型网关 endpoint/model/key 配置前缀，不与特定模型供应商绑定，也不跨应用复用商品画像 LLM 客户端实现。

模型只拿到当前 Agent 类型的工具定义。Agent 从 Higress 读取 MCP 工具清单，与本地按 Agent 类型维护的 allowlist 取交集，并从模型可见 schema 中移除仅供服务端传递的 `conversationId` / `businessRegionCode` 等字段；收到模型的 `tool_calls` 后先校验可见参数，再由编排层注入已校验会话上下文，最后调用 Higress。点餐 Agent 只注册商品检索和当前用户画像工具；客服 Agent 只注册本人外卖订单检索/详情工具。服务端执行时再按 allowlist 拒绝未登记工具、校验参数 JSON Schema、限制工具轮数和单请求调用数；工具输出中的 ID、价格、状态作为结构化响应来源，不从模型回复中反解析。

Spring AI 只用于独立的 Agent 服务，不升级现有 `yshop-server`（Spring Boot 3.2.2）。新服务单独使用 Spring Boot 3.5.x 和 Spring AI 1.1.x 兼容线；实现时再从该维护线锁定具体版本并检查 Java 17、Jackson 与 Higress MCP 协议兼容性。Higress 侧配置 REST-to-MCP，无须在业务应用内实现 MCP Server。

本功能暂不引入 AgentScope，也不与 Spring AI 叠加。当前只是两个短流程 Agent、只读工具调用和有限对话历史，不需要 AgentScope 面向长任务的运行时、子 Agent、工作区或持久执行能力；同时引入两套编排框架会重复承担工具循环、模型适配和会话管理。

Spring AI 的 MCP 工具接入必须采用请求级配置：按 `agentType` 过滤工具列表并显式传入当前请求的用户令牌/匿名服务凭证，禁止将含用户凭证的 MCP Client 或 ToolCallback 缓存为跨用户共享实例。若框架的 MCP 工具自动配置无法满足请求级凭证与工具隔离，应保留 Spring AI `ChatClient`，在 MCP 调用处使用请求级 MCP Client，而不改用全局共享客户端。

### 3. 工具 REST 适配端点由现有业务后端承载（OpenAPI + OAuth2）

Higress MCP / `yshop-agent-service` 工具调用转发到 `yshop-server` 中 `yshop-module-agent-tools-biz` 的 `/open-api/agent/tools/**` 窄接口（受 `@PreAuthorize("@openApiSecurity.hasScope('agent')")` 保护）：

| 工具 | REST 适配端点 | 校验及调用 |
|---|---|---|
| `search_takeout_products` | `POST /open-api/agent/tools/products/search` | Agent 服务在调用时注入当前会话固定的 `businessRegionCode`，并把模型解析出的商品关键词作为 `keywords`；后端校验商圈归属，经 `ProductAgentSearchApi` 按结构化条件匹配并最终复核商品实时可售状态，只返回一件商品或无匹配。自然语言意图判断和同义词扩展留在 Agent 服务。 |
| `get_current_user_food_profile` | `GET /open-api/agent/tools/profile/me` | 通过 OAuth2 `client_credentials`（`scope=agent`）鉴权，由编排层传入已验证的 `X-Agent-User-Id`；经 `MemberRecommendProfileApi` 读取最小画像摘要。 |
| `search_my_takeout_orders` | `GET /open-api/agent/tools/orders` | 通过 OAuth2 `client_credentials`（`scope=agent`）鉴权，按已验证 `X-Agent-User-Id` 和 `tenant-id` 查询本人外卖订单，最多 5 条。 |
| `get_my_takeout_order_detail` | `GET /open-api/agent/tools/orders/{orderId}` | 通过 OAuth2 `client_credentials`（`scope=agent`）鉴权；订单模块同时按 userId、tenantId、外卖类型过滤；仅返回安全详情 DTO。 |

Agent 服务先校验点餐会话的商圈，并将它作为服务端会话属性固定。模型不可见 `businessRegionCode`、`userId` 与 `tenantId`；`yshop-agent-service` 通过 `yshop-server` 既有 `POST /open-api/oauth2/token`（`grant_type=client_credentials`，`scope=agent`）获取并缓存服务间访问令牌，携带 `Authorization: Bearer <token>` 与 `tenant-id` 调用 MCP 工具。正式 C 端请求在工具调用前，以 C 端原始 `Authorization` 标准头调用 `GET /app-api/agent/context/current-member`，由 `yshop-server` 现有认证和租户过滤器解析当前会员；仅将返回的会员 ID 和租户 ID 保留在请求级上下文，随后由 Agent 服务端注入个人工具的隐藏参数 `X-Agent-User-Id`。终端用户凭证不进入模型、MCP 调用参数、URL 或日志。`key-auth`（`X-Agent-Internal-Secret`）仅用于 Higress 到 `yshop-agent-service` 入口，不用于 `yshop-agent-service` 调用 `yshop-server`。

### 4. 画像用于排序，不能缩小点名商品召回

点餐工具先将本轮文本转为检索约束：菜品/商品概念、类目或食材、口味、价格上限、消费场景。若用户只问“今天吃什么”，执行开放式推荐；若明确说“炸鸡”，进入明确意图召回。字段抽取可由模型完成，但必须用结构化 DTO 校验，抽取失败时退回原始文本关键词检索，不把不确定值作为硬过滤条件。

候选召回范围固定为当前租户、已校验商圈中实时在售且符合外卖可购买条件的完整商品目录。一期使用商品名称、描述、商家分类、现有商品画像类目/食材/口味和受控同义词做词项召回，不新增向量数据库或逐商品 embedding。用户画像和现有精选候选池只作为排序信号；对明确菜品意图，画像筛选池的销量、价格、画像生成状态和 `maxTotal` 均不能削掉召回全集。

排序按硬条件过滤后的匹配程度、本轮明确意图、用户偏好、销量/热度依次决策；如无达到最低匹配阈值的商品，返回无匹配，不用热门或个性化商品硬凑。出卡前再做一次可售复核。开放式推荐在画像缺失时以商圈可售商品及热度冷启动。

### 5. 订单信息只在服务端收窄

订单列表工具只查询当前用户、当前租户、外卖类型；默认按下单时间倒序，最多 5 条。用户通过订单号指定订单时，再用安全详情接口确认归属。订单模块不可把 `AppStoreOrderQueryVo`、`AppStoreOrderDTO` 或原始配送对象直接返回 Agent；新 DTO 映射允许字段清单中的订单状态、商品摘要和系统已有配送进度。系统未提供配送轨迹时，返回空配送信息，不由模型补 ETA。

订单号不存在、非本人订单和非外卖订单统一映射为同一未找到语义，避免订单枚举攻击。模型上下文不包含电话、地址、支付凭证、骑手联系方式或未过滤的订单项扩展字段。

### 6. 管理端智能选餐直连与身份模拟隔离

管理端前端通过独立域名（`VITE_AGENT_BASE_URL`）**直连** `yshop-agent-service` 的 `POST /admin-api/agent/takeout/chat`，`yshop-server` 不转发长耗时对话请求：

1. **前置归属校验**：`yshop-agent-service` 收到管理端请求后，透传管理员 `Authorization` Bearer Token 与 `tenant-id` 调用 `yshop-server` 的 `POST /admin-api/agent/takeout/context/verify`（受 `@PreAuthorize("@ss.hasPermi('mall:product:takeout-agent:chat')")` 保护），校验 `businessRegionCode` 与模拟 `memberId`（当 `identityMode = MEMBER`）均归属当前租户。
2. **受控会话隔离**：Redis 测试会话键额外带 `adminTest` 隔离前缀，不与 C 端用户会话混用。
3. **画像读取边界**：模拟会员时，`yshop-agent-service` 使用 OAuth2 `client_credentials` 令牌并传入经校验的 `X-Agent-User-Id` 读取最小画像摘要，模型本身不可见或指定任意 `userId`。
4. **前端交互**：管理端页面放在 `admin/src/views/mall/product/takeoutAgent/index.vue`（复用现有商圈选择组件与会员选择方式），切换商圈或模拟身份时自动清空 `conversationId` 重置对话。

## 总体架构与路由拓扑

```mermaid
flowchart LR
    Client["C 端 / 点餐平台"] -->|"POST /app-api/agent/chat/stream<br/>(SSE + Bearer Token)"| Agent["yshop-agent-service<br/>(Spring Boot 3.5 + Spring AI)"]
    Admin["管理端 admin<br/>(商品 -> 智能选餐)"] -->|"POST /admin-api/agent/takeout/chat/stream<br/>(SSE + 管理员 Bearer Token)"| Agent

    Agent -->|"POST /v1/chat/completions<br/>(标准 OpenAI 协议 + Bearer Token)"| HGLlm["Higress 模型网关"]
    Agent <-->|"短期会话与租约锁"| Redis["Redis"]

    Agent -->|"key-auth (X-MCP-Key)<br/>+ OAuth2 Bearer + X-Agent-User-Id"| HGMcp["Higress MCP 网关<br/>(dev / prod 双路由)"]
    HGMcp -->|"POST/GET /open-api/agent/tools/**<br/>(OAuth2 Bearer, scope=agent + X-Agent-User-Id)"| ToolsBiz["yshop-module-agent-tools-biz"]

    Agent -->|"POST /open-api/oauth2/token<br/>(Basic client_id:secret, scope=agent)"| SysBiz["yshop-module-system<br/>(OAuth2 / 权限)"]
    Agent -->|"POST /admin-api/agent/takeout/context/verify<br/>(透传管理员 Bearer Token)"| ToolsBiz

    ToolsBiz -->|"ProductAgentSearchApi"| ProductBiz["yshop-module-product"]
    ToolsBiz -->|"MemberRecommendProfileApi"| MemberBiz["yshop-module-member"]
    ToolsBiz -->|"OrderAgentQueryApi"| OrderBiz["yshop-module-order"]
    ToolsBiz -->|"BusinessRegionQueryApi"| StoreBiz["yshop-module-store"]
```

## 请求流程

```mermaid
sequenceDiagram
    participant Mini as 小程序
    participant Agent as yshop-agent-service
    participant Redis as Redis 会话
    participant LLM as Higress 模型网关（Chat Completions）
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

- 首期新增独立 Agent Spring Boot 应用、后端工具适配模块、`*-api` 查询接口/DTO、Higress MCP 配置及 `admin/`「智能选餐」页面；不改变已有订单、商品或画像表，仅在 `backend/sql/migrations` 新增管理端「商品 -> 智能选餐」菜单及权限的 `system_menu` Flyway 迁移脚本。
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
- 架构决策记录：[`adr-007-ai-takeout-agent-architecture.md`](../../ADR/adr-007-ai-takeout-agent-architecture.md)
- Higress MCP Server 插件认证、REST-to-MCP 与凭证透传：[官方文档](https://higress.cn/docs/ai/mcp-server/)
- Spring AI 与 Spring Boot 兼容矩阵：[官方仓库](https://github.com/spring-projects/spring-ai)
- Spring AI MCP Client、Streamable HTTP 与请求级客户端配置：[官方文档](https://docs.spring.io/spring-ai/reference/1.1/api/mcp/mcp-client-boot-starter-docs.html)
- AgentScope Java 的 MCP、DashScope 与长任务能力：[官方仓库](https://github.com/agentscope-ai/agentscope-java)
- 模型网关协议：标准 OpenAI Chat Completions（`/v1/chat/completions`），由 Higress 模型网关路由至上游模型服务。
