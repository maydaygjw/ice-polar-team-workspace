# 契约变更：小程序外卖智能 Agent（一期）

> 状态（2026-12-23）：C 端 API 契约继续有效；下文「管理端智能选餐 API」已退役，管理端统一调用动态 Agent 管理接口。

## 1. 小程序对话 API（`backend/`）

新增 `POST /app-api/agent/chat`，使用现有 `CommonResult<T>` 响应封装。另提供 `POST /app-api/agent/chat/stream`，以 SSE 推送工具调用状态和最终结果；原 JSON 接口保持兼容。

### 请求 `AgentChatReqVO`

| 字段 | 类型 | 约束 |
|---|---|---|
| `agentType` | `TAKEOUT_RECOMMENDATION \| ORDER_SUPPORT` | 必填；决定工具权限和会话隔离 |
| `message` | `String` | 必填，用户本轮文本 |
| `conversationId` | `String?` | 首轮可空；后续由服务端签发并由客户端回传 |
| `businessRegionCode` | `String?` | 点餐必填；客服查询忽略 |

身份、租户和登录用户 ID 不接受请求体传入。点餐模式允许按既有商品可见规则匿名降级；客服模式必须登录。服务端校验商圈归属当前租户。

### 响应 `AgentChatRespVO`

| 字段 | 类型 | 说明 |
|---|---|---|
| `conversationId` | `String` | 服务端生成或续用的会话标识 |
| `agentType` | `String` | 当前 Agent 类型 |
| `reply` | `String` | 面向用户的回复 |
| `productCard` | `AgentProductCardVO?` | 点餐响应最多一个；客服响应为空 |
| `orderCards` | `List<AgentOrderCardVO>` | 客服订单摘要，最多 5 个；点餐响应为空 |

`AgentProductCardVO` 只包含后端实时查询并校验的 `productId`、`shopId`、`shopName`、`storeName`、`image`、`price`、`matchedReason`。商品 ID、商家、价格和可售状态均不得由模型自行构造；`matchedReason` 只能引用本轮意图与商品可核验属性，不作配送或库存承诺。前端仍自行校验商品并调用购物车接口。

`AgentOrderCardVO` 仅包含 `orderId`（展示时可脱敏）、`createdAt`、`shopName`、`goodsSummary`、`orderStatus`、`deliveryStatus`、`deliveryStatusUpdatedAt`。不得包含收货地址、用户电话、骑手姓名/电话、支付凭证或未过滤的订单快照。

错误码沿用平台 `CommonResult` 错误响应：参数/商圈无效返回参数错误；未登录或登录失效返回认证错误；无权访问/不属于当前租户按统一无数据语义处理；模型或工具不可用返回通用服务暂不可用错误。订单不存在、非本人订单及不支持的订单类型对调用方返回相同的“未找到可查询订单”业务语义。

### 流式接口 `POST /app-api/agent/chat/stream`

请求体与 `AgentChatReqVO` 相同，认证、租户和会话校验与 JSON 接口相同。成功时响应 `text/event-stream`，事件如下：

| 事件 | 数据 | 说明 |
|---|---|---|
| `tool` | `{tool, status, message}` | `status` 为 `started`、`completed` 或 `failed`；只暴露稳定工具名和服务端白名单文案，不发送工具参数、原始结果或模型推理 |
| `result` | `AgentChatRespVO` | 最终回复及安全商品/订单卡片，作为成功终态 |
| `error` | `{code, message}` | 流建立后的终止错误；流建立前仍使用普通 HTTP 错误 |

不提供断线续传。客户端断开后取消剩余推送并释放会话租约。工具失败若被既有安全降级处理吸收，仍可继续并以 `result` 正常结束；未处理异常以 `error` 终止。

## 2. 管理端智能选餐 API（`yshop-agent-service` 直连 + `backend/` 上下文校验）

