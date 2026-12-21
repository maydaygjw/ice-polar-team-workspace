# 系统 → 智能体管理 · 需求规格

状态：已确认决策，待实施。相关文档：[Admin 页面](ui-ux-design.md)、[技术设计](technical-design.md)、[接口契约](contract-changes.md)、[ADR-008](../../ADR/adr-008-agent-configuration.md)。

## Scope

- 在 `backend` 菜单体系中为 Admin「系统」下新增动态菜单「智能体管理」，支持角色权限控制；前端直连 `yshop-agent-service`。
- 允许有限度与 `backend`（`yshop-server`）交互：管理 API 鉴权由 `yshop-server` 代理/校验，菜单由 `backend` 动态下发。
- 在 `yshop-agent-service` 中创建、编辑、校验、启停通用 Agent 配置，并在同页在线调试。
- Agent 参数采用通用 JSON Schema，字段名称不触发任何业务查询或专用控件。
- LLM 模型和生成参数使用 LLM 网关 `application` 默认配置。
- MCP 接入采用 Spring AI 官方 `spring-ai-starter-mcp-client`（标准 `streamable-http`），通过 MCP `tools/list` 动态拉取工具清单和参数 Schema，并受 `application` 中的隐藏参数注入规则和工具白名单约束。
- 本期不限制调用额度（不做每会话轮数上限、每轮模型请求数上限、每轮工具调用数上限和硬超时预算）。
- 本期不做 Agent 版本历史、智能体协作、模型配置页、网关资源管理页。
- 业务领域数据（会员、商品、订单、商圈）仍不直接由 Agent 配置模块查询或校验；`yshop-agent-service` 仅管理自身配置表与运行状态。

## Use Cases

1. 管理员登录 Admin，通过角色授权看到「系统 → 智能体管理」动态菜单，直连 `yshop-agent-service` 查看已有配置。
2. 管理员填写名称、提示词、输入 Schema、会话空闲配置和可选 MCP 工具（来自 MCP `tools/list` 动态发现），保存为当前配置。
3. 管理员预检通用字段后进行在线调试，查看工具进度与最终结果。
4. 管理员启用或停用 Agent。停用后新对话和新轮次被拒绝。
5. 运维通过 `yshop-agent-service` 的 `application` 配置调整默认 LLM、MCP Server 连接及隐藏参数/白名单规则，重启后生效。

## Business Rules

- Agent 定义与配置持久层归 `yshop-agent-service`。当前 MySQL 连接配置与 `yshop-server` 指向同一数据库实例，但表结构独立、由 Flyway 管理迁移，后续可平滑分离为独立库。
- 管理 API 鉴权通过 `yshop-server` 代理/校验管理员身份与权限；`yshop-agent-service` 不信任浏览器直接提交的管理员或租户 ID。
- Agent 的名称和字段 key 均不触发隐式业务逻辑。`businessRegionCode` 是普通字符串，`userId` 是普通字符串或数字。
- 输入字段只按 JSON Schema 做类型和必填检查。不访问业务下拉、选项 API 或校验业务 ID 存在性。
- Admin 仅可从 MCP `tools/list` 返回且未被服务端屏蔽的工具中勾选。密钥、MCP URL、模型选择及默认生成参数不可编辑或读取；隐藏注入参数（如 `Authorization`、`X-Agent-User-Id`）不对模型和前端暴露。
- 本期**去掉调用额度限制**，但保留会话租约锁（防止同一会话并发写入）与会话空闲过期机制（TTL）。
- **去掉 Redis 降级逻辑**：Redis 不可用时直接返回错误拒绝执行，不降级到实例内存。
- LLM 提前 STOP 不自动视为任务成功，调试结果应明确标记结束状态（模型结束、模型错误、工具错误等）。

## Admin Requirements

- `backend` 新增「系统 → 智能体管理」动态菜单（路由 `/system/agent`）及对应权限标识。
- 前端请求通过独立 `VITE_AGENT_BASE_URL` 直连 `yshop-agent-service`。
- 配置表单含基本信息、参数 Schema、MCP 工具选择（动态拉取）、系统提示词及启停状态（不包含额度配置区）。
- Schema 参数按 `string`、`number`、`integer`、`boolean`、`enum`、`array`、`object` 渲染通用控件。不根据字段名替换为商圈/会员选择器。
- 在线调试根据 Schema 生成通用表单，可在原生 JSON 编辑器中提交复杂 `array`/`object` 输入。
- 调试开始前仅检查 Schema 和 Agent 状态；缺参或类型错误时不调用模型/MCP。
- 调试显示工具进度与最终结果，不展示模型隐藏推理、凭证或隐藏 MCP 参数。
- `yshop-agent-service` 不可达时显示连接失败，不调用业务后端兜底。

## Acceptance Criteria

1. 管理员按角色权限可见「系统 → 智能体管理」动态菜单；查看和保存 Agent 配置的请求直连 `yshop-agent-service`，并经由 `yshop-server` 完成管理员鉴权。
2. `yshop-agent-service` 独立连接 MySQL（Flyway 自动建表），且无 `backend` 业务模块 Java 依赖。
3. 运行参数 `businessRegionCode` 显示普通文本框，`userId` 显示普通字符串/数字框，不触发业务查询。
4. 编辑 Agent JSON 中不存在模型 ID、模型供应商、LLM URL、LLM 凭证、MCP URL 或 MCP 凭证字段。
5. MCP 工具清单通过 `spring-ai-starter-mcp-client`（`streamable-http`）的 `tools/list` 动态获取，隐藏参数不会暴露给前端或模型。
6. Redis 不可用时直接报错，不降级到内存会话。
7. 参数缺失、类型不符、工具不允许、Agent 停用、模型/工具不可用和连接中断均有稳定终态。
