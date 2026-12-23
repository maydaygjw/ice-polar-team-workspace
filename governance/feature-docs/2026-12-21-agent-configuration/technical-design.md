# 系统 → 智能体管理 · 技术设计

已确认方案，2026-12-21。配套文档见[需求](requirements-spec.md)、[页面](ui-ux-design.md)、[契约](contract-changes.md)、[AgentScope 对照](agentscope-reference.md)和 [ADR-008](../../ADR/adr-008-agent-configuration.md)。

## 1. 范围和决策

本功能在 `backend` 动态菜单体系的「系统 → 智能体管理」下新增入口，前端通过独立 `VITE_AGENT_BASE_URL` 直连 `yshop-agent-service` 管理 API。Agent 服务拥有智能体配置、运行时、调试会话和持久化。

允许有限度与 `backend`（`yshop-server`）交互：
- **菜单**：由 `backend` 动态菜单表管理（支持角色权限分配）。
- **鉴权**：`yshop-agent-service` 管理 API 沿用现有模式，通过 `yshop-server` 校验管理员登录态与权限（不得信任浏览器直接提交的管理员或租户 ID）。
- **业务隔离**：Agent 配置模块不依赖 `backend` 业务 Java 模块，也不查询会员、商品、订单、商圈等业务表。

```mermaid
flowchart LR
  A["Admin 动态菜单 (/system/agent)"] -->|HTTPS 配置和调试 API| S[yshop-agent-service]
  S -->|管理员鉴权校验| B[yshop-server]
  S --> D[(MySQL 独立表<br/>当前与 yshop-server 同实例)]
  S --> R[(Redis 会话与租约<br/>无内存降级)]
  S -->|application 默认配置| L[LLM 网关]
  S -->|Spring AI MCP Client<br/>streamable-http + tools/list| M[MCP 网关]
  S --> P[Phoenix]
```

## 2. 通用定义

Agent 定义包含名称、编码、描述、系统提示词、输入参数 JSON Schema、允许的 MCP 工具及进度文案。默认模型与生成参数不写入 Agent 定义。本期不包含调用额度字段。

输入参数是通用数据。支持 `string`、`number`、`integer`、`boolean`、`enum`、`array`、`object`。仅支持本地 Schema 校验，不绑定业务字段目录、不触发远程选项接口。`businessRegionCode` 是普通字符串。系统提示词中的 `{variableName}` 由服务端按字段名从校验后的输入 Map 确定性替换；没有对应值时替换为空字符串，不调用模型加工变量。普通 Schema 字段和 `userId` 可作为提示词变量，`memberId`、`tenantId`、`authorization` 等身份/凭证字段不暴露并按空值替换。若提示词显式包含 `{userId}`，其实际值会进入模型提示词；Agent 启用会员画像或本人订单工具时，同一 ID 也作为 `X-Agent-User-Id` 隐藏参数注入。C 端从已验证 Token 和会话上下文取得变量，并共用同一模板组装器。后端工具按当前管理员租户校验目标会员。

工具参数按 MCP `tools/list` 返回的 inputSchema 暴露给模型。`application` 配置为敏感参数标注服务端隐藏/注入规则（如 `Authorization`、`X-Agent-User-Id`）。管理页和模型均只能看到剔除隐藏参数后的安全 Schema。不得把网关地址、凭证或隐藏参数渲染到浏览器。

## 3. 配置和资源来源

**Agent 配置与数据库**。管理 API 在 `yshop-agent-service` 内实现。通过 Spring Boot JDBC/MyBatis 或 Spring Data JDBC 接入 MySQL（当前环境配置指向与 `yshop-server` 相同的 MySQL 实例，但仅操作独立表 `agent_definition`、`agent_operation_log`，后续可直接切换数据源实现分库）。建表迁移由 `yshop-agent-service` 自带的 Flyway 管理。Admin 保存覆盖当前定义，不提供版本管理、历史发布或回滚功能。停用立即阻止新的运行与调试。

**LLM**。每个环境使用 `application` 配置中的 LLM 网关默认模型和生成参数。Admin 没有模型列表、模型选择或模型参数页面。切换默认模型通过环境配置部署完成。

