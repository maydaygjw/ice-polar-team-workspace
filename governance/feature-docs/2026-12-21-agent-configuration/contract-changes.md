# 系统 → 智能体管理 · 接口契约

状态：已确认决策，待实施。本功能涉及 Admin 前端、`yshop-agent-service`，以及有限度的 `yshop-server` 配合（动态菜单 + 管理员鉴权校验）。

## 1. Admin 菜单与 `yshop-server` 鉴权接口

- **动态菜单**：在 `backend`（`system_menu`）的「系统」目录下新增动态菜单「智能体管理」，路由 `/system/agent`，配合权限标识控制访问（如 `system:agent:query`、`system:agent:update`、`system:agent:debug`）。
- **鉴权校验**：`yshop-agent-service` 的 `/admin-api/agents/**` 在每次请求进入时，携带前端传入的 `Authorization` / `tenant-id` 调用 `yshop-server` 的通用管理员权限校验接口 `POST /admin-api/system/auth/verify-permission`（位于 `system` 模块，所有独立服务/菜单共用），校验通过后取得可信的管理员身份（operator），禁止信任前端直接传入的管理员 ID。
- 前端使用独立 `VITE_AGENT_BASE_URL` 直连 `yshop-agent-service`；`yshop-agent-service` 不可达时页面显示连接失败，不回退业务 API。

## 2. Agent Service 管理 API

前缀为 `/admin-api/agents`，全部在 `yshop-agent-service` 实现。列表、详情、配置变更和操作审计仅查 `yshop-agent-service` 自有表。

| 方法及路径 | 请求及响应 | 规则 |
|---|---|---|
| GET / | `keyword`、`enabled`、`page`、`size` → Agent 列表 | 返回名称、编码、状态、输入字段数、启用工具数、更新时间 |
| GET /{id} | `id` → 当前定义 | 返回通用 JSON Schema、提示词、工具引用，不返回凭证、隐藏参数或内部 MCP 地址 |
| POST / | 顶层 `code`、`name`、`description`、`systemPrompt`、`inputSchema`、`outputSchema`、`tools`、`requestId` → `id`、`revision` | `code` 唯一，默认 `disabled`。引用工具须在 MCP 动态发现列表（及可选白名单）中 |
| PUT /{id} | 顶层配置字段 `name`、`description`、`systemPrompt`、`inputSchema`、`outputSchema`、`tools`，另含 `expectedRevision`、`requestId` → `revision` | 乐观锁。只校验配置结构和工具引用，不查询业务数据 |
| POST /{id}/validate | 顶层配置字段或 `revision` → `errors` / `warnings` | 验证 JSON Schema、安全限制及工具引用 |
| PUT /{id}/status | `enabled`、`requestId` → `status` | 幂等启停。停用后拒绝新会话与新轮次 |
| GET /mcp/tools | `refresh?` → 安全工具列表 | 调用 Spring AI MCP Client `tools/list` 动态获取工具名、描述、剔除隐藏参数后的 `inputSchema` |
| GET /{id}/debug/schema | → `inputSchema`、`enabledTools` | 只回传通用字段定义和安全工具说明 |
| POST /{id}/debug/verify | `input`、`conversationId?` → `errors`、`normalizedInput` | 仅验证 JSON Schema 与会话格式，不调用模型或 MCP |
| POST /{id}/chat/stream | `input`、`message`、`conversationId?`、`requestId` → SSE | 管理端唯一的动态 Agent 对话入口，使用通用执行器和默认模型，推送 SSE `tool` / `result` / `error`；在线调试与运行不再使用不同对话接口 |

错误使用稳定通用错误码：`UNAUTHORIZED`、`FORBIDDEN`、`INVALID_SCHEMA`、`REQUIRED_INPUT_MISSING`、`AGENT_DISABLED`、`TOOL_NOT_ALLOWED`、`MCP_UNAVAILABLE`、`MODEL_UNAVAILABLE`、`TOOL_UNAVAILABLE`、`SESSION_STORE_UNAVAILABLE`、`SESSION_EXPIRED`、`TURN_IN_PROGRESS`。SSE 建立前返回 HTTP 错误；建立后发送一次 `error` 终态。错误不能回显密钥或未过滤的网关响应。

## 3. Agent 定义示例

```json
{
  "code": "general_assistant",
  "name": "通用助手",
  "description": "使用允许的 MCP 工具回答用户问题",
  "systemPrompt": "根据用户输入和工具返回的信息完成目标，不要编造工具事实。",
  "inputSchema": {
    "type": "object",
    "properties": {
      "businessRegionCode": { "type": "string", "title": "商圈编码" },
      "userId": { "type": "string", "title": "用户 ID" },
      "limit": { "type": "integer", "title": "数量", "minimum": 1, "maximum": 20 }
    },
    "required": ["businessRegionCode", "userId"]
  },
  "tools": [
    {
      "name": "search_example",
      "enabled": true,
      "progressMessage": "正在查询"
    }
  ]
}
```

