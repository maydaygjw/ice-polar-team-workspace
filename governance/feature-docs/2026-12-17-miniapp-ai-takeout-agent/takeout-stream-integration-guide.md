# C 端点餐助手流式接口对接文档

本文档面向前端开发人员，说明 C 端智能点餐助手（`agentCode: "takeout_recommendation"`）的 SSE 流式对话接口及同步兼容接口对接方式。

---

## 1. 接口概览

| 项目 | 说明 |
|---|---|
| 流式接口 | `POST /app-api/agent/chat/stream` |
| 同步兼容接口 | `POST /app-api/agent/chat`（返回 `{"code": 0, "data": Result, "msg": ""}`） |
| 响应类型 | `text/event-stream`（Server-Sent Events） |
| 请求超时 | `120s` |
| 跨域支持 | 已支持跨域 |
| 断线续传 | 不支持；断开连接后本次生成会被取消 |

---

## 2. 请求说明

### 2.1 请求头

| Header | 必填 | 说明 |
|---|---|---|
| `Content-Type` | 是 | `application/json` |
| `Accept` | 建议 | `text/event-stream` |
| `tenant-id` | **是** | 租户 ID（整数） |
| `Authorization` | **是** | 当前登录会员凭证，格式：`Bearer <token>` |

### 2.2 请求体

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `agentCode` | `string` | 是 | 智能体编码，点餐助手固定传 `"takeout_recommendation"` |
| `message` | `string` | 是 | 用户本轮输入的文本，不能为空 |
| `input` | `object` | 是 | 业务参数对象，字段如下 |
| `input.businessRegionCode` | `string` | 是 | 当前商圈编码（切换商圈时需清空 `conversationId`） |
| `conversationId` | `string` | 否 | 会话 ID。首轮可不传或传空；后续多轮对话原样回传接口返回的 `conversationId` |
| `requestId` | `string` | 否 | 可选幂等 ID。相同 `requestId` 在会话有效期内重复请求会直接返回上次结果 |

> **说明**：不需要在 `input` 中传入 `userId`，服务端会自动从 `Authorization` 中获取当前登录用户。

**请求示例：**

```json
{
  "agentCode": "takeout_recommendation",
  "message": "下午茶想喝点清爽不腻、25元以内的",
  "input": {
    "businessRegionCode": "BR_TEST_001"
  },
  "conversationId": ""
}
```

---

## 3. SSE 事件与响应结构

流建立成功后，接口会通过 SSE 命名事件（`event:`）推送消息：

| 事件名 | 触发时机 | 说明 |
|---|---|---|
| `tool` | 0 ~ N 次 | 处理进度提示，可用于展示“正在查询商品…”等加载状态 |
| `result` | 1 次（成功终态） | 最终回复文本及结构化商品推荐结果，收到后连接结束 |
| `error` | 0 或 1 次（失败终态） | 流建立后的业务/系统错误，收到后连接结束 |

### 3.1 `tool` 事件（进度提示）