**MCP（Spring AI MCP Client + 动态发现）**。
- 使用 Spring AI 官方 `spring-ai-starter-mcp-client` 基于 `streamable-http` 协议与 MCP 网关握手和通信。
- 通过 `tools/list` 动态拉取工具清单、描述和 inputSchema（可做短周期内存缓存并支持管理端手动刷新）。
- `application` 配置定义 MCP Server 连接、凭证、可选工具白名单（若配置非空则取交集；未配置则默认全部已发现工具可选）以及隐藏参数注入规则（如 `Authorization`、`X-Agent-User-Id`）。
- 运行时将 Agent 配置的启用工具与 MCP 实际发现工具（及可选白名单）取交集，注入隐藏参数后交给 Spring AI `ChatClient` 执行。

## 4. Redis 会话与并发控制

- Redis 保存 `conversationId`、`agentId`、Agent `revision`、`history`、租约和 `requestId` 幂等结果，并设置空闲过期时间（TTL）。
- **去掉内存降级逻辑**：当 Redis 不可用或读写失败时，直接抛出错误并拒绝执行（返回稳定错误码 `SESSION_STORE_UNAVAILABLE`），不再降级到 `ConcurrentHashMap`。
- 本期不限制每会话轮数、每轮模型请求数、每轮工具调用数和硬超时预算。

## 5. 调试和执行

管理端选择已保存的 Agent 后，页面按 `inputSchema` 生成表单并填入参数。没有 Schema 字段的 Agent 只显示对话输入框。管理端对话统一调用 `POST /admin-api/agents/{id}/chat/stream` 和同一个 Agent 执行器，不再提供单独的 debug 对话入口。请求上下文包括 `agentId`、`conversationId` 和 Schema 参数 JSON。配置更新时，正在执行的轮次继续使用开始时读取的内存快照，下一轮加载新定义。

1. 管理 API 调用 `yshop-server` 校验管理员权限，再校验 Agent 启用状态、通用 Schema 参数类型和必填规则。
2. `yshop-agent-service` 加载当前 Agent 定义和默认 LLM 配置，通过 MCP Client 获取最新启用工具集合（过滤隐藏参数）；按输入 schema 的字段名替换系统提示词变量。若绑定个人工具，从经 Schema 校验的管理端输入读取正整数 `userId` 并仅注入对应工具的隐藏参数，未提供时不向模型暴露个人工具。C 端则从已验证 Token 解析会员 ID 和会话商圈。两端调用共同模板组装器；原始 `userId` 只有在模板明确包含 `{userId}` 时才进入模型提示词。
3. 原子获取 Redis 会话租约（Redis 异常直接失败，不降级），检查 `requestId` 去重后调用 Spring AI `ChatClient` 执行对话与工具调用。
4. 通过工具调用回调/包装器向 SSE 推送稳定工具名、状态和配置文案（`started` / `completed` / `failed`）。
5. 保存回复与会话历史到 Redis 并释放租约。断连时取消任务。

## 6. AgentScope 参考

借鉴 ReActAgent 对提示词、Toolkit、会话和执行中间件的分层，MCP 能力从动态工具集合构造。由于本期去掉了硬额度限制，直接复用 Spring AI `ChatClient` 的自动工具调用循环即可，无需在初期重写推理循环。后续如重新引入额度限制，再切到显式循环或模型请求拦截器。细节见 [AgentScope 对照](agentscope-reference.md)。

## 7. 分期与验收

1. **基础能力**：`backend` 动态菜单与鉴权校验接口；`yshop-agent-service` MySQL 数据源 + Flyway 建表 + Redis 去降级。
2. **配置管理与 MCP 发现**：Agent CRUD、乐观锁、审计日志、JSON Schema 校验、`spring-ai-starter-mcp-client`（`streamable-http`）动态 `tools/list` 与隐藏参数过滤。
3. **通用运行时与 Admin 页面**：通用执行器、SSE 进度流、Admin `/system/agent` 列表、编辑表单和在线调试面板。
4. **验收**：验证动态菜单权限、`yshop-server` 鉴权代理、MySQL 独立表读写、MCP 动态发现与隐藏参数隔离、Redis 故障直接报错、通用 Schema 校验、断连取消和停用拦截。
