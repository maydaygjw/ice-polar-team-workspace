# 系统 → 智能体管理 · 需求规格

状态：设计草案。相关文档：[Admin 页面](ui-ux-design.md)、[技术设计](technical-design.md)、[接口契约](contract-changes.md)。

## Scope

- Admin「系统」下增加静态「智能体管理」菜单，直连 yshop-agent-service。
- 在 Agent Service 中创建、编辑、校验、启停通用 Agent 配置，并在同页在线调试。
- Agent 参数采用通用 JSON Schema。字段名称不触发任何业务查询或专用控件。
- LLM 模型和生成参数使用 LLM 网关 application 默认配置。MCP 资源使用 Agent Service application 配置的 allowlist。
- 本期不做 Agent 版本历史、智能体协作、模型配置页、网关资源管理页。
- 本期不连接 yshop-server、backend 业务模块或业务数据库。不验证会员、用户、商圈、商品、订单或租户数据。菜单及管理 API 认证也不依赖业务 Controller。

## Use Cases

1. 管理员打开系统菜单，直连 Agent Service 查看已有配置。
2. 管理员填写名称、提示词、输入 Schema、额度和可用 MCP 工具，保存为当前配置。
3. 管理员预检通用字段后进行在线调试，查看工具进度、最终结果及调用统计。
4. 管理员启用或停用 Agent。停用后新对话和新轮次被拒绝。
5. 运维通过 Agent Service 的 application 配置调整默认 LLM 或 MCP allowlist，重启后生效。

## Business Rules

- Agent 定义与配置持久层归 yshop-agent-service。Admin 只承载菜单入口和前端交互。
- Agent 的名称和字段 key 均不触发隐式业务逻辑。`businessRegionCode` 是普通字符串，`userId` 是普通字符串或数字。
- 输入字段只按 JSON Schema 做类型和必填检查。不访问业务下拉、选项 API、认证 API或校验 ID 存在性。
- Admin 配置仅可勾选 application allowlist 中的 MCP 工具。密钥、URL、模型选择及默认生成参数不可编辑或读取。
- MCP 工具的业务认证和授权属于 MCP 工具自身。Agent Service 只负责自身 MCP 凭证、安全参数、调用预算和输入 Schema。
- LLM 提前 STOP 不自动视为任务成功。调试结果要标记模型结束、预算结束、模型错误或工具错误等运行状态。
- 首版额度建议每会话 12 轮、历史 8 轮、每轮 5 次模型请求、4 次工具调用、会话空闲 30 分钟、单轮 45 秒、单工具 4 秒。Agent 配置不得超出 application 硬上限。

## Admin Requirements

- Admin 新增静态路由 `/system/agent`，请求通过独立 Agent Service base URL。
- 配置表单含基本信息、参数 Schema、会话和调用额度、MCP 工具 allowlist 选择、系统提示词及启停状态。
- Schema 参数按 string、number、integer、boolean、enum、array、object 渲染通用控件。string 不根据名称变成商圈/会员选择器。
- 在线调试根据 Schema 生成通用表单。可在原生 JSON 编辑器中提交复杂 array/object 输入。
- 调试开始前仅检查 Schema 和 Agent 状态。缺参或类型错误时不调用模型/MCP，不计轮次。
- 调试显示本轮实际模型请求数、MCP 调用数、剩余预算、总耗时和脱敏工具进度。不展示模型隐藏推理和凭证。
- API 不可达时显示 Agent Service 连接失败，不调用业务后端兜底。

## Acceptance Criteria

1. 打开静态菜单、查看和保存 Agent 配置的网络请求全部直接到 Agent Service。
2. 运行参数 `businessRegionCode` 显示普通文本框，`userId` 显示普通字符串/数字框。调整这两个 key 不引起业务请求或特别校验。
3. 编辑 Agent JSON 中不存在模型 ID、模型供应商、LLM URL、LLM 凭证、MCP URL 或 MCP 凭证字段。
4. 只能选择 application allowlist 中已配置工具。工具配置由应用部署变更生效。
5. 参数缺失、类型不符、工具不允许、Agent 停用、模型超限、工具超限、请求超时和连接中断均有稳定终态。
6. Agent 配置、API 和持久层独立于 backend 模块。构建及依赖图中无 backend 业务模块引用。
