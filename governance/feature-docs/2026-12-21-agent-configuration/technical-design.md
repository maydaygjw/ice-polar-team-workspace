# 系统 → 智能体管理 · 技术设计

提案，2026-12-21。配套文档见[需求](requirements-spec.md)、[页面](ui-ux-design.md)、[契约](contract-changes.md)、[AgentScope 对照](agentscope-reference.md)和 [ADR-008](../../ADR/adr-008-agent-configuration.md)。

## 1. 范围和决策

本功能在 Admin 的「系统 → 智能体管理」增加一个静态菜单入口。Admin 前端直接访问独立的 yshop-agent-service 管理 API。Agent 服务拥有智能体配置、运行时、调试会话和持久化。

本功能不依赖、引用或请求 yshop-server 业务接口、会员/商品/订单服务、业务参数查询接口或业务表。它只使用 Agent 自有持久层、环境 application 配置中的 LLM 默认连接和 MCP allowlist。MCP 工具可能连接外部系统，调用权限和数据范围由该 MCP 工具自身负责。本功能不对这些外部工具作业务认证承诺。

Admin 身份认证由 Admin → Agent Service 的部署入口完成，采用与业务服务解耦的认证方式，具体由部署环境确定。Agent Service 管理 API 应有独立的管理员校验、审计及网络访问控制。不得假设 yshop-server 会代为鉴权，也不得信任浏览器直接提交的管理员或租户 ID。

```mermaid
flowchart LR
  A[Admin 静态菜单] -->|HTTPS 配置和调试 API| S[yshop-agent-service]
  S --> D[(Agent 自有配置存储)]
  S --> R[(Redis 会话、轮次、额度)]
  S -->|application 默认配置| L[LLM 网关]
  S -->|application allowlist| M[MCP 网关]
  S --> P[Phoenix]
```

## 2. 通用定义

Agent 定义包含名称、编码、描述、系统提示词、输入参数 JSON Schema、允许的 MCP 工具、工具用途、调用限额、会话/轮次额度和进度文案。默认模型与生成参数不写入 Agent 定义。

输入参数是通用数据。支持 string、number、integer、boolean、enum、array、object。required/requiredIf 仅支持本地 Schema 验证。Admin 为 string/number/boolean/enum 生成通用输入控件。Schema 不绑定业务字段目录、不触发远程选项接口。`businessRegionCode` 是字符串，`userId` 是普通输入值。填写这些值不等于业务认证或授权。

工具参数按 MCP 输入 Schema 暴露给模型。application 配置为敏感参数标注服务端注入或隐藏策略。管理页只展示安全的参数说明。不得把网关地址、凭证或隐藏参数渲染到浏览器。

## 3. 配置和资源来源

**Agent 配置**。管理 API 在 yshop-agent-service 内实现。数据库仅存 Agent 定义、状态、管理员操作审计、更新时间和乐观锁修订号。Admin 保存覆盖当前定义，不提供版本管理、历史发布或回滚功能。停用立即阻止新的运行与调试。

**LLM**。每个环境使用 application 配置中的 LLM 网关默认模型和生成参数。Admin 没有模型列表、模型选择或模型参数页面。切换默认模型通过环境配置部署完成。

**MCP**。MCP Server 连接、协议、凭证、工具 allowlist、安全输入 Schema 由 application 配置提供。Admin 不访问网关 Console，不调用网关目录同步接口。管理 API 从 Agent 服务本地配置投影出可选工具。新增或修改工具需改 application 配置并重启。模型一次只能选择 Agent allowlist 与 application allowlist 的交集。

服务端在模型调用前校验 MCP 工具名、参数 Schema、调用次数和总截止时间。凭证等注入参数只由服务端添加。用户可填写的通用业务参数按普通文本处理，不做身份验证。工具的认证授权由 MCP 服务独立实施。

## 4. 调试和执行

