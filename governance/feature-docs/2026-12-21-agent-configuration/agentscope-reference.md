# AgentScope 封装参考

对照 AgentScope Java 2.0.5 文档和源码，提取可用于独立 Agent 配置服务的执行概念。AgentScope 只是参考，不改变本项目的隔离边界，也不要求接入其 SDK 或 Service。

## 对象映射

| AgentScope 概念 | 本设计中的对应物 |
|---|---|
| Agent 的 name、description、system | Agent 定义和提示词 |
| Model、ModelRegistry | 使用 LLM 网关 application 默认模型。Admin 不提供模型选择 |
| Toolkit、MCP Client | Agent Service 按 application allowlist 构造的 MCP 工具集合 |
| `maxIters` | Agent 内部迭代上限。每轮真实模型请求数仍须在发送处独立计数 |
| RuntimeContext、StateStore | Agent 输入 JSON、conversationId 和 Agent 自有 Redis/数据库状态 |
| Middleware | 模型、工具、额度和 SSE 事件的统一执行钩子 |

AgentScope 的 `maxIters` 是推理循环次数，不等同每轮实际模型 HTTP 请求数。AgentScope Java 的最大迭代收尾也可能请求模型生成总结，因此总模型请求必须在实际发请求位置计数。

## 对本设计的影响

1. Admin 编辑 Agent 定义、通用 JSON Schema、提示词、额度和 MCP 工具 allowlist 引用。
2. Agent Service 根据输入 Schema 做通用校验，通过 application 配置构造模型与工具。
3. 框架的自动工具循环必须置于统一预算控制之下。每个模型请求和 MCP 请求单独计数。
4. Agent 配置中不保存业务模块 Java 类型、业务校验器、业务查询 API 或工具凭证。
5. 本期不做多智能体协作和版本历史管理。

参考：[Agent](https://java.agentscope.io/v2.0.5/en/docs/building-blocks/agent.md)、[Toolkit](https://java.agentscope.io/v2.0.5/en/docs/building-blocks/tool.md)、[Middleware](https://java.agentscope.io/v2.0.5/en/docs/building-blocks/middleware.md)。