管理端「商品 -> 智能选餐」前端通过独立域名直连 `yshop-agent-service` 的 `POST /admin-api/agent/takeout/chat`；`yshop-server` 侧新增 `POST /admin-api/agent/takeout/context/verify`（受 `@PreAuthorize("@ss.hasPermi('mall:product:takeout-agent:chat')")` 保护）用于校验管理员权限、租户、商圈及模拟会员归属，使用平台 `CommonResult<T>` 响应封装。

### 请求 `AdminTakeoutAgentChatReqVO`

| 字段 | 类型 | 约束 |
|---|---|---|
| `businessRegionCode` | `String` | 必填；必须属于当前管理员所在租户 |
| `message` | `String` | 必填，测试输入文本 |
| `conversationId` | `String?` | 首轮可空；续聊回传；切换商圈或模拟身份时前端应清空重置 |
| `identityMode` | `ANONYMOUS \| MEMBER` | 必填，默认 `ANONYMOUS` |
| `memberId` | `Long?` | `identityMode = MEMBER` 时必填；服务端校验归属当前租户 |

### 响应 `AdminTakeoutAgentChatRespVO`

| 字段 | 类型 | 说明 |
|---|---|---|
| `conversationId` | `String` | 服务端生成或续用的测试会话标识 |
| `reply` | `String` | 模型回复文本 |
| `productCard` | `AgentProductCardVO?` | 最多一个推荐商品卡，无匹配为空 |
| `debugInfo` | `AdminAgentDebugInfoVO` | 只读调试摘要：`identityMode`、`memberId`、`usedProfile`（boolean）、`calledTools`（List&lt;String&gt;）、`latencyMs` |

管理端测试接口不得暴露用户凭证、内部服务密钥或管理端完整画像原文；`/app-api/agent/chat` 保持不接受任何 `userId`、`memberId` 或 `tenantId` 参数。

### 管理端流式接口 `POST /admin-api/agent/takeout/chat/stream`

请求和权限校验与同步接口相同，管理员权限、租户、商圈及模拟会员归属校验必须在 SSE 响应开始前完成。成功事件沿用 C 端的 `tool`、`error` 事件；`result` 数据为 `AdminTakeoutAgentChatRespVO`，包含既有 `debugInfo`。同步 JSON 接口保持兼容。

## 3. Higress MCP 工具契约

正式 C 端的 `yshop-agent-service` 先通过内部上下文接口解析当前登录会员，再调用 MCP 个人工具。`GET /app-api/agent/context/current-member` 使用 C 端原始 `Authorization` 标准头和必填可信 `tenant-id`，由后端现有用户认证与租户过滤器校验登录态，只接受 `MEMBER` 类型。成功响应为最小 `{ "userId": number, "tenantId": number }`；未登录、非会员或租户不匹配返回认证失败。终端用户凭证不放入 URL、MCP 参数、日志或模型上下文。

Higress 仅将下列只读 REST 工具转换/暴露为 MCP 工具；工具名称是 Agent 编排层稳定标识。后端仍须独立验证登录态、租户和数据范围，不把 Higress 网关鉴权视为业务授权。点餐与客服 Agent 的工具 allowlist 分开配置。

| MCP 工具 | 模型可见输入 | 输出与限制 |
|---|---|---|
| `search_takeout_products` | `keywords`（可选，Agent 已解析的商品/食材/口味关键词列表）、可选 `scene` / `maxPrice` / `tastePreferences` / `excludeProductIds` | Agent 编排器负责从用户表达解析关键词；后端不解释自然语言、不扩展同义词，仅按明确关键词匹配商品名、类目、食材、口味或描述。在已验证商圈的完整实时可售商品目录内召回；开放推荐时 `keywords` 为空，按画像、偏好和销量排序；仅返回一个商品卡或无匹配。 |
| `get_current_user_food_profile` | 无 | 仅登录用户可用；返回最小偏好摘要（偏好类目/场景、正向与负向属性、置信度、更新时间）；匿名或无画像返回空摘要，不返回画像原文、订单明细或任意 `userId` 查询能力。 |
| `search_my_takeout_orders` | 可选 `orderId`、`status`、`fromTime`、`toTime`、`pageSize` | 根据当前登录用户和租户自动过滤；仅外卖订单，最多 5 条；返回脱敏 `AgentOrderCardVO` 列表。 |
| `get_my_takeout_order_detail` | `orderId` | 校验当前用户订单归属及外卖类型；返回订单摘要、商品摘要和系统已有配送状态/轨迹中的安全字段；无轨迹时返回空配送信息，不推测 ETA。 |

