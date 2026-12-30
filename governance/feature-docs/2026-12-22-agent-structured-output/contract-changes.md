# 通用智能体结构化输出接口契约

状态：设计提案。

## Agent 定义

Agent Definition 增加可选字段：

| 字段 | 类型 | 语义 |
|---|---|---|
| `outputSchema` | JSON object / null | 定义结构化响应 `data` 的 JSON Schema；根节点必须为 object。缺省或 null 表示纯文本模式。 |

Schema 由 `POST /admin-api/agents`、`PUT /admin-api/agents/{id}` 保存，并由详情接口返回。`POST /admin-api/agents/{id}/validate` 校验输出 Schema；错误中指出 JSON 路径。沿用现有配置校验流程和 `INVALID_SCHEMA` 错误语义。

## 调试 Schema

`GET /admin-api/agents/{id}/debug/schema` 新增 `outputSchema`，与现有 `inputSchema` 并列。返回值只含 Agent 自身通用定义，不包含业务字段目录或业务数据。

## MCP 工具信息

复用既有 `GET /admin-api/agents/mcp/tools?refresh={true|false}`，不新增接口和请求字段。每个工具条目包含：

- `name`：工具名称。
- `description`：工具说明。
- `inputSchema`：工具公开输入参数 JSON Schema，含属性类型、必填定义、字段说明及嵌套结构。

响应只包含服务端 allowlist 允许展示的工具和移除隐藏参数后的 Schema；鉴权头、模拟用户等隐藏参数不得返回给 Admin。MCP 不可用时沿用 `MCP_UNAVAILABLE`。

## 对话响应

同步 JSON、SSE `result` 共用响应字段：

| 字段 | 类型 | 语义 |
|---|---|---|
| `reply` | string | 面向用户的自然语言文本。结构化模式取模型 envelope 的 `message`；文本模式沿用当前 reply。 |
| `outputFormat` | enum | `TEXT` 或 `STRUCTURED_JSON`。 |
| `structuredData` | JSON value / null | 结构化模式取模型 envelope 的 `data` 并通过 `outputSchema` 校验；文本模式为 null。 |

结构化模式模型响应 envelope：

```json
{
  "message": "已根据你的要求整理好结果。",
  "data": {
    "items": [
      { "name": "示例项目", "quantity": 2 }
    ]
  }
}
```

`data` 示例字段仅用于说明契约，Agent 管理服务不解释字段含义。调用方直接展示 `reply` 并按自身业务契约处理 `structuredData`。

## SSE 终态

- 正常调用继续发送已有 `tool` 进度事件，完成后发送一个 `result`，其中包含完整响应字段。
- 输出不是合法 JSON、缺少 `message`/`data` 或 `data` 不符合 Schema：发送一个 `error` 终态，稳定错误码 `OUTPUT_INVALID`；不发送 `result`。
- Higress/模型调用失败沿用 `MODEL_UNAVAILABLE` 终态，不降级为自由文本。
- Schema 配置错误沿用 Agent 定义校验错误语义 `INVALID_SCHEMA`，并在错误信息中指出输出 Schema 的路径。

## 兼容和存储

- `outputSchema` 为空时保留纯文本行为；响应新增字段按 `outputFormat=TEXT`、`structuredData=null` 返回。
- `inputSchema`、`outputSchema`、`systemPrompt` 和工具绑定作为独立字段保存；不使用整体 `definition_json`。`outputSchema` 只用于模型结构化输出，不配置输出表单。
- 不改现有请求体字段，不改鉴权、租户、工具白名单或隐藏参数契约。
- 仅影响 `yshop-agent-service` 管理/调试 API 和 Admin Agent 配置/调试消费；不更改智能选餐消费端契约。
- MCP 信息查看复用既有工具发现契约；本项不增加 MCP API，也不变更 MCP Server 配置或工具调用权限。