```text
event: tool
data: {"tool":"search_takeout_products","status":"started","message":"正在调用查询商品"}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `tool` | `string` | 当前执行的步骤标识，如 `search_takeout_products`（查商品）、`get_current_user_food_profile`（查饮食偏好） |
| `status` | `string` | `started`（开始）、`completed`（完成）、`failed`（失败） |
| `message` | `string` | 可直接展示给用户的状态文案 |

### 3.2 `result` 事件（最终结果）

```text
event: result
data: {"agentId":1,"conversationId":"9f2a4c8d1e3b4a5687c9d0e1f2a3b4c5","reply":"给您推荐 XX茶饮 的「茉莉冰茶（大杯）」，18元，清爽解腻很适合下午茶。","outputFormat":"STRUCTURED_JSON","structuredData":{"recommendationStatus":"recommended","products":[{"productId":10086,"shopId":203,"shopName":"XX茶饮","productName":"茉莉冰茶（大杯）","image":"https://cdn.example.com/product/10086.jpg","price":18.0,"matchedReason":"清爽解腻、符合25元预算"}]},"finishStatus":"COMPLETED","calledTools":["search_takeout_products"],"latencyMs":2310}
```

**外层字段：**

| 字段 | 类型 | 说明 |
|---|---|---|
| `agentId` | `number` | 智能体 ID |
| `conversationId` | `string` | 本轮会话 ID，前端需保存供下一轮回传 |
| `reply` | `string` | 面向用户的自然语言回复文本 |
| `outputFormat` | `string` | `"STRUCTURED_JSON"`（含结构化数据）或 `"TEXT"`（纯文本） |
| `structuredData` | `object \| null` | 结构化推荐数据，字段见下表 |
| `finishStatus` | `string` | 固定为 `"COMPLETED"` |
| `calledTools` | `string[]` | 本轮调用的工具名列表 |
| `latencyMs` | `number` | 本轮总耗时（毫秒） |

**`structuredData` 字段（点餐助手）：**

| 字段 | 类型 | 说明 |
|---|---|---|
| `recommendationStatus` | `string` | `"recommended"`（已推荐商品）或 `"no_match"`（无匹配商品） |
| `products` | `array` | 推荐商品列表，最多 1 项；无匹配时为空数组 `[]` |
| `products[].productId` | `number` | 商品 ID |
| `products[].shopId` | `number` | 店铺 ID |
| `products[].shopName` | `string` | 店铺名称 |
| `products[].productName` | `string` | 商品名称 |
| `products[].image` | `string` | 商品主图 URL |
| `products[].price` | `number` | 商品单点价格（元） |
| `products[].matchedReason` | `string` | 推荐理由 |

> **前端注意**：引导用户加购或下单时，请使用 `products[0].productId` 和 `shopId` 调用现有商品/购物车接口确认最新价格与可售状态。

---

## 4. 错误处理

### 4.1 流建立前的 HTTP 错误

请求参数缺失、登录态无效等错误会直接返回普通 HTTP 响应（非 SSE），格式为：

```json
{
  "code": "UNAUTHORIZED",
  "msg": "请先登录后再使用智能助手"
}
```

| HTTP 状态码 | 常见 `code` | 前端处理建议 |
|---|---|---|
| `400` | `TENANT_ID_REQUIRED` / 参数校验失败 | 检查请求头 `tenant-id` 与必填参数 |
| `401` | `UNAUTHORIZED` | 引导用户重新登录 |
| `404` | `NOT_FOUND` | 提示智能体配置不存在 |
| `502` | `IDENTITY_RESOLVE_FAILED` / `IDENTITY_RESOLVE_UNAVAILABLE` | 提示服务暂不可用，稍后重试 |

### 4.2 流建立后的 `error` 事件

```text
event: error
data: {"code":"TURN_IN_PROGRESS","message":"当前会话正在生成中，请稍后再试"}
```

| `code` | 说明 | 前端处理建议 |
|---|---|---|
| `REQUIRED_INPUT_MISSING` | 缺少必填业务参数（如 `businessRegionCode`） | 提示用户补全或检查参数 |
| `AGENT_DISABLED` | 当前智能体已停用 | 提示功能暂不可用 |
| `TURN_IN_PROGRESS` | 同一会话正在生成中 | 禁用重复发送按钮，等待上一轮结束 |
| `SESSION_STORE_UNAVAILABLE` | 会话服务暂不可用 | 提示稍后重试 |
| `MODEL_UNAVAILABLE` | 智能助手响应失败或超时 | 提示稍后重试 |
| `OUTPUT_INVALID` | 返回内容格式校验未通过 | 提示稍后重试 |
| `MCP_UNAVAILABLE` | 工具服务暂不可用 | 提示稍后重试 |
| `AGENT_UNAVAILABLE` | 其它异常 | 展示 `message` 并引导重试 |

---

## 5. 多轮对话约定

1. **保存并回传 `conversationId`**：首轮请求不传 `conversationId`，收到 `result` 后将其保存，后续追问（如“换一个”“不要辣”）原样带入。
2. **切换商圈重置会话**：当用户切换 `businessRegionCode` 时，前端应清空 `conversationId`，重新发起会话。
3. **防重复提交**：上一轮 SSE 未收到 `result` 或 `error` 前，建议禁用发送按钮，避免触发 `TURN_IN_PROGRESS`。
4. **会话有效期**：空闲 30 分钟后会话自动过期，最多保留最近 8 轮上下文。

---

## 6. 调用示例

### 6.1 `curl` 示例

```bash
curl -N -X POST "https://<BASE_URL>/app-api/agent/chat/stream" \
  -H "Content-Type: application/json" \
  -H "Accept: text/event-stream" \
  -H "tenant-id: <TENANT_ID>" \
  -H "Authorization: Bearer <MEMBER_TOKEN>" \
  -d '{
    "agentCode": "takeout_recommendation",
    "input": {
      "businessRegionCode": "<BUSINESS_REGION_CODE>"
    },
    "message": "下午茶想喝点清爽解腻不甜的，25元以内",
    "conversationId": ""
  }'
