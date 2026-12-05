# 第三方支付 OpenAPI 功能契约

## API

### 认证与令牌

| 方法与路径 | 权限 | 请求 | 响应/语义 |
|---|---|---|---|
| `POST /open-api/oauth2/token` | OAuth2 HTTP Basic、`tenant-id` 请求头 | `grant_type=client_credentials`、可选 `scope`（空格分隔） | Bearer token、`expires_in`、最终授予 `scope`；省略 `scope` 时授予客户端登记的全部 scope。只签发客户端身份 token，不返回 refresh token。 |

现有 `POST /admin-api/system/oauth2/token` 保持现状和兼容性。OAuth2 客户端表按标准租户机制隔离；OpenAPI token 入口只接受 `client_credentials`，签发与资源接口请求均须携带当前租户的 `tenant-id`，客户端凭证只在其所属租户上下文内有效。scope 可省略，省略时授予客户端登记的全部 scope；显式请求时必须是登记 scope 的精确子集。不支持通配符。支付和商家转账 API 统一使用 `payment` scope。

### 支付

| 方法与路径 | Scope | 说明 |
|---|---|---|
| `POST /open-api/v1/payments` | `payment` | 按 `payType` 创建微信 JSAPI 或 Adapay 支付单。要求 `Idempotency-Key`。 |
| `GET /open-api/v1/payments/{paymentId}` | `payment` | 查询当前客户端的支付单及退款状态。 |
| `GET /open-api/v1/payments/by-client-order/{clientOrderNo}` | `payment` | 按第三方业务订单号查询。 |
| `POST /open-api/v1/payments/{paymentId}/refund` | `payment` | 申请全额原路退款；要求 `Idempotency-Key`。 |
| `POST /open-api/v1/payments/transfers` | `payment` | 通过当前租户已配置的微信商户向用户发起转账；请求以 `clientOrderNo` 标识第三方业务单号，与支付接口统一。 |

### 支付创建 DTO

请求 JSON：

```json
{
  "payType": "adapay",
  "clientOrderNo": "第三方业务订单号",
  "amount": 12800,
  "currency": "CNY",
  "subject": "订单标题",
  "payerOpenId": "微信用户 OpenID",
  "beforeCouponAmount": 13600,
  "platformSubsidyAmount": 0,
  "totalPostage": 300,
  "payPostage": 300,
  "freightPrice": 200,
  "boxFeePrice": 100,
  "deductionPrice": 0,
  "couponPrice": 1000,
  "boxFeeForPlatform": 50,
  "serviceFee": 200
}
```

- `amount` 是实际支付金额（人民币分）的正整数；只接受 `CNY`。进入现有支付 SDK 前按分精确转换为两位小数，不经过浮点数。下面的订单计费字段仅用于 `adapay`；微信请求传入这些字段时拒绝请求。
- `clientOrderNo` 在同一 OAuth 客户端内唯一。
- `amount` 对应普通订单最终 `payPrice`，单位为人民币分。`deductionPrice`、`couponPrice`、`freightPrice` 等订单金额属性也用人民币分传入，后端无浮点转换地还原为普通计费快照。`discountAmount` 不由调用方单独传入，而按普通订单语义计算为 `couponPrice + deductionPrice`。`beforeCouponAmount` 可选；省略时由 `amount - freightPrice + discountAmount` 推算。后端按普通订单公式校验 `amount = max(beforeCouponAmount - couponPrice - deductionPrice, 0) + freightPrice`。`platformSubsidyAmount` 省略时默认为 `0`。
- 与 `/app-api/order/store-order/create` 的 `AppOrderParam` 一致使用 `deductionPrice`、`payType` 等订单语义；该 app-api 另接收商品、规格、数量、优惠券 ID 等字段并在服务端计算价格。OpenAPI 是支付接口，不创建商城订单，因此不接收购物车字段，也不重复执行商品定价、会员折扣或优惠券核销；调用方传入已计算的金额属性。后端校验金额组成，并复用普通订单的计费模板、属性求值及分配规则。
- 支付请求直接展开普通订单金额属性：`totalPostage`、`payPostage`、`freightPrice`、`boxFeePrice`、`deductionPrice`、`couponPrice`、`boxFeeForPlatform`、`serviceFee` 及 `platformSubsidyAmount`，值均为人民币分的非负整数。`amount` 映射为普通订单属性 `pay_price`；`platformSubsidyAmount` 映射为 `platform_subsidy_amount`。这些属性可省略；服务端只校验和读取所选计费模板实际引用的属性，模板引用了未提供的属性时拒绝创建。`ORDER_ATTRIBUTE` 和 `ORDER_EXPRESSION` 使用普通订单相同的属性白名单、计算及金额分配规则；模板选择、计费项求值和分配不因 OpenAPI 来源改变。
- `payType` 可为 `weixin`（默认）或 `adapay`。两种小程序支付渠道均要求调用方提供 `payerOpenId`：微信 JSAPI 使用当前租户启用配置对应的 AppID，AdaPay `WX_LITE` 使用 AdaPay 配置中的子 AppID 组装 `expend.open_id` / `expend.wx_app_id`；缺少 OpenID 或 AdaPay 子 AppID 时拒绝创建。两种渠道都不接受 `tenantId`、商户密钥、商户号、支付配置 ID 或请求级 notify URL。
- 商圈不要求配置 OpenAPI 默认店铺。所有 AdaPay 支付对象均以 `pay_mode=delay` 创建，与是否配置默认店铺无关。未配置默认店铺时，不计算店铺计费模板；支付成功后以 AdaPay 平台商户（Member `0`）为唯一收款方创建 PaymentConfirm，结算接口返回确认结果。配置了默认店铺时，支付成功后由后续 PaymentConfirm 按该店铺匹配的计费模板执行结算；若店铺没有有效的店铺级 AdaPay 收款人，`CURRENT_MERCHANT` 计费项及剩余金额归入平台（AdaPay Member `0`），模板明确配置的 `PLATFORM` 和固定收款人项保持原规则。已绑定但 AdaPay Member 未就绪的收款人仍拒绝创建。
- JSAPI AppID 从当前租户唯一启用 OpenAPI 的微信小程序/公众号配置中取得；汇付使用当前租户启用的 Adapay H5 配置。请求体不允许选择渠道配置 ID。
- 相同客户端、订单号、幂等键及相同的支付金额、订单金额属性、币种、标题和其他关键字段重试，返回同一支付单；同订单号或幂等键对应的关键内容不一致返回 `409`。旧请求省略新增计费字段时继续按旧字段摘要兼容重试。

