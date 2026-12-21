# Admin 页面 · 系统 → 智能体管理

Admin 只新增静态菜单和页面。页面通过独立 `VITE_AGENT_BASE_URL` 调用 yshop-agent-service，不用业务 API client baseURL，不调用业务后端。

## 1. 菜单和列表

```text
系统
└── 智能体管理  →  /system/agent

智能体管理                                      [+ 新建]
名称或编码 [                 ] 状态 [全部 ▾] [查询]
名称             编码              状态    工具数  更新时间   操作
通用助手         general_assistant 启用    1       ...        编辑 调试 停用
```

新建、查看、编辑、在线调试、启用和停用。无版本列表、版本发布、回滚或 Agent 协作入口。

## 2. 编辑页面

```text
通用助手                                  [保存] [校验] [在线调试]
基本信息 | 输入参数 Schema | 调用额度 | MCP 工具 | 系统提示词

基本信息
显示名称 [通用助手]   Agent Key [general_assistant]
说明     [                                                   ]

参数 Schema
key                  type       required  title         默认控件
businessRegionCode   string       是       商圈编码      文本框
userId               string       是       用户 ID       文本框
limit                integer      否       返回数量      数字框
                                      [添加参数] [编辑原始 JSON Schema]

调用额度   每会话轮数 [12]  历史轮数 [8]
           每轮模型请求 [5] 每轮 MCP 调用 [4]
           空闲过期 [30分钟] 总时长 [45秒] 单工具超时 [4秒]

MCP 工具
[✓] search_example   按 Schema 接收参数并查询示例数据
```

`title` 和 `description` 只作为普通展示文本。Admin 不根据 `userId`、`businessRegionCode` 等 key 替换组件类型，不调用远程选项接口，不检查值是否属于实际业务数据。enum 控件的选项来自 Agent 配置本身的 JSON Schema。

提示词编辑区为纯文本，提供变量插入器，仅列出本轮已声明输入和系统提供的安全变量。禁止执行表达式、脚本和远程模板。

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
                               │ 本轮 1/12 模型 2/5 工具 1/4 2.3s
```

- 字段由 `/debug/schema` 返回的 JSON Schema 生成。string/number/boolean/enum 使用常规控件，array/object 可用 JSON 编辑器。
- 缺参或类型错误在字段附近显示。检查输入只做 Agent Service 本地 Schema 校验，不发模型/MCP 请求。
- 调试会话不调用外部业务身份校验。表单中输入的 `userId` 是测试数据，不代表已认证用户。
- 调试和正式 Agent 执行共享同一轮次与工具限额实现。显示模型请求计数、MCP 调用计数、耗时和结束状态。
- 页面不展示隐藏 prompt、chain-of-thought、工具凭证、隐藏 MCP 参数或原始 HTTP headers。
- 改变输入参数后可继续还是必须重置，由 Agent Service 根据会话 input hash 执行一致性检查。

## 4. 资源展示

不设置网关资源管理页。MCP 工具名称、说明和安全 Schema 由 Agent Service application 配置提供，Admin 只读取安全投影。LLM 默认模型及参数不展示。资源不可用时显示 Agent Service 返回的状态和原因。更改资源需要部署环境配置并重启 Agent Service。