```

### 6.2 TypeScript（`fetch` 流式解析）

```ts
export interface AgentToolProgress {
  tool: string;
  status: 'started' | 'completed' | 'failed';
  message: string;
}

export interface TakeoutProductItem {
  productId: number;
  shopId: number;
  shopName: string;
  productName: string;
  image: string;
  price: number;
  matchedReason: string;
}

export interface TakeoutStructuredData {
  recommendationStatus: 'recommended' | 'no_match';
  products: TakeoutProductItem[];
}

export interface AgentChatResult<T = TakeoutStructuredData> {
  agentId: number;
  conversationId: string;
  reply: string;
  outputFormat: 'TEXT' | 'STRUCTURED_JSON';
  structuredData: T | null;
  finishStatus: string;
  calledTools: string[];
  latencyMs: number;
}

export async function streamTakeoutChat(params: {
  baseUrl: string;
  tenantId: number | string;
  token: string;
  businessRegionCode: string;
  message: string;
  conversationId?: string;
  requestId?: string;
  signal?: AbortSignal;
  onTool?: (event: AgentToolProgress) => void;
  onResult?: (event: AgentChatResult<TakeoutStructuredData>) => void;
  onError?: (event: { code: string; message: string }) => void;
}) {
  const resp = await fetch(`${params.baseUrl}/app-api/agent/chat/stream`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Accept: 'text/event-stream',
      'tenant-id': String(params.tenantId),
      Authorization: `Bearer ${params.token}`,
    },
    signal: params.signal,
    body: JSON.stringify({
      agentCode: 'takeout_recommendation',
      input: {
        businessRegionCode: params.businessRegionCode,
      },
      message: params.message,
      conversationId: params.conversationId || undefined,
      requestId: params.requestId || undefined,
    }),
  });

  if (!resp.ok || !resp.body) {
    throw new Error(`HTTP ${resp.status}: ${await resp.text()}`);
  }

  const reader = resp.body.getReader();
  const decoder = new TextDecoder('utf-8');
  let buffer = '';

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });

    const blocks = buffer.split(/\r?\n\r?\n/);
    buffer = blocks.pop() ?? '';

    for (const block of blocks) {
      let eventName = 'message';
      const dataLines: string[] = [];
      for (const line of block.split(/\r?\n/)) {
        if (line.startsWith('event:')) {
          eventName = line.slice(6).trim();
        } else if (line.startsWith('data:')) {
          dataLines.push(line.slice(5).trim());
        }
      }
      if (dataLines.length === 0) continue;
      const payload = JSON.parse(dataLines.join('\n'));

      if (eventName === 'tool') params.onTool?.(payload);
      else if (eventName === 'result') params.onResult?.(payload);
      else if (eventName === 'error') params.onError?.(payload);
    }
  }
}
```