创建请求新增 `payType`（`weixin` 或 `adapay`，默认 `weixin`）。创建及查询响应包括 `paymentId`、`clientOrderNo`、`payType`、`amount`、`currency`、`status`、`expireTime`、`appId` 和 `paymentData`。`payType` 复用平台渠道值（支持 `weixin` 与 `adapay`）。顶层 `appId` 始终表示实际调起微信支付的小程序/公众号 AppID：`weixin` 取微信商户配置的 `appid`，`adapay` 取 AdaPay 商户配置的 `subAppId`（即 `expend.wx_app_id`），不返回 AdaPay 控制台应用 `app_id`。`paymentData` 按渠道返回支付网关数据：微信包含 JSAPI 调起字段；汇付返回 AdaPay `WX_LITE` 小程序收银所需参数。微信和 AdaPay 请求均需提供 `payerOpenId`。

### 商家转账 DTO

请求 JSON：

```json
{
  "clientOrderNo": "第三方转账业务单号",
  "userId": 123456,
  "amount": 12800,
  "currency": "CNY",
  "transferRemark": "转账说明"
}
```

- `amount` 是人民币分的正整数，只接受 `CNY`。`userId` 为平台会员 ID，必须属于当前 token 租户且存在指定类型微信 OpenID；`clientOrderNo` 在同一 OAuth2 客户端内唯一。同单重试复用原微信商户单号；已存在业务单号的会员、金额或 OpenID 类型不一致返回 `409`。`clientOrderNo` 同时作为微信 `out_bill_no` 使用，因此遵循 1–32 位字母、数字、下划线或连字符格式。
- API 不接受 OpenID。Pay 模块从当前租户会员记录读取 `routineOpenid`，并确认其对应当前配置的小程序 AppID；会员不存在、跨租户或缺少小程序 OpenID 时拒绝发起。OpenID 不写入 OpenAPI 关联记录或普通日志。
- AppID、商户号、商户密钥、转账场景 ID、场景报备信息及 `notifyUrl` 均由平台读取当前租户微信支付配置，不接受调用方覆盖。商家转账能力、场景报备或转账开关未配置时拒绝发起。
- 响应包括 `clientOrderNo`、`outBillNo`、`transferBillNo`、`amount`、`currency`、`state`、`appId`、`mchId` 和 `packageInfo`。`clientOrderNo` 是第三方业务单号；当前实现中它原样复用为微信 `out_bill_no`，故 `outBillNo` 响应字段与之相同。`packageInfo` 供第三方小程序调用微信用户确认收款能力；接口受理和返回 `packageInfo` 均不表示到账。为支持相同请求幂等重试恢复原响应，`packageInfo` 仅短期保存并在有效期后清理。
- `state` 复用平台商家转账状态：`ACCEPTED`、`PROCESSING`、`WAIT_USER_CONFIRM`、`TRANSFERING`、`SUCCESS`、`FAIL`、`CANCELING`、`CANCELLED`。仅 `SUCCESS` 表示到账成功；失败/撤销终态由 Webhook 通知。
- `GET /open-api/v1/payments/transfers` 提供当前 OAuth client 的本地转账记录分页列表，要求 `payment` scope；按创建时间、记录 ID 倒序，支持 `pageNo`、`pageSize`、精确 `clientOrderNo` 和 `state` 筛选。查询与总数均由 client 数据权限拦截器追加 token 对应的 `client_id` 条件，并显式按 token 租户隔离；缺少 client 身份时拒绝访问。接口返回 `clientOrderNo`、`outBillNo`、`transferBillNo`、`amount`（人民币分）、`currency`（固定 `CNY`）、`state`、`transferRemark`、`failReason`、`createTime`、`updateTime`，不返回 OpenID 或 `packageInfo`。查询使用本地状态，不调用微信查单；状态由回调或平台查单流程更新。
- 本期不提供独立撤销接口；最终状态也可通过下文定义的 Webhook 通知。