`businessRegionCode` 和 `userId` 在此只是示例字符串。系统不得根据字段名调用业务服务、选择业务下拉选项或校验其是否存在。隐藏参数（如 `Authorization`、`X-Agent-User-Id`）不会出现在模型或前端可见的 Schema 中，由服务端在调用 MCP 时注入。

系统提示词支持从校验后的输入 Map 按字段名确定性替换 `{variableName}`，不调用模型加工变量。管理端可替换普通 schema 字段和 `userId`；`memberId`、`tenantId`、`authorization` 等其他隐藏身份/凭证字段按空值替换。C 端从已验证登录 Token 和会话上下文取得变量，并使用相同模板组装器。若提示词模板明确包含 `{userId}`，会员 ID 会进入模型提示词；个人 MCP 工具的 `userId` 仍由 Agent 服务端通过隐藏参数 `X-Agent-User-Id` 注入，不暴露给模型工具参数 schema 或前端。启用个人画像或本人订单工具时，管理端 `userId` 仅接受正整数；工具后端仍按已验证租户核对会员归属，跨租户或不存在的会员不得读取个人数据。管理员 `Authorization` 只用于管理权限及租户校验，不能替代目标会员 ID。

Schema 允许平台支持的 JSON Schema 子集：`object`、`string`、`number`、`integer`、`boolean`、`enum`、`array`、基础 `properties`、`required`、`description`、`title`、`minimum`、`maximum`、`minLength`、`maxLength`。关闭 `$ref`、远程 schema、任意脚本和表达式。

## 4. 持久化与 Redis

- **MySQL 自有表**（Flyway 迁移由 `yshop-agent-service` 管理；当前数据源与 `yshop-server` 指向同一 MySQL 实例，后续可独立拆库）：
  - `agent_definition`（`id`、`code`、`name`、`description`、`system_prompt`、`input_schema`、`output_schema`、`tools_json`、`enabled`、`revision`、`created_by`、`updated_by`、`created_at`、`updated_at`）；Schema 与提示词独立列存储，不再有整体 `definition_json`，工具绑定继续存为 `tools_json`
  - `agent_operation_log`（`id`、`agent_id`、`operation`、`request_id`、`operator`、`input_digest`、`result`、`created_at`）
- **Redis**：保存 `conversationId`、`agentId`、Agent `revision`、`history`、租约、`requestId` 结果和空闲 TTL。**去掉内存降级逻辑**：Redis 不可用时直接返回 `SESSION_STORE_UNAVAILABLE`。

## 5. `application` 配置契约

```yaml
spring:
  datasource:
    url: ${AGENT_DB_URL}
    username: ${AGENT_DB_USERNAME}
    password: ${AGENT_DB_PASSWORD}
  flyway:
    enabled: true
    locations: classpath:db/migration
    table: agent_flyway_schema_history
  ai:
    openai:
      base-url: ${AGENT_LLM_BASE_URL}
      api-key: ${AGENT_LLM_API_KEY}
      chat:
        options:
          model: ${AGENT_LLM_DEFAULT_MODEL}
    mcp:
      client:
        enabled: true
        streamable-http:
          connections:
            default:
              url: ${AGENT_MCP_URL}

yshop:
  agent:
    admin-auth-verify-url: ${AGENT_ADMIN_AUTH_VERIFY_URL}
    mcp:
      # 可选：为空表示暴露 tools/list 发现的全部工具；非空表示仅暴露白名单内工具
      allowlist: []
      # 不暴露给模型和前端、由服务端注入的隐藏参数名
      hidden-params:
        - Authorization
        - X-Agent-User-Id
    session:
      idle-ttl-minutes: 30
      max-history-turns: 8
```

`flyway.table` 使用独立的 `agent_flyway_schema_history`，避免与同库实例下的 `yshop-server` 迁移记录表冲突。

## 6. Admin 前端兼容

Admin 页面通过独立 `VITE_AGENT_BASE_URL` 调用 `yshop-agent-service`，携带管理员 `Authorization` 与 `tenant-id`。配置页提供「刷新工具」按钮调用 `GET /admin-api/agents/mcp/tools?refresh=true` 获取最新 MCP 工具列表。

调试面板调用 `/debug/schema` 生成通用表单，调用 `/debug/verify` 展示缺参和类型错误。页面显示 SSE 工具进度和最终结果，不展示模型隐藏推理、凭证或隐藏 MCP 参数。
