# 系统 → 智能体管理 · 通用接口草案

本功能仅改变 Admin 前端与 yshop-agent-service。不存在 yshop-server 配置接口，不调用业务模块接口。路径以 Agent Service 部署根域名为基准。认证方式由独立部署入口实现，Agent Service 必须验证管理员主体并按配置 API 操作记录审计。

## 1. Admin 菜单与 API 客户端

在 Admin「系统」下增加静态菜单「智能体管理」，静态路由为 `/system/agent`。Admin 直接请求配置的 Agent Service base URL。不要依赖业务后端动态菜单数据，也不新增 yshop-server 菜单迁移或业务 Controller。

Agent 管理 API 使用独立管理员凭证。凭证通过部署已配置的认证代理或 Agent Service 自身支持的验证方式传递，禁止在 Admin 静态代码写入共享 MCP key、LLM key 或长期服务密钥。Agent Service 仅依赖该认证机制提供的管理员身份，不查询业务用户或角色模块。权限粒度首期为 Agent 配置查看、编辑、调试、启停，可由 Agent Service 独立角色配置控制。

## 2. Agent Service 管理 API

前缀为 `/admin-api/agents`，所有 API 都在 yshop-agent-service 实现。列表、详情和操作审计只查 Agent Service 自有存储。

| 方法及路径 | 请求及响应 | 规则 |
|---|---|---|
| GET / | keyword、enabled、page、size → Agent 列表 | 返回名称、编码、状态、输入字段数、启用工具数、更新时间 |
| GET /{id} | id → 当前定义 | 返回通用 JSON Schema、提示词、额度、工具引用，不返回凭证或内部 MCP 地址 |
| POST / | definition → id、revision | code 唯一，默认 disabled。只能引用 application allowlist 已声明工具 |
| PUT /{id} | expectedRevision、definition → revision | 乐观锁。只校验配置结构和资源引用，不查询业务数据 |
| POST /{id}/validate | definition 或 revision → errors/warnings | 验证 JSON Schema、安全限制、工具引用、额度上限及提示词变量 |
| PUT /{id}/status | enabled、requestId → status | 幂等启停。停用后拒绝新会话与新轮次 |
| GET /{id}/debug/schema | → inputSchema、enabledTools、limits | 只回传通用字段定义和安全工具说明 |
| POST /{id}/debug/verify | input、conversationId? → errors、normalizedInput | 仅验证 JSON Schema 与会话格式，不调用模型或 MCP |
| POST /{id}/debug/stream | input、message、conversationId?、requestId → SSE | 使用同一通用执行器、默认模型和工具额度。响应 SSE tool/result/error |
| POST /{id}/chat/stream | 与 debug 相同的通用输入格式 | 可选通用运行接口。不绑定任何业务 Agent 或业务路由 |

错误使用稳定通用错误码 `INVALID_SCHEMA`、`REQUIRED_INPUT_MISSING`、`AGENT_DISABLED`、`TOOL_NOT_ALLOWED`、`MODEL_UNAVAILABLE`、`TOOL_UNAVAILABLE`、`TURN_LIMIT_REACHED`、`SESSION_LIMIT_REACHED`、`SESSION_EXPIRED`、`TURN_IN_PROGRESS`。SSE 建立前返回 HTTP 错误；建立后发送一次 error 终态。错误不能回显密钥或未过滤的网关响应。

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
  "limits": {
    "maxTurns": 12,
    "historyTurns": 8,
    "maxModelCallsPerTurn": 5,
    "maxToolCallsPerTurn": 4,
    "idleMinutes": 30,
    "turnTimeoutSeconds": 45,
    "toolTimeoutSeconds": 4
  },
  "tools": [
    { "name": "search_example", "enabled": true, "maxCallsPerTurn": 3,
      "progressMessage": "正在查询" }
  ]
}
```

`businessRegionCode` 和 `userId` 在此只是示例字符串。系统不得根据字段名调用业务服务、选择业务下拉选项或校验其是否存在。若上游 MCP 要求这些参数，由工具调用映射从 JSON input 传递，授权由 MCP 服务负责。身份凭证和工具隐藏参数不得放入 inputSchema 的用户字段。

Schema 允许平台支持的 JSON Schema 子集。首期支持 object、string、number、integer、boolean、enum、array、基础 object properties、required、description、title、minimum、maximum、minLength、maxLength。关闭 `$ref`、远程 schema、任意脚本和表达式。条件必填暂不支持，避免自定义表达式执行。Admin 的渲染控件由类型和 enum 直接决定。

## 4. 持久化与隔离

Agent Service 自有数据库保存 `agent_definition`（id、code、name、description、definition_json、enabled、revision、created_by、updated_by、created_at、updated_at）和 `agent_operation_log`（agent_id、operation、request_id、operator、input_digest、result、created_at）。约束 code 唯一，更新使用 revision 乐观锁，操作 requestId 幂等。数据库连接、迁移和备份由 Agent Service 自己管理。无需 backend/sql 迁移。

Agent Service Redis 保存 conversationId、agentId、Agent revision、history、acceptedTurns、租约、requestId 结果和过期时间。维度至少包含 Agent ID 和会话 ID。一个用户输入被接纳后计一轮。历史裁剪不改变累计轮数。Redis 不可用时关闭需要硬额度保证的执行，不降级到实例内计数。

## 5. application 配置契约

Agent Service application 配置提供各环境独立的：

- LLM 网关 base URL、认证凭证、默认模型和默认生成参数
- MCP Server 连接别名、协议、URL、认证引用、允许工具及模型可见 inputSchema
- 工具隐藏参数及注入规则、超时、平台最大调用额度
- Agent 管理 API 认证配置及自身存储连接

配置样例：

```yaml
yshop:
  agent:
    limits:
      max-turns: 100
      max-model-calls-per-turn: 12
      max-tool-calls-per-turn: 20
      max-turn-timeout-seconds: 90
    llm:
      base-url: ${AGENT_LLM_BASE_URL}
      api-key: ${AGENT_LLM_API_KEY}
      default-model: ${AGENT_LLM_DEFAULT_MODEL}
    mcp:
      servers:
        - name: example
          url: ${AGENT_MCP_URL}
          protocol: streamable-http
          credential-ref: ${AGENT_MCP_CREDENTIAL}
          allowed-tools:
            - name: search_example
              description: Search example records
              input-schema:
                type: object
                properties:
                  businessRegionCode: { type: string }
                  userId: { type: string }
                required: [businessRegionCode, userId]
```

Agent 定义只能选择 `allowed-tools` 中的项。模型配置不出现在 Agent JSON 中，所有模型请求使用 `default-model`。环境配置只在 Agent Service 进程加载，Admin 无法读取密钥。变更资源时重启后生效。重启时对已有配置做启动校验，未找到的工具使关联 Agent 标记为不可运行并显示原因。

## 6. Admin 前端兼容

Admin 页面调用 Agent Service base URL，不使用现有 yshop-server Axios 默认 baseURL。不同环境通过 Admin 部署时的 Agent Service URL 配置决定。配置菜单可以静态显示，API 不可达时在本页展示“Agent 服务不可用”，不回退到业务 API。

调试面板调用 `/debug/schema` 生成通用表单，调用 `/debug/verify` 展示缺参和类型错误。用户修改 input JSON 后可以用原生 JSON 编辑器作为高级模式。页面显示模型/工具次数、轮数、耗时和 SSE 工具进度，不把内部推理或凭证展示给操作者。
