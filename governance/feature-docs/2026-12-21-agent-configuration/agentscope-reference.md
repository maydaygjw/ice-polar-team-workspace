# AgentScope 封装参考

对照 AgentScope Java 2.0.5 文档和源码，提取可用于独立 Agent 配置服务的执行概念。AgentScope 只是参考，不要求接入其 SDK 或 Service。

## 对象映射

| AgentScope 概念 | 本设计中的对应物 |
|---|---|
| Agent 的 name、description、system | Agent 定义和提示词 |
| Model、ModelRegistry | 使用 LLM 网关 `application` 默认模型。Admin 不提供模型选择 |
| Toolkit、MCP Client | 通过 Spring AI `spring-ai-starter-mcp-client`（`streamable-http`）动态 `tools/list` 构造的 MCP 工具集合 |
| RuntimeContext、StateStore | Agent 输入 JSON、`conversationId` 和 Redis（无内存降级）/ MySQL 状态 |
| Middleware | 工具进度回调和 SSE 事件的统一钩子 |

## 对本设计的影响

1. Admin 编辑 Agent 定义、通用 JSON Schema、提示词和 MCP 工具勾选（动态发现）。
2. `yshop-agent-service` 根据输入 Schema 做通用校验，通过 `application` 默认配置构造模型，通过 MCP Client 动态发现工具并过滤隐藏参数。
3. 本期去掉调用额度限制，因此直接复用 Spring AI `ChatClient` 的自动工具调用循环；后续如重新引入硬额度，再在模型请求发送处独立计数。
4. Agent 配置中不保存业务模块 Java 类型、业务校验器、业务查询 API 或工具凭证。
5. 本期不做多智能体协作和版本历史管理。

参考：[Agent](https://java.agentscope.io/v2.0.5/en/docs/building-blocks/agent.md)、[Toolkit](https://java.agentscope.io/v2.0.5/en/docs/building-blocks/tool.md)、[Middleware](https://java.agentscope.io/v2.0.5/en/docs/building-blocks/middleware.md)。