### 查询 DTO

支付状态为 `PENDING`、`SUCCESS`、`FAILED`、`CLOSED`；退款状态为 `NOT_REFUNDED`、`PROCESSING`、`SUCCESS`、`FAILED`。支付查询返回平台支付单号、第三方订单号、金额/币种、两组状态、渠道交易单号（支付成功后可用）及创建/支付/退款时间。只有本客户端记录可见；跨客户端访问按 `404` 隐藏存在性。

### 退款 DTO

JSON 请求只接收 `reason`（可选）；退款幂等键通过 `Idempotency-Key` 请求头传入，不接受退款金额。退款金额固定为支付单全额。相同幂等键重试返回已有退款结果；处理中或已成功退款的支付单不重复向支付渠道创建退款。响应区分 `PROCESSING`、`SUCCESS` 或明确拒绝原因。

### Webhook

- 接收地址由管理员在支付配置页面维护；只接受 HTTP/HTTPS，禁止创建支付请求动态覆盖地址。Webhook 以 JSON 明文 POST，不另加签名或加密。
- 事件类型：`payment.succeeded`、`payment.failed`、`payment.closed`、`payment.refunded`、`transfer.succeeded`、`transfer.failed`、`transfer.cancelled`。
- 支付 JSON 载荷含 `eventId`、`eventType`、`payType`、`paymentId`、`clientOrderNo`、`status`、`refundStatus`、`amount`、`currency`、`occurredAt`。所有转账终态共用统一载荷：`eventId`、`eventType`、`clientOrderNo`、`outBillNo`、`transferBillNo`、`state`、`amount`、`currency`、`occurredAt`。`clientOrderNo` 是调用方业务单号，`outBillNo` 是微信商户单号（当前与 `clientOrderNo` 相同）。状态值使用 OpenAPI 稳定枚举；不得在通知载荷中包含 OpenID、`packageInfo` 或商户凭据。终态事件依据已验签微信通知或平台查单状态变更生成，同状态重复通知不重复创建事件。
- 请求头包含 `X-OpenAPI-Event-Id`；接收端使用 `eventId` 去重并在成功处理后返回 2xx。使用明文 HTTP/HTTPS 传输。
- 平台至少一次投递；首次状态变化后立即发送，HTTP 超时为 5 秒，未收到 2xx 时最多投递 8 次，重试间隔依次为 1 分钟、5 分钟、30 分钟、2 小时、6 小时、12 小时和 24 小时。耗尽后记录为失败，可重放同一事件（保持相同 `eventId` 和载荷）。

### 错误语义

| HTTP 状态 | 语义 |
|---|---|
| `400` | 参数格式/金额/币种无效，或请求不支持。 |
| `401` | Bearer token 缺失、无效、过期或撤销。 |
| `403` | 客户端被停用、请求租户与 token 租户不一致、租户支付/转账配置未启用 OpenAPI，或 token 缺少 endpoint 所需 scope。 |
| `404` | 支付单不存在或不属于当前客户端；转账会员不存在或不属于当前租户。 |
| `409` | 外部订单/幂等键与已存在请求内容冲突，或订单状态不允许执行退款/转账。 |
| `429` | 若部署网关配置了客户端/租户限流，由网关返回；本期后端未增加独立限流配额。 |
| `5xx` | 平台或微信支付临时故障；调用方只应以相同幂等键重试。 |

错误响应沿用平台 `CommonResult` 字段格式，需包含稳定错误码和不泄露渠道密钥/配置细节的说明。

## DB

