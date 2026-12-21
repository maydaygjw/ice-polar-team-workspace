# ADR-008 · 独立智能体配置和通用执行

## 状态

已实施并部署至 dev 环境（2026-12-21）。

## 背景

Agent 提示词、通用输入和工具选择需要可配置，并尽量与具体业务模块解耦，以便不同业务在各自 MCP 工具上复用。

## 架构图

```mermaid
flowchart LR
  A["Admin 动态菜单 (/system/agent)"] -->|"HTTPS /admin-api/agents/**<br/>Authorization + tenant-id"| S[yshop-agent-service]
  S -->|"POST /admin-api/system/auth/verify-permission<br/>通用管理员鉴权"| B[yshop-server]
  S -->|"POST /open-api/oauth2/token<br/>client_credentials (scope=agent)"| B
  S -->|"MySQL (agent_definition / agent_operation_log)<br/>迁移统一在 backend/sql/migrations"| D[(MySQL)]
  S -->|"会话与租约 (无内存降级)"| R[(Redis)]
  S -->|"application 默认模型"| L[LLM 网关]
  S -->|"McpSyncClient (streamable-http)<br/>X-MCP-Key + url/endpoint + tools/list<br/>注入 OAuth2 Authorization"| M[Higress MCP 网关]
  M -->|"OpenAPI 只读工具<br/>校验 scope=agent 与租户/归属"| B
  S --> P[Phoenix]
```

## 决策

1. **有限度依赖 `backend`**：在 `backend` 中配置「系统 → 智能体管理」动态菜单（支持角色权限）；管理员鉴权统一收口到 `yshop-module-system-biz` 的 `POST /admin-api/system/auth/verify-permission`（移除旧的 `admin-verify-url`）；不依赖 `backend` 业务 Java 模块。
2. **数据库与迁移策略**：`yshop-agent-service` 接入自有 MySQL 数据源（当前与 `yshop-server` 同库实例，全局共享配置、无 `tenant_id` 隔离）；建表迁移统一放在 `backend/sql/migrations/` 保持单流水线，后续拆库时再独立拆出。
3. **MCP 标准协议与动态发现**：使用 Spring AI 官方 `McpSyncClient`（`streamable-http`，拆分 `url` + `endpoint`，通过 `McpSyncHttpClientRequestCustomizer` 自动注入 `X-MCP-Key`），通过 `tools/list` 动态拉取工具清单与参数 Schema，剔除隐藏参数并按 `tenantId` 注入 OAuth2 `client_credentials`（`scope=agent`）令牌。
4. **去掉硬额度与 Redis 内存降级**：本期不做调用额度限制；Redis 不可用时直接返回 `503 SESSION_STORE_UNAVAILABLE`，不降级到内存。

| 方案 | 主要收益 | 代价 |
|---|---|---|
| 独立配置与执行 + 复用 `yshop-server` 菜单与通用鉴权 | 无业务代码耦合、落地快、权限体系一致 | 需维护 `verify-permission` 与 OAuth2 `agent` 令牌链路 |
| 完全零耦合（独立菜单 + 独立认证） | 绝对隔离 | 需自建认证与权限体系，前期成本高 |
| 每个 Agent 静态写代码 | 开始简单 | 新增 Agent 都要加分支并重新部署 |

## 影响

`backend`（`yshop-module-system-biz`）提供通用权限校验接口，`sql/migrations/` 管理菜单与配置表迁移；`yshop-agent-service` 提供配置管理 API、MCP 动态发现与通用执行器；Admin 提供 `/system/agent` 管理与调试页面。

## 相关

[技术设计](../feature-docs/2026-12-21-agent-configuration/technical-design.md) · [契约草案](../feature-docs/2026-12-21-agent-configuration/contract-changes.md)