在线调试只需要选择已保存的 Agent，页面按 inputSchema 生成表单并填入任意测试值。没有 Schema 字段的 Agent 只显示对话输入框。调试和正式运行调用同一个 Agent 执行器。调试上下文包括 Agent ID、conversationId 和 Schema 参数 JSON。上下文变更时重置会话。配置更新时正在执行的轮次继续使用轮次开始时读取的内存快照，下一轮加载新定义。

1. 管理 API 校验自身管理员权限、Agent 状态、通用 Schema 参数类型和必填规则。校验不调用业务模块，也不查询字段值。
2. Agent Service 绑定当前 Agent 定义和默认 LLM 配置，预先过滤启用工具，并校验 MCP application allowlist。
3. 每轮原子分配轮数和会话租约，检查 requestId 去重后开始模型调用。服务端用单个截止时间约束整轮。
4. 每次真实模型 HTTP 请求计一次模型交互。关闭不可见的客户端重试。LLM 网关内部供应商重试由网关自己的策略控制。
5. 每个真实工具请求计一次工具调用，包括失败请求。服务端按参数 Schema 校验后调用 MCP。先串行处理同批工具调用，进度事件只返回稳定工具名和配置文案。
6. 达到模型、工具或时间上限后，在剩余模型额度允许时生成收尾文本。达到所有上限时返回明确终态。模型 STOP 只代表本次模型调用结束。
7. 保存回复、工具摘要、统计和会话历史，释放租约。断线取消后续模型和 MCP 请求。无法停止的外部 MCP 操作需要由 MCP 服务自己的超时和取消实现兜底。

## 5. 建议默认额度

| 设置 | 默认值 | 计数方式 |
|---|---:|---|
| 每会话最多轮数 | 12 | 接纳一条新的用户消息计一轮，重试同 requestId 不重复计数 |
| 最近历史轮数 | 8 | 只控制送入模型的历史，不影响累计总轮数 |
| 每轮最多模型交互 | 5 | 每个发往模型网关的 HTTP 请求计一次 |
| 每轮最多工具调用 | 4 | 每个 MCP tools/call 计一次，错误也计 |
| 会话空闲时间 | 30 分钟 | 超期后拒绝续用旧 conversationId |
| 每轮总超时 | 45 秒 | 所有模型和 MCP 请求共用截止时间 |
| 单工具超时 | 4 秒 | 受整轮剩余时间约束 |

运维可在 application 配置设定平台硬上限。Admin Agent 定义只能设定不高于硬上限的值。轮次额度属于 Agent 服务，与业务租户计费无关。

## 6. AgentScope 参考

借鉴 ReActAgent 对提示词、Toolkit、会话和执行中间件的分层，MCP 能力从工具集合构造。`maxIters` 不应直接等同于每轮模型请求额度，需在实际模型请求发送点计数。通用执行模块保留简单的 Agent 定义接口，以后替换框架不改变 Admin 定义格式。多智能体协作和版本管理不在本期范围。细节见 [AgentScope 对照](agentscope-reference.md)。

## 7. 分期与验收

1. **Agent 自治配置**：Admin 静态菜单和直连接口，Agent Service 自有配置存储与管理 API，通用 Schema 参数定义及启停。
2. **通用运行时和调试**：按 Schema 生成表单，配置 LLM 默认项，基于 application MCP allowlist 调试，落实轮次、模型、工具和时间额度。
3. **验收与切换**：验证纯文本/数字/枚举/必填字段、空 Schema、MCP 成功/超时/参数错误、模型提前 STOP、超额、断连、requestId 重放和停用。检查网络调用只落在 Agent 自有存储、LLM 网关及 MCP 网关。

交付条件是新增同类 Agent 只需在 Admin 配置提示词、输入 Schema 和允许工具，无需增加业务模块依赖或 Agent 专属 Java 分支。不得以“智能选餐页面可用”作为通用功能验收标准。
