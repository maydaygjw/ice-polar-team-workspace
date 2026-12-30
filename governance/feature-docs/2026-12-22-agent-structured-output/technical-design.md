# 通用智能体结构化输出技术设计

状态：设计方案。

## 模块影响

- `yshop-agent-service`：Agent 定义持久化、Schema 校验、请求级结构化输出、模型结果校验、JSON 响应和 SSE result/error 契约。
- Admin：Agent 编辑表单增加输出 Schema 配置；调试页消费并通用展示文本及数据。
- Admin：在现有 MCP 工具配置页增加工具详情查看，复用已发现的安全工具描述与输入 Schema。
- MCP 查询契约：复用现有 `/admin-api/agents/mcp/tools`，不增加管理端查询 API 或 MCP 配置写接口。
- Higress / 默认模型：复用既有 OpenAI 兼容路由，模型请求按当前 Agent 输出 Schema 设置 `response_format.type=json_schema`。不增加业务专属路由和模型设置页。
- 智能选餐页面/业务消费端：不变更。

## 关键决策

### Schema 与提示词分工

Agent 定义新增可选 `outputSchema`，描述响应 `data` 对象。完整模型响应 Schema 由服务端组合为：

```json
{
  "type": "object",
  "properties": {
    "message": { "type": "string" },
    "data": {
      "type": "object",
      "properties": {
        "result": { "type": "string" }
      },
      "required": ["result"],
      "additionalProperties": false
    }
  },
  "required": ["message", "data"],
  "additionalProperties": false
}
```

提示词说明行为和工具规则，不需再手写输出 JSON 模板。`outputSchema` 只说明 `data` 的字段及结构。

`outputSchema` 仅用于约束模型结构化输出和校验返回数据，不提供输出表单定义或表单渲染能力。输入与输出 Schema 均作为 Agent 配置的独立字段。

### 模型约束与运行

- 在每轮最终模型请求上附加请求级 JSON Schema `response_format`，不通过全局应用配置固定某个 Agent 的 Schema。
- 当前 `yshop-agent-service` 使用 Spring AI 1.1.0 与 OpenAI Chat Model；Spring AI 1.1.0 的 OpenAI Chat Options 支持请求级 `responseFormat` JSON Schema。与 MCP 工具调用并用时需验证 Higress 当前路由/模型接受该请求格式。
- 保留已有 MCP 工具调用循环；调用工具的中间模型响应按现有工具调用协议处理，最终 assistant 内容再解析为通用 envelope。
- 输出成功后校验 `message` 类型和 `data` Schema；不合法时返回 `OUTPUT_INVALID`。不把无效 JSON回退为文本，也不自动重试，以符合已确认的失败语义。
- Higress/模型因 Schema 不兼容拒绝请求时，按模型调用错误终态处理；不降级到仅靠提示词要求 JSON。
- 未配置输出 Schema 时不设置 response_format，保持现有 text content 路径。

### 持久化与兼容

- `input_schema` 与 `output_schema` 分别存储在 `agent_definition` 独立列中；通用 `definition_json` 已移除。既有 Schema、提示词和工具绑定通过 Flyway 从旧 JSON 回填；工具绑定列表保存在 `tools_json`。
- 旧定义中缺少 `outputSchema` 时按 null 读取，沿用文本模式。
- 会话历史保存 assistant 原始结构化 JSON 字符串，使后续轮次看到与模型生成一致的内容；HTTP/SSE 响应将 `message` 和解析后的 `data` 分开给调用方。
- 幂等缓存保存完整响应 DTO，避免重试时丢失 `structuredData`。

### MCP 工具信息查看

- 复用现有 `GET /admin-api/agents/mcp/tools` 返回的 `name`、`description` 和已过滤的 `inputSchema`；工具仍通过 `tools/list` 动态发现并受服务端 allowlist 控制。
- 工具列表保留启用勾选和进度文案编辑；每项可展开只读详情，展示参数 key、类型、required、description，以及嵌套 object/array 的 Schema。
- 页面只使用服务端安全投影；`Authorization`、`X-Agent-User-Id` 等隐藏参数不展示、不允许编辑。
- 刷新继续使用现有 `refresh=true`；连接失败展示错误状态，不用原始 MCP 报文或隐藏 Schema 兜底。

## 处理流程

1. 保存/更新时检查输出 Schema 的 object 根节点、支持子集、字段约束和深度限制；非法配置经现有定义校验返回错误路径。
2. 运行时构造 `message + data` 完整 JSON Schema，并把 JSON Schema response format 合入本次 ChatClient 请求；MCP 工具回调保持现有注册和隐藏参数过滤。
3. 模型结束后解析 envelope，校验 `message` 和 `data`；成功则保存历史并返回 `reply=message`、`structuredData=data`、`outputFormat=STRUCTURED_JSON`。
4. 任何解析或校验失败均返回稳定错误；SSE 已开始时发送一个 error event，不发送 result event。
5. 管理页从现有动态发现结果展示 MCP 工具资料；该只读查看不改变 Agent 已选工具，也不新增 MCP 网关写操作。

## 风险与验证

- OpenAI 兼容协议不意味着所有路由/模型都支持完整 JSON Schema 子集或工具调用与结构化输出组合。实现前应对 dev 当前模型路由验证成功响应、工具调用后最终结构化响应和模型拒绝/无效响应。
- JSON Schema 严格模式支持子集可能要求所有对象显式 `required` 且 `additionalProperties=false`。Admin 校验器必须拒绝或明确提示不支持的 Schema；不能静默删掉字段约束。
- 输入/输出 schema 不得包含远程 `$ref`、脚本或动态表达式；只执行受限本地结构校验。
- 结构化结果仍是模型生成内容。Schema 校验不替代业务授权、商品状态检查或订单校验。

## 关联契约

接口字段及错误语义见 [`contract-changes.md`](contract-changes.md)。

## 参考

- Spring AI 1.1.0 OpenAI Chat 文档：<https://docs.spring.io/spring-ai/reference/1.1/api/chat/openai-chat.html>
- 项目现有通用 Agent 架构见 [`ADR-008`](../../ADR/adr-008-agent-configuration.md)。