- 在 `merchant_details` 增加 OpenAPI 启用标识和 webhook 地址；按租户及渠道读取支付配置。移除 `system_open_api_client_config`。
- 新增 `pay_open_api_order`：第三方订单与平台支付单关联，包含 `pay_type` 渠道字段；创建幂等键及请求摘要、金额币种、状态、退款幂等键及退款快照。`pay_type` 复用 `pay_out_order_no.pay_type` 值；支持微信 V3 与 Adapay。唯一键 `(tenant_id, client_id, client_order_no)`、`(tenant_id, client_id, create_idempotency_key)` 和 `(tenant_id, payment_id)`。
- `pay_open_api_webhook_event` 使用通用 `resource_type` / `resource_id` 关联 `PAYMENT` 或 `TRANSFER` 资源；唯一事件 ID、事件载荷、尝试次数、状态、下次重试时间和最后错误摘要；`(tenant_id, resource_type, resource_id, event_type)` 唯一约束保证支付或转账的同一状态事件只创建一次。
- OpenAPI 转账关联信息保存在统一用户转账记录中，增加可空的 `client_id`、`client_order_no`、`payment_details_id` 字段关联调用方和当前支付配置；唯一键 `(tenant_id, client_id, client_order_no)`、`(tenant_id, client_id, idempotency_key)`。不存 OpenID；`package_info` 如用于幂等响应恢复，仅短期保存并过期清理。
- `system_oauth2_client` 使用标准租户字段与 MyBatis 租户拦截器隔离；管理页面不需要增加租户选择。租户拦截器在创建客户端时写入当前租户，并在查询、认证时只允许访问当前租户的数据。迁移时将历史全局客户端归入租户 1。
- 复用 `system_oauth2_client.scopes` 保存客户端已授予 scope；管理页面用逗号分隔文本维护，接口按已实现的 scope 校验。
- 迁移放在 `backend/sql/migrations/`；新增 `merchant_details` 字段并删除旧的 `system_open_api_client_config`。保留支付单和 Webhook 事件表。

## 权限与数据范围

- `payment` scope 用于创建、查询支付单、申请全额退款和发起商家转账。scope 不映射到后台菜单权限，由 OAuth2 通用客户端表单的逗号分隔文本维护，不支持通配符。
- token 中的主体类型为 CLIENT，租户 ID 从经多租户过滤器校验的 `tenant-id` 请求头取得并固化；后续请求校验请求头租户与 token 租户一致。
- 支付配置中的 OpenAPI 开关按租户和渠道生效；该租户下持有有效 OAuth2 客户端凭证并获得对应 scope 的调用方均可使用，不另行维护 client 到 tenant/payment config 的绑定关系。
- 新订单、退款、查单均要求同时匹配 token tenant、client ID 与订单关联记录；不得仅凭全局支付 ID 查询。
- 商家转账必须同时匹配 token tenant、client ID 与第三方转账订单关联记录，并校验 `payment` scope。微信最终状态由平台回调或查单确认。
- 停用客户端后立即拒绝支付创建、退款和查询；关闭支付配置的 OpenAPI 开关后拒绝新的支付创建。支付渠道回调及后台对账仍处理已受理单据，Webhook 使用所选支付配置中的地址投递。
- scope 修改不修改后台用户菜单角色。客户端 scope 移除后既有 token 最长在令牌有效期内生效；客户端禁用即时拒绝。

## MQ 与回调

- 微信支付回调继续使用现有 `WxPayMessageHandler` 完成验签/解密，并沿用 `order.pay.notice` 支付结果消息；商家转账终态 `MCHTRANSFER.BILL.FINISHED` 由同一通知入口分流到转账处理器。
- `bizType=open_api` 的记录由 pay 模块 OpenAPI 专用消费组处理；更新状态幂等，不进入 mall 订单履约消费者。
- 支付/退款/转账状态转移与 Webhook outbox 入库保持原子；HTTP 投递由后台任务处理，不在渠道回调线程调用外部系统。Webhook outbox 调度器按资源类型从支付配置解析统一回调地址。
- 超时/网络失败/非 2xx 采用有限退避重试；对同一状态重复回调不重复创建事件。超限后告警并保留可人工安全重放的投递记录。

## 兼容性

- `/admin-api/system/oauth2/token`、既有 OAuth 客户端 scopes、`/app-api` 会员 API 和已有微信支付回调 URL 均保持兼容。
- OpenAPI 新增独立 `/open-api` 前缀；旧治理文档中“开放接口复用 `/app-api`”规则由本功能修订，已有 C 端路径不迁移。
- 新支付记录使用 `bizType=open_api`，不写商城订单表、不触发订单状态机或履约流程。微信查单/退款沿用微信 V3 能力；Adapay 支付及退款终态由已验签的 Adapay 回调更新。OpenAPI 商家转账复用统一用户转账明细和微信 APIv3 能力，用户确认由集成方小程序完成。
- 机器 OpenAPI JSON 快照在实现接口稳定后更新 `governance/CONTRACT/`。

## 未冻结项

- 每客户端/租户的限流额度、支付单有效期，以及微信 API 具体故障码到稳定 OpenAPI 错误码的映射，在实现前由 Architecture Agent 根据部署容量和微信接口行为定值。
