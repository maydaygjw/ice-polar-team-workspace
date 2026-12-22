# 通用智能体结构化输出需求规格

状态：需求已确认，设计中。既有智能体管理规格见 [`2026-12-21-agent-configuration`](../2026-12-21-agent-configuration/requirements-spec.md)。

## Scope

### In Scope

- 通用智能体定义可配置可选的输出参数 Schema，供模型生成可供程序读取的数据。
- 配置结构化输出的智能体同时返回一段自然语言文本和符合 Schema 的 JSON 数据。
- Admin 智能体编辑页可维护输出参数 Schema；在线调试页按通用方式展示文本和 JSON 数据。
- 智能体管理页可查看当前可用 MCP 工具的名称、描述和公开输入参数定义。
- `yshop-agent-service` 对模型输出进行 JSON 解析和 Schema 校验；无效结构返回明确错误。

### Out of Scope

- 智能选餐及任何业务专属 Agent 的消费端适配；该页面后续下线，不纳入本需求。
- 商品、订单、会员等业务字段的专用表单、卡片、查询、验证或权限逻辑。
- 修改默认模型选择、Higress 路由或 MCP 工具目录管理。
- 新建 MCP Server 管理、连接配置、凭证管理或工具注册功能；只展示 Agent Service 已动态发现且允许暴露的工具信息。
- 对既有自由文本 Agent 强制要求 Schema 或改变其现有返回方式。

## Use Cases

1. 管理员编辑通用 Agent，声明 `data` 的字段、类型、必填约束和描述，并保存配置。
2. 在线调试时，模型调用已启用工具后，按结构返回 `{ "message": "...", "data": { ... } }`。
3. 调试页展示 `message` 文本和 `data` 通用 JSON；管理员可检查原始数据，不依赖业务字段含义。
4. 未配置输出 Schema 的 Agent 继续返回纯文本。
5. 管理员可从 MCP 工具列表展开查看工具说明和公开参数的类型、必填状态、描述及嵌套 Schema。

## Business Rules

- 输出 Schema 仅定义机器可读 `data` 的结构。结构化响应的 `message` 是固定通用文本字段，由系统加入模型响应契约；Agent 作者无需在提示词重复编写 JSON 模板。
- 系统提示词描述 Agent 的行为、业务规则、工具使用和文本语气；输出 Schema 描述字段形状、类型及约束，两者各司其职。
- Agent 管理模块不解释 Schema 字段名称，不按业务字段产生专用 UI 或业务调用。
- 模型只可将工具返回或对话中可信的信息放入 `data`；Schema 保证数据形状，不保证业务事实真实。
- 配置输出 Schema 时，模型返回必须同时包含字符串 `message` 和符合 Schema 的 object `data`。
- 输出 Schema 不存在时保持原文本行为和既有响应兼容性。
- JSON 解析失败、缺少 `message` / `data` 或 `data` 不符合 Schema 时，返回明确错误，不返回不合格数据。

## Frontend Requirements

- 智能体编辑页提供独立“输出参数 Schema”区域，支持通用参数编辑及原始 JSON Schema 编辑。
- Schema 编辑器展示字段名称、类型、必填和描述等通用属性，不使用商品、订单等业务词汇驱动特殊控件。
- 调试页显示模型文本和 JSON 数据；JSON 使用通用树/格式化视图，并可复制原始 JSON。
- 自由文本 Agent 的调试交互保持现有样式，不显示空的 JSON 区域。
- 无效模型输出显示稳定错误提示，不将错误 JSON 当作成功结果展示。
- MCP 信息在现有工具配置区域查看；工具描述和参数来自服务端安全投影，管理页不显示被隐藏的鉴权参数。

## Edge Cases

- 输出 Schema 结构不受支持或定义非法：保存/校验指出具体路径，不能悄悄忽略。
- 模型响应不是 JSON、字段缺失、类型错误或被截断：返回输出无效错误并结束当前轮次。
- 模型或 Higress 不支持请求携带的 JSON Schema：运行失败并保留模型错误终态，不伪装成已满足结构约束。
- MCP 工具列表加载失败：页面显示可重试错误，不展示不完整信息作为最新结果。
- MCP 工具没有描述或没有公开参数：分别显示无描述/无参数状态；隐藏参数始终不显示。
- 输出 Schema 已保存后，旧 Agent 历史会话中存在纯文本 assistant 消息：继续按历史原内容使用，不要求回填历史。
- SSE 已开始后输出校验失败：只发送一次 `error` 终态，不发送成功 `result`。

## Acceptance Criteria

1. Admin 可为任意通用 Agent 声明输出 `data` 的 JSON Schema，并通过已有校验/保存流程管理。
2. 输出 Schema 和系统提示词分别控制数据结构与行为规则，配置和调试不出现业务专用分支。
3. 结构化模式的成功结果同时含自然语言 `reply` 和符合 Schema 的 `structuredData`。
4. 在线调试页通用展示 `reply` 与 `structuredData`，且允许查看/复制 JSON。
5. 未配置输出 Schema 时，既有自由文本请求和响应保持兼容。
6. JSON 无效或不符合输出 Schema 时返回明确错误，不展示不合格数据；SSE 不产生成功终态。
7. 智能选餐及其消费页面不在本需求改动和验收范围内。
8. 管理页可显示当前 allowlist 过滤后的 MCP 工具名称、描述及公开参数 Schema；隐藏参数不会泄露到页面。

## Assumptions

- 输出 Schema 的根类型为 object；模型完整响应固定为 `{ "message": string, "data": object }`。
- Agent 定义仍由 `yshop-agent-service` 管理，Admin 仍直连该服务。
- 目标 Higress 路由使用 OpenAI 兼容请求；目标模型须支持与工具调用并用的 JSON Schema `response_format`，在实现验证阶段确认。
