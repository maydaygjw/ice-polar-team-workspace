# ADR-007: 外卖智能选餐 Agent 服务独立编排与认证路由架构

## 状态

- 已接受（2026-12-18）
- 管理端专用「商品 -> 智能选餐」页面、菜单和 API 于 2026-12-23 退役；管理端改用动态 Agent 管理。C 端 Agent 工具架构保持有效。

## 背景

小程序外卖智能 Agent 与管理端「商品 -> 智能选餐」需要接入大语言模型工具调用与 MCP 能力：

1. 现有 `yshop-server` 基于 Spring Boot `3.2.2`，而 Spring AI `1.1.x` 依赖 Spring Boot `3.5.x`；同时大模型编排与业务交易的扩缩容节奏不同。
2. 需要避免绑定单一模型厂商（如百炼）与有状态协议，同时利用同一套 Higress 网关承载多环境 MCP 与模型代理。
3. 管理端「智能选餐」与内部工具调用需要明确的网络路由与鉴权边界，避免 `yshop-server` 承担长耗时 LLM 对话转发或自造非标准密钥校验。

## 决策

1. **独立编排服务**：新增独立部署的 `yshop-agent-service`（Spring Boot `3.5.4` + Spring AI `1.1.0`），`yshop-server` 维持 `3.2.2` 不升级；新增 `yshop-module-agent-tools-biz` 聚合 `product-api`、`member-api`、`order-api`、`store-api`。
2. **标准 OpenAI Chat Completions 协议**：`yshop-agent-service` 使用 `/v1/chat/completions` 直连 Higress 模型网关，不绑定特定厂商也不采用 Responses API；短期会话状态由 `yshop-agent-service` + Redis 维护，一期不写入长期记忆表。
3. **管理端直连 Agent 服务**：管理端前端（`admin/`）通过独立域名（`VITE_AGENT_BASE_URL`）直连 `yshop-agent-service` 的 `POST /admin-api/agent/takeout/chat`，`yshop-server` 不转发对话；`yshop-agent-service` 透传管理员 Bearer Token 到 `yshop-server` 的 `POST /admin-api/agent/takeout/context/verify` 校验权限、租户、商圈与模拟会员归属。
4. **OAuth2 `client_credentials` 调用业务工具**：`yshop-agent-service`（经 Higress MCP）调用 `yshop-server` 只读工具统一暴露为 `/open-api/agent/tools/**`，通过 `yshop-server` 既有 `/open-api/oauth2/token`（`grant_type=client_credentials`，`scope=agent`）获取令牌鉴权；`key-auth` 仅用于 Higress 到 `yshop-agent-service` 入口。

## 路由与认证拓扑

```mermaid
flowchart LR
    Client["C 端 / 点餐平台"] -->|"POST /app-api/agent/chat<br/>(Bearer Token)"| Agent["yshop-agent-service<br/>(Spring Boot 3.5 + Spring AI)"]
    Admin["管理端 admin<br/>(商品 -> 智能选餐)"] -->|"POST /admin-api/agent/takeout/chat<br/>(直连域名 + 管理员 Bearer Token)"| Agent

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

## 方案对比

| 方案 | Pros | Cons |
|---|---|---|
| A: `yshop-agent-service` 独立部署 + OAuth2 `client_credentials` + 管理端直连（采用） | 与 `yshop-server` 版本解耦、独立扩缩容；复用平台既有 OpenAPI OAuth2 鉴权；`yshop-server` 不转发长耗时对话 | 需独立维护一条流水线与 Compose 部署配置 |
| B: 全部合并进 `yshop-server` + 静态 `internal-secret` | 少一条服务流水线 | 无法使用 Spring AI `1.1.x`；`yshop-server` 承担 LLM 长连接；需额外维护静态密钥与转发配置 |

## 影响

- **代码**：`backend/` 新增 `yshop-agent-service` 与 `yshop-module-agent-tools-biz`，并在 `product` / `member` / `order` 模块补充只读 `-api`；`admin/` 新增 `mall/product/takeoutAgent`。
- **API / 合约**：工具接口路径从 `/app-api/agent/tools/**` 调整为 `/open-api/agent/tools/**`（`scope=agent`）；管理端新增直连 `/admin-api/agent/takeout/chat` 与上下文校验 `/admin-api/agent/takeout/context/verify`。
- **数据库**：不新增业务主表，仅新增管理端「商品 -> 智能选餐」菜单迁移 `V2026121801__smart_meal_selection_menu.sql`，并需配置 `system_oauth2_client`（`client_id=yshop-agent-service`，`scope=agent`）。
- **部署 / 运维**：新增 `yshop-agent-service/Dockerfile`、`script/docker/docker-compose.agent.yml` 及 `ci/yunxiao-agent-service*.yml`；Higress 可在单实例配置 dev / prod 两套 MCP Server 路由。

## 补充决策：面向客户端的工具状态流（2026-12-21）

保留原同步 JSON 对话接口，新增 POST SSE 端点向 B/C 端发送工具调用开始、完成/失败状态和最终结构化结果。采用 SSE 是因为当前仅需服务端单向事件；不引入 WebSocket 或 A2UI。SSE 是客户端展示传输，不改变 Agent 到 Higress 的模型与 MCP 协议，也不暴露模型内部推理、工具入参或原始工具结果。详见功能技术设计及契约变更文档。

- **API / 合约**：见[Agent 工具进度流契约](../feature-docs/2026-12-17-miniapp-ai-takeout-agent/contract-changes.md#流式接口-post-app-apiagentchatstream)。

## 相关

- 功能设计：[`2026-12-17-miniapp-ai-takeout-agent/technical-design.md`](../feature-docs/2026-12-17-miniapp-ai-takeout-agent/technical-design.md)
- 契约变更：[`2026-12-17-miniapp-ai-takeout-agent/contract-changes.md`](../feature-docs/2026-12-17-miniapp-ai-takeout-agent/contract-changes.md)