工具请求不得接受 `userId`、`tenantId`、任意 shop 管理范围或管理员身份参数。后端工具统一暴露在 `/open-api/agent/tools/**`，由 `yshop-agent-service` 通过 `yshop-server` OAuth2 `client_credentials`（`scope=agent`）获取令牌后经 Higress MCP 网关调用；MCP 工具不包含加购、建单、支付、取消、退款或改址操作。

## 4. 跨模块内部 API（`backend/`）

跨模块依赖仅经各模块 `*-api`，实现放在对应 `*-biz`，不得直接依赖其他模块的 biz/mapper。

- `yshop-module-product-api`：新增 Agent 商品检索查询能力，按租户、`businessRegionCode`、实时上下架/可购买条件筛选；输入文本可匹配商品名称、描述、商家分类、商品画像类目/食材/口味及受控同义词。返回安全商品候选 DTO，支持明确意图全目录召回与画像/热度排序信号分离；不能复用有 `maxTotal` 上限的精选候选池作为召回全集。
- `yshop-module-member-api`：新增当前用户推荐画像摘要查询 API，调用方传入已由认证上下文解析的用户 ID；返回最小摘要 DTO，不暴露管理端画像 JSON。
- `yshop-module-agent-tools-biz`：新增 `GET /app-api/agent/context/current-member`，用现有 C 端登录态保护；只返回当前会员 ID 和租户 ID，不依赖客户端传入 `userId`。
- `yshop-module-order-api`：新增按当前租户、用户 ID 查询外卖订单列表及指定订单安全详情的查询 API。返回 Agent 专用窄 DTO；归属过滤在订单模块服务端执行。不得把现有 `AppStoreOrderQueryVo` 或通用 `AppStoreOrderDTO` 原样传给模型。
- Agent 编排模块只依赖上述 API；是否单独建立 Agent 模块、会话存储和 Higress 后端适配形态由技术设计确定。

## 5. 数据库与兼容性

- 本契约不新增业务主表，也不修改现有商品画像、用户画像和订单表的历史快照语义；仅需在 `backend/sql/migrations` 新增管理端「商品 -> 智能选餐」菜单及权限按钮的 `system_menu` Flyway 迁移脚本。
- `conversationId` 为不透明服务端标识；会话状态存储介质、有效期和清理策略在技术设计阶段定稿。状态必须按认证用户（匿名时按服务端匿名会话凭证）、租户、Agent 类型及点餐商圈隔离。
- 现有 `/app-api/order/list`、`/app-api/order/detail/{key}`、画像管理端接口及其权限保持不变；Agent 不直接复用其宽 DTO，也不向小程序暴露管理端画像接口。
- 初期不要求新增向量库或商品 embedding 字段；如后续离线评估证明结构化/文本检索召回不足，另行评审数据与索引契约。

## 6. 权限与数据范围

- 点餐商品查询必须绑定当前租户与前端传入且经后端校验的商圈；无效商圈拒绝查询，不回退到全租户商品集。
- 画像工具只查询当前登录用户；匿名会话不触发画像读取。
- 订单工具每次按登录用户及租户过滤，并仅返回外卖订单；订单号不能替代身份校验。
- Agent 对话文本、工具结果及会话记录按用户/租户隔离；日志不得记录认证凭证、完整个人地址或不必要的订单/画像原文。

## 7. 外部系统依赖

- Higress 提供 MCP 工具入口和工具路由；网关侧仅配置上述工具的显式 allowlist。服务端仍执行业务认证、租户过滤和订单归属校验。
- 大模型服务由 Agent 编排层调用。模型供应商、模型标识、超时、重试与数据出境策略在技术设计阶段依据现有项目配置确定；不得把不必要的个人信息、地址、电话或完整订单快照发送给模型。
