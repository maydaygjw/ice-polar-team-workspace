# Admin 页面 · 系统 → 智能体管理

通过 `backend` 动态菜单挂载在「系统」目录下，路由为 `/system/agent`，支持角色权限控制。页面通过独立 `VITE_AGENT_BASE_URL` 调用 `yshop-agent-service`，携带管理员凭证经 `yshop-server` 鉴权校验。

## 1. 菜单和列表

```text
系统
└── 智能体管理  →  /system/agent

智能体管理                                      [+ 新建]
名称或编码 [                 ] 状态 [全部 ▾] [查询]
名称             编码              状态    工具数  更新时间   操作
通用助手         general_assistant 启用    1       ...        编辑 调试 停用
```

新建、查看、编辑、在线调试、启用和停用。无版本列表、版本发布、回滚、额度配置或 Agent 协作入口。

## 2. 编辑页面

```text
通用助手                                  [保存] [校验] [在线调试]
基本信息 | 输入参数 Schema | MCP 工具 | 系统提示词

基本信息
显示名称 [通用助手]   Agent Key [general_assistant]
说明     [                                                   ]

参数 Schema
key                  type       required  title         默认控件
businessRegionCode   string       是       商圈编码      文本框
userId               string       是       用户 ID       文本框
limit                integer      否       返回数量      数字框
                                      [添加参数] [编辑原始 JSON Schema]

MCP 工具                                              [刷新工具]
[✓] search_example   按 Schema 接收参数并查询示例数据
```

- `title` 和 `description` 只作为普通展示文本。Admin 不根据 `userId`、`businessRegionCode` 等 key 替换组件类型，不调用远程选项接口，不检查值是否属于实际业务数据。`enum` 控件的选项来自 Agent 配置本身的 JSON Schema。
- MCP 工具清单通过 `GET /admin-api/agents/mcp/tools` 从 MCP `tools/list` 动态获取，支持点击「刷新工具」重新拉取。
- 提示词编辑区为纯文本，提供变量插入器，仅列出本轮已声明输入和系统提供的安全变量。禁止执行表达式、脚本和远程模板。
- 本期不展示调用额度配置区。

## 3. 在线调试

```text
通用助手 · 在线调试                 Agent Service · dev  [重置]
输入参数
businessRegionCode [TEST-REGION              ]
userId             [12345                    ]
limit              [10                       ]
[检查输入] [开始]
───────────────────────────────┬────────────────────────
对话                           │ 工具进度
[用户消息输入          ] [发送]│ ✓ search_example 完成
                               │ 最终回复和安全工具结果
```

- 字段由 `/debug/schema` 返回的 JSON Schema 生成。`string` / `number` / `boolean` / `enum` 使用常规控件，`array` / `object` 可用 JSON 编辑器。
- 缺参或类型错误在字段附近显示。检查输入只做 `yshop-agent-service` 本地 Schema 校验，不发模型/MCP 请求。
- 调试和正式 Agent 执行共享同一执行器。
- 页面不展示隐藏 prompt、chain-of-thought、工具凭证、隐藏 MCP 参数或原始 HTTP headers。

## 4. 资源展示

不设置网关资源管理页。MCP 工具名称、说明和安全 Schema 由 `yshop-agent-service` 通过 MCP `tools/list` 动态获取，Admin 只读取过滤隐藏参数后的安全投影。LLM 默认模型及参数不展示。资源不可用或 Redis 不可用时显示 `yshop-agent-service` 返回的状态和原因。
