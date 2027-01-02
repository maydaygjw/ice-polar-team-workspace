# 跨模块接口契约索引

## 店铺经营统计（交易视角）

- 新增动态菜单「店铺经营统计」（挂在「门店中心」下，`path = store-business-stats`，组件 `mall/store/storeBusinessStats/index`，权限 `pay:store-business-stats:query`），不新增数据库表，直接基于本地 `yshop_store_order` 关联 `yshop_pay_receivable_payable_order`、`yshop_pay_receivable_payable_detail`、`yshop_pay_billing_item` 按支付时间 `pay_time` 实时聚合查询。
- 接口前缀 `/admin-api/pay/store-business-stats`，均受 `pay:store-business-stats:query` 保护，并按当前租户及用户可访问店铺范围隔离：
  - `GET /summary-page`：按 `payDateStart`/`payDateEnd`（必填，闭区间且不超过 31 天）、`periodType`（`DAY|WEEK|MONTH`，默认 `DAY`）、可选 `businessRegionId`、`shopIds`、`sortField`（`PAID_ORDER_COUNT|PAID_ORDER_AMOUNT`）、`sortDirection`（`ASC|DESC`）分页返回。返回周期起止日期、店铺与商圈信息、支付订单数/金额、退款订单数/金额、净成交金额、5 项固定计费项（`payPostage`、`freightPrice`、`serviceFee`、`boxFeeForPlatform`、`platformSubsidyAmount`）、应结店铺金额（`merchantReceivableAmount`）与平台应收金额（`platformFeeAmount`）。
  - `GET /detail-page`：按 `shopId` 与 `payDateStart`/`payDateEnd`（闭区间且不超过 31 天）分页返回同一 `pay_time` 过滤口径下的已支付订单明细（含订单号、支付时间、支付方式、实付金额、退款状态、退款金额、应结店铺金额、平台应收金额）。
- 管理后台支持按当前筛选条件分页拉取全部结果并导出 CSV（UTF-8 BOM），明确标注本报表按支付日期统计，不含打款核对。

## 定时任务日志开关与保留天数

- `infra_job` 新增 `log_enabled`（`bit(1)`，默认 `1`）与 `log_retention_days`（`int`，默认 `14`，`0` 表示永不清理）；存量任务统一初始化为 `log_enabled = 1`、`log_retention_days = 14`。
- 管理后台定时任务接口 `GET /admin-api/infra/job/page`、`GET /admin-api/infra/job/get`、`POST /admin-api/infra/job/create`、`PUT /admin-api/infra/job/update` 新增可选字段 `logEnabled`（boolean，缺省 `true`）与 `logRetentionDays`（integer，最小 `0`，缺省 `14`；`0` 表示永不清理）。
- 日志写入优先级：先检查全局系统参数 `infra.job-log.enabled`，仅当为 `true`（忽略大小写）时，再检查当前任务 `infra_job.log_enabled` 是否为 `true`；全局开关关闭时任何任务均不写入 `infra_job_log`。
- `jobLogCleanJob`（`0 0 2 * * ?`）按每个任务自身的 `log_retention_days` 分批物理删除过期日志：`0` 跳过不清理，正数或 `null`（按默认 14 天）删除早于 `N` 天的该任务日志；已不存在/已删除任务的历史残留日志按默认 14 天分批清理。

## 通用智能体管理（已确认方案，待实施）

`backend`「系统」下新增动态菜单 `/system/agent` 并提供管理员鉴权校验接口；Admin 前端直连 `yshop-agent-service`。`yshop-agent-service` 使用独立 MySQL 表（Flyway 管理，当前与 `yshop-server` 同实例、后续可分离）存储配置，Redis 无内存降级，模型使用 LLM 网关默认配置，MCP 通过 Spring AI `streamable-http` 客户端动态 `tools/list` 发现工具并过滤隐藏参数；本期不限制调用额度。动态 Agent 对话统一使用 `POST /admin-api/agents/{id}/chat/stream`；在线调试 Schema 和输入预检仍为独立辅助接口。系统提示词支持按 schema 输入字段名确定性替换 `{variableName}`；C 端变量来自已验证登录 Token 与会话上下文，管理端变量来自 Schema 校验后的输入。若模板显式包含 `{userId}`，该会员 ID 会进入模型提示词；ID 同时由服务端注入隐藏 MCP 参数 `X-Agent-User-Id`，后端工具仍按已验证租户校验会员归属。两端共用同一模板与身份上下文组装逻辑。见[接口契约](feature-docs/2026-12-21-agent-configuration/contract-changes.md)和[技术设计](feature-docs/2026-12-21-agent-configuration/technical-design.md)。不改变既有正式业务 Agent 契约。

Agent 管理 API 的创建、更新和校验请求将配置字段直接放在请求体顶层，不再使用 `definition` 包装字段；详情仍直接返回配置字段。`agent_definition` 将 `system_prompt`、`input_schema`、`output_schema` 分别存储，工具绑定列表保存在 `tools_json`，移除整体 JSON `definition_json`。`outputSchema` 只定义模型结构化输出的 `data`，不支持或承载表单配置。

## 外卖智能 Agent 工具进度流

- C 端继续使用 `yshop-agent-service` 的 `POST /app-api/agent/chat` 和 `/stream` SSE 接口，SSE 事件为 `tool`（工具调用开始/完成/失败及服务端文案）、`result`（既有响应 DTO）和 `error`（流开始后的终止错误）；不传递模型内部推理、工具参数或原始工具响应。管理端专用「商品 -> 智能选餐」页面及 `/admin-api/agent/takeout/chat` 接口已退役，管理端统一通过动态 Agent 管理的 `POST /admin-api/agents/{id}/chat/stream` 使用已配置 Agent。详见[Agent 工具进度流契约](feature-docs/2026-12-17-miniapp-ai-takeout-agent/contract-changes.md#流式接口-post-app-apiagentchatstream)。
- 正式 C 端 Agent 请求不接收用户 ID。`yshop-agent-service` 以 C 端原始 `Authorization`（标准头）和可信 `tenant-id` 调用 `GET /app-api/agent/context/current-member`；后端从已验证的登录上下文中只允许会员类型，并返回 `userId`、`tenantId`。用户凭证不得进入 URL、MCP 参数、日志或模型上下文。后续 MCP 个人工具仍使用 Agent 服务到服务凭证，`X-Agent-User-Id` 由 Agent 服务端从已验证上下文注入。管理端模拟会员身份继续由已校验的目标 `userId` 与租户校验提供。

## 店铺收入报表定时同步的店铺范围

- `StoreShopQueryApi.listShopIds(Collection<Long> shopIds, Collection<String> businessRegionCodes)` 在当前租户内返回有效店铺 ID。两组过滤条件均非空时取交集；仅配置一组时按该组筛选；两组都为空时返回当前租户全部有效店铺。查询不得跨租户。
- 店铺收入报表 Quartz 任务每天 05:00 按本地日期前一天重建所选店铺的日报投影。参数格式与其他租户定时任务一致，为 `租户ID:商圈代码,商圈代码,租户ID:商圈代码`；可用逗号追加同租户的多个商圈或继续配置其他租户。空参数表示对全部租户、全部有效店铺执行；只写租户 ID 和冒号表示处理该租户全部有效店铺。未出现在参数中的租户会跳过。

## 商品分类图片

- 管理后台商品分类创建、更新接口允许 `picUrl` 为空字符串；空字符串表示分类未设置图片，字段仍按字符串传输，不传 `null`。管理后台读取和用户端分类响应也可能返回空字符串，调用方不得将其视为请求校验错误。
- 商品分类图片不是保存分类的必填条件；分类名称、店铺和其他既有校验规则保持不变。

## 活动游戏淘汰赛（2026-12-01）

- 游戏活动模板新增按天/按周/自定义报名周期；自定义模板可不设报名日期，日期在生成期次时填写并固化到期次快照。淘汰赛模板使用阶段规则配置（每阶段机会数和开放时长）与独立奖品方案，最多入围 128 人；报名超额时按同租户同游戏的历史最好成绩筛选。非 2 的幂人数直接从补位首轮开始（如 10 人按 16 进 8 编排，6 人轮空），不再单列资格轮。阶段奖品和冠军奖品在“活动奖品”步骤配置。默认 `LEVEL` 兼容既有活动。详细的赛程、个人赛程接口、挑战结算及管理端对阵查询契约见[活动游戏淘汰赛 Feature Contract](feature-docs/2026-12-01-activity-knockout-tournament/contract-changes.md)。
- `knockoutInviteChanceLimit=0` 表示关闭邀请机会奖励；邀请额外机会沿用 `drawChances/drawChancesUsed`，阶段基础机会独立累计且不计入该上限。阶段晋级奖励与冠军奖品独立配置。
- 淘汰赛对阵资料中展示企业微信联系人同步的微信昵称；缺失时显示“微信用户”，不回退到会员昵称、手机号或外部联系人 ID。

## 活动奖品自助兑奖开关

- 奖品库 `yshop_activity_prize`、期次奖品快照 `yshop_activity_period_prize` 及期次推荐阶梯快照 `yshop_activity_period_referral_tier` 新增 `self_claim_enabled`（默认 `1`，`OFFLINE_CLAIM` 固定为 `0`）。
- 管理端奖品接口 `GET /admin-api/activity/prize/page`、`GET /admin-api/activity/prize/get`、`POST /admin-api/activity/prize/create`、`PUT /admin-api/activity/prize/update` 新增布尔字段 `selfClaimEnabled`（创建/更新缺省为 `true`，`drawRuleType=OFFLINE_CLAIM` 强制归一化为 `false`）；分页查询支持可选筛选参数 `selfClaimEnabled`。
- 期次生成将 `selfClaimEnabled` 快照至期次奖品（含兜底奖）与推荐阶梯；历史期次不受后续奖品修改影响。
- C 端中奖与推荐奖励响应（`AppActivityMyResultRespVO`、`AppActivityWinnerRespVO`、`AppActivityReferralRewardRespVO`）中的 `offlineClaim` 语义为“禁止用户自助兑奖，按线下/客服兑奖展示”，当 `drawRuleType == OFFLINE_CLAIM` 或 `selfClaimEnabled == false` 时为 `true`。
- C 端 `POST /app-api/activity/period/claim` 拒绝 `selfClaimEnabled == false` 的中奖记录和推荐奖励；管理端全部兑奖入口（单条、批量、按期次、核销码、推荐奖励兑换）不受 `selfClaimEnabled` 或 `OFFLINE_CLAIM` 限制，均按冻结规则执行并置为已兑奖。
- H5 端在 `offlineClaim=true` 且未兑奖时不显示兑奖按钮、提示联系企业微信客服；已兑奖（`claimStatus=1`）优先展示已完成兑奖。

## 活动报名记录活动新人筛选

- 管理后台 `GET /admin-api/activity/registration/page` 分页查询新增可选布尔参数 `activityNewcomer`：`true` 仅返回活动新人，`false` 仅返回非活动新人，未传时不筛选。响应字段含义不变；导出接口使用相同查询参数，保持列表与导出筛选一致。

## 活动中奖核销码核销

- 新增 `POST /admin-api/activity/winner/claim-by-code`，复用 `activity:winner:claim` 权限，不新增权限点，不修改数据库 schema（复用 `yshop_activity_winner` 现有 `(tenant_id, redemption_code, deleted)` 唯一索引）。
- 请求体为 `{ "redemptionCode": "..." }`（必填非空，最大长度 32）；服务端去除首尾空白并转大写后，按当前租户加行锁（`FOR UPDATE`）查询未删除中奖记录。
- 错误语义：核销码不存在（含跨租户）、中奖记录无效（`status != 1`）、核销码已兑奖（`claimStatus == 1`）、兑奖处理中（`claimStatus == 2`）或兑奖规则执行失败均返回明确业务错误，不静默成功。
- 校验通过后复用现有中奖兑奖规则执行流程，自动执行奖品兑奖规则并将记录更新为已兑奖（`claimStatus = 1`）及记录 `claimTime`；成功响应返回核销后的 `ActivityWinnerRespVO`。

## 管理端第三方订单退款

- 管理后台可对当前租户内已支付、未退款或上次退款失败的第三方订单发起全额退款；退款理由必填（1–256 字）。退款处理中、已退款、未支付订单不可发起。
- 新增 `POST /admin-api/pay/open-api-order/{id}/refund`，路径参数 `id` 为平台第三方支付订单 ID，请求体为 `{ "reason": "..." }`，响应复用 OpenAPI 支付响应中的 `refundStatus`、`refundTime`。接口由 `pay:open-api-order:refund` 权限保护，订单按当前租户读取并加锁。
- 管理端复用现有 OpenAPI 退款业务处理、幂等、AdaPay/微信退款调用和回调状态更新；此入口只支持全额退款，不接受客户端 ID 参数，也不绕过 AdaPay 分账退款限制。详见 OpenAPI 支付退款实现。

## 第三方订单管理

- 管理后台新增第三方订单管理页，按当前租户分页读取 `pay_open_api_order`；支持按第三方订单号、客户端 ID、支付状态、退款状态、创建时间及支付时间筛选。响应展示第三方订单号、平台支付单号、渠道、金额/币种、商圈/门店快照、支付/退款状态及相关时间，不返回幂等键、请求摘要、支付调起数据或支付配置凭据。接口为 `GET /admin-api/pay/open-api-order/page`，使用 `pay:open-api-order:query` 权限；租户隔离由后端查询显式限定当前租户。

## 第三方支付 OpenAPI 转账

- `POST /open-api/v1/payments/transfers` 请求以 `clientOrderNo` 表示第三方转账业务单号，保持与支付 OpenAPI 一致；响应返回 `clientOrderNo`，微信商户单号作为平台/渠道字段 `outBillNo`。同一租户和客户端内该标识唯一，并继续复用为微信 `out_bill_no`，相同请求重试保持幂等。
- 新增 `GET /open-api/v1/payments/transfers` 分页查询当前 OAuth client 发起的转账记录，要求 `payment` scope。请求支持 `pageNo`（默认 1）、`pageSize`（默认 10，最大 100），以及可选的精确 `clientOrderNo` 和 `state` 筛选；按创建时间、记录 ID 倒序。`clientId` 和租户 ID 从当前 token 获取，不接受调用方传入；仅返回 `client_order_no` 非空的转账记录。查询规则通过 `@DataPermission` 选择 client 数据权限规则，由数据权限 SQL 拦截器向列表与总数查询注入 `client_id` 条件。响应字段为 `clientOrderNo`、`outBillNo`、`transferBillNo`、`amount`（人民币分）、`currency`（`CNY`）、`state`、`transferRemark`、`failReason`、`createTime`、`updateTime`；不返回 OpenID 或 `packageInfo`。接口读取本地记录，不逐条调用微信查单，状态由转账回调及既有查单流程更新。
- 转账终态 Webhook 复用支付 Webhook outbox 和配置地址；事件类型为 `transfer.succeeded`、`transfer.failed`、`transfer.cancelled`。通用转账 JSON 包含 `eventId`、`eventType`、`clientOrderNo`、`outBillNo`、`transferBillNo`、`state`、`amount`（人民币分）、`currency`、`occurredAt`。不含 OpenID、`packageInfo` 或渠道凭据；按 `X-OpenAPI-Event-Id` / `eventId` 去重，投递和重试规则与支付事件一致。
- 微信转账回调及查单状态变更幂等更新统一转账记录；终态变化为 OpenAPI 转账单创建唯一 outbox 事件并投递到当前租户支付配置的 OpenAPI Webhook 地址。详见[第三方支付 OpenAPI 契约](feature-docs/2026-11-02-third-party-payment-openapi/contract-changes.md#商家转账-dto)。

## 分账收款人结算中的平台商户

- OpenAPI 分账收款人接口只要求 OAuth2 client token 具有 `payment` scope，不以 AdaPay 支付配置的 OpenAPI 开关作为接口访问门槛。`sync` 和 `sync-if-necessary` 在确需查询 AdaPay 时仍使用当前 token 租户的 AdaPay 商户配置；`sync-if-necessary` 命中已有本地收款人时不调用 AdaPay。传入 `shopIds` 时不校验用户门店数据权限，但每个店铺仍必须属于 token 所属租户；后台用户同步继续校验其门店数据权限。请求包含 `memberId`、`memberType`，以及本地新建收款人所需的 `recipientType`、`role`、可选 `shopIds`；平台商户 `memberId=0` 使用 `memberType=0`。响应返回本地收款人 ID，新建收款人直接启用。不得接受调用方传入租户 ID 或 AdaPay 凭据。详见[分账收款人 OpenAPI 同步契约](feature-docs/2026-11-15-openapi-profit-recipient-sync/contract-changes.md)。
- `POST /open-api/v1/profit-recipients/sync-if-necessary` 按当前租户和 `memberId` 检查本地收款人；已存在时不调用 AdaPay 或覆盖收款人资料，返回现有 ID，但仍将传入 `shopIds` 绑定至该店铺级收款人；不存在时复用普通同步行为并绑定传入店铺。若此时 AdaPay Member 查询失败（`PROFIT_RECIPIENT_MEMBER_QUERY_FAILED`），记录告警日志并返回 `data=null`（HTTP 200），不中断调用方后续批量同步流程；其他校验错误仍正常抛出。接口要求 `payment` scope。详见[分账收款人 OpenAPI 同步契约](feature-docs/2026-11-15-openapi-profit-recipient-sync/contract-changes.md)。
- 第三方可通过 `GET /open-api/v1/profit-recipients/by-member/{memberId}` 按 AdaPay Member ID 查询当前租户本地收款人，要求 `payment` scope。只返回本地收款人 ID、Member ID/类型、收款人级别/角色/名称、启用状态、结算账户绑定状态、企业审核状态及当前店铺 ID，不返回身份证、银行卡等敏感资料；本地记录不存在时按收款人不存在错误返回。详见[分账收款人 OpenAPI 同步契约](feature-docs/2026-11-15-openapi-profit-recipient-sync/contract-changes.md)。
- `sync` 与 `sync-if-necessary` 请求中传入 `shopIds` 时，新收款人设为对应店铺主收款人。若店铺原有不同的主收款人，则在同一原子操作中将原收款人转入该店铺“其他店铺收款人”（标记默认保留，原关系不存在时标记为 `VALID`），再更新主收款人；若新收款人已在其他收款人列表中则移除该重复项。此操作不改变店铺分账启用状态，适用于已启用店铺；当前主收款人未变化时不重复转移。

- 收款人结算任务目标按收款人、Member ID 和结算账户区分；同一目标绑定多个店铺时只向 AdaPay 查询一次。详见[分账收款人结算契约](feature-docs/2026-08-21-profit-recipient-settlement/contract-changes.md#任务收款人结果表)。
- 汇总响应为店铺级收款人增加 `shopNames`，返回其当前绑定的全部可访问店铺名称；`shopName` 仍是汇总行对应的历史店铺快照。非店铺级主体的 `shopNames` 为空。详见[分账收款人结算契约](feature-docs/2026-08-21-profit-recipient-settlement/contract-changes.md#汇总查询)。
- 店铺筛选除匹配结算快照中的店铺外，也匹配当前绑定到所选店铺的店铺级收款人；同一收款人/结算账户的采集流水只保存一份代表绑定快照，因此通过绑定关系命中时仍显示该快照店铺，不重复计入结算金额。结果继续受当前用户可访问店铺范围限制。
- 分账收款人结算汇总响应增加 `memberIdLast4`，取本地结算明细快照中 MemberId 的后四位；管理后台在收款人名称下展示为 `****后四位`，接口不返回完整 MemberId。详见[分账收款人结算契约](feature-docs/2026-08-21-profit-recipient-settlement/contract-changes.md#汇总查询)。
- 分账收款人结算汇总/明细查询新增 `MERCHANT` Tab，展示当前租户 AdaPay 商户自身的结算流水；只接受日期范围和汇总方式筛选，查询通过 `SettleAccount.detail` 固定传 `member_id=0`，不传 `settle_account_id`。
- 每日采集和手工单日重拉除当前/历史分账收款人外，均增加一个商户自身采集目标。其本地快照使用 `recipient_type=3`、`recipient_id=0`、名称「平台商户」，不关联角色、店铺或绑定关系；与收款人及租户数据隔离。
- 每日自动采集遇到未配置 AdaPay 支付渠道的租户时直接跳过，不创建失败采集任务；手工重拉仍记录配置缺失失败状态。
- 手工重拉分账收款人结算记录允许目标日期为今天或历史日期，拒绝未来日期；管理后台日期范围的开始、结束日期均可选今天。
- 已完成的历史采集任务不会自动回填该主体；需对目标日期手动重拉。详细字段和筛选规则见[分账收款人结算契约](feature-docs/2026-08-21-profit-recipient-settlement/contract-changes.md)。

## 分账结算记录预计打款日期

- 分账结算记录列表及详情响应增加只读 `estimatedPaymentDate`，由成功分账记录的 `sharingTime` 按当前结算策略推算，不新增数据库字段。
- 当前策略为 T+1：从 `sharingTime` 的上海本地日期推一天，若预计日为休息日则顺延至工作日。工作日判断按中国调休日历，包含节假日休息日和调休补班日。
- 日期推算由策略接口实现，结算模式通过配置选择；D+1 策略按下一个自然日计算，后续可切换配置。无 `sharingTime` 时响应 `null`。
- 中国工作日日历存储在全局参考表 `yshop_pay_settlement_calendar_day`，已初始化 2025—2027 年放假和补班日期；新年度安排发布后通过数据库迁移补充。
- 详见[分账结算记录预计打款日期契约](feature-docs/2026-07-13-adapay-profit-sharing/contract-changes.md#预计打款日期)。

## 店铺收入报表日期与打款金额核对

- 店铺收入报表在「交易订单金额」与「交易订单收入」之间展示最多 10 个动态计费项列。计费项使用 `yshop_pay_billing_item.slot_no` 配置 1–10 的展示位置；空值表示不展示，同一租户槽位唯一。汇总行新增 `billingItemAmounts`，按计费项 ID、名称快照和槽位返回金额；金额按应收应付明细 `theoretical_amount` 汇总，归属应收应付订单对应的成功分账日期及店铺，周/月视图按周期累加。历史项目名称优先使用明细 `item_name_snapshot`。后台计费项编辑可设置槽位，收入报表按槽位顺序显示动态列。详见[店铺收入报表动态计费项列契约](feature-docs/2026-11-12-store-income-billing-columns/contract-changes.md)。

- 店铺收入明细分页响应新增 `billingItemAmounts`，按订单返回该订单关联的应收应付明细理论金额，元素包含 `billingItemId`、`itemName`、`slotNo`、`amount`；后台按当前租户已配置的计费项槽位展示金额列。结算时间格式化显示到秒，明细表不展示分账状态列。

- 店铺收入报表汇总按日期、店铺、收款人返回多行；本地同步只纳入店铺主收款人及有效对账收款人的结算明细，无效对账关系不纳入。同一收款人、Member ID 和结算账户绑定多家店铺时，完整净到账金额展示在每家当前有效绑定店铺并标注「(共享)」；该金额跨店重复展示、不按店铺拆分，且不参与单店金额核对。店铺级订单及预测指标只放在主收款人行；核对只比较非共享实际到账总额。收款人 MemberId 与银行卡仅返回后四位。详见[店铺收入报表契约](feature-docs/2026-11-09-store-income-report-sync/contract-changes.md#汇总分页)。
- 店铺收入报表汇总响应新增 `nonWorkingDayLabel`：按中国结算日历标记非工作日，法定节假日返回假期名称，普通周末返回「周末」，调休补班日及普通工作日返回 `null`。该字段仅用于展示，不改变各指标日期归属。
- 管理后台新增打款金额核对列，逐日比较 `estimatedPaymentIncome` 与 `storePaymentAmount` 的分值；`storePaymentAmount` 不计入多店共享到账，避免共享金额造成重复核对。相等显示一致图标，不等显示不一致图标。两项均为 0 时按相等处理。
- 报表日报投影持久化 `payment_amount_match_status`，每次同步重算：共享打款大于 0 且非共享到账为 0 时为 `UNAVAILABLE`，否则按预测打款收入与非共享到账分值相等判断 `MATCHED` / `MISMATCH`。分页接口返回此状态并支持同名状态筛选；周/月筛选基于聚合后的金额重新判定，状态不直接累加。
- 汇总分页支持 `periodType=DAY|WEEK|MONTH`，默认 `DAY`；周按完整自然周（周一至周日）、月按完整自然月聚合。周/月视图日期筛选两端包含，命中的首尾周期均扩展为完整周期后查询，不因店铺个别日期无数据而截短周期；`settlementDate` 和 `periodEndDate` 分别返回周期首日和末日。
- 明细分页继续兼容单日 `settlementDate`；周/月汇总行可传 `settlementDateStart` 和 `settlementDateEnd` 查询周期内明细。
- 管理后台新增综合费率列，按聚合后的 `incomeAmount / orderAmount` 计算；订单金额为 0 时显示 `—`。费率不新增接口字段。
- 详见[店铺收入报表契约](feature-docs/2026-11-09-store-income-report-sync/contract-changes.md#汇总分页)。
- 汇总分页新增可选 `shopIds` 多店铺筛选，传入时只返回所选店铺；该条件与当前用户可访问店铺范围取交集。省略或传空集合表示不按所选店铺过滤，原 `shopId` 单店参数继续兼容。
- 汇总分页新增可选 `businessRegionId` 商圈筛选，按当前租户下该启用商圈所属有效店铺过滤汇总及动态计费项金额；同时传入 `shopIds` 时取交集，与当前用户可访问店铺范围取交集。商圈不存在、未启用、不属于当前租户或无有效店铺（或交集为空）时返回空分页。汇总响应新增 `businessRegionId`、`businessRegionName`，供管理后台列表与导出展示。
- 汇总分页新增可选 `showNonWorkingDay`（默认 `true`）；为 `false` 时后端在汇总、分页和总数计算前排除中国结算日历标记为非工作日的日期，适用于 DAY/WEEK/MONTH 周期中的底层日期。
- 汇总分页新增可选 `sortField` 与 `sortDirection`：`sortField` 仅支持 `SETTLEMENT_ORDER_COUNT`（交易订单数）和 `ORDER_AMOUNT`（交易订单金额），`sortDirection` 支持 `ASC`/`DESC`，默认降序。排序在聚合结果分页前由服务端执行；未传 `sortField` 时沿用原日期、店铺和收款人顺序。
- 店铺收入报表新增异步批量同步任务接口（复用 `pay:profit-sharing-income:query` 权限及 `yshop_pay_receivable_payable_generation_task` 任务表，`task_type=SYNC_PROFIT_SHARING_INCOME`，不新增数据库表）：
  - `POST /admin-api/pay/profit-sharing-income/sync-tasks`：接收 `{ "settlementDateStart": "YYYY-MM-DD", "settlementDateEnd": "YYYY-MM-DD", "businessRegionId": 1, "shopIds": [1, ...] }`，快速返回任务 ID。日期起止必填且跨度不超过 90 天；`shopIds` 可选，非空时去重后最多 10 家且优先于 `businessRegionId`；未传 `shopIds` 且传了 `businessRegionId` 时同步该启用商圈下全部有效店铺；两者均未传时同步当前租户全部有效店铺。均与当前用户可访问店铺范围取交集。
  - `GET /admin-api/pay/profit-sharing-income/sync-tasks/{id}`：仅允许创建任务的当前租户/用户读取，返回与应收应付批量任务相同的进度响应（`id`、`taskType`、`payDate`、`payDateStart`、`payDateEnd`、`status`、`totalCount`、`processedCount`、`successCount`、`skippedCount`、`failedCount`、`progressPercent`、`errorSummary`、`finishTime`）。
  - `POST /admin-api/pay/profit-sharing-income/sync-tasks/{id}/cancel`：仅允许创建任务的当前租户/用户中断任务；在当前店铺重建完成后生效，已完成店铺保留结果。
  - 原单店 `POST /admin-api/pay/profit-sharing-income/sync` 保留兼容行内“同步”按钮。

## AdaPay 对账单管理

- 管理后台新增“对账单管理”页面，按当前租户、按账单日期手动下载 AdaPay 标准账单 ZIP；不提供自动下载，也不执行订单或分账业务对账。
- 每次下载形成独立 ZIP 版本并保存到主 OSS；`Charge`、`PaymentConfirm`、`Div` 三个 CSV 不单独归档，只从 ZIP 解析后写入三张原始明细节表。
- 同一租户同一天只允许一个下载任务。成功重拉时在同一事务中物理删除旧明细并写入新明细；任一步失败保留旧明细和上次成功 ZIP 版本。日期状态由 `GET /admin-api/pay/adapay-bill/calendar` 返回，优先级为 `RUNNING > SUCCEEDED > FAILED > NONE`。
- 明细按最新成功版本分页展示解析字段，并在 `extraFields` 返回未知尾部列；Div 明细支持 `memberId` 对“分账用户”字段精确筛选。
- Div 明细分页响应之外提供同筛选条件的分账金额汇总，按当前日期、店铺、商户支付 ID 和 MemberId 查询所有匹配行（不受分页影响）；管理后台在右上角展示该总额，筛选项合并为一行。
- PaymentConfirm 增加应收应付批量匹配：按账单日期、最多 100 家店铺范围，以 Confirm `paymentId` 关联当前租户应收应付的 `payment_id`；应收应付 `payment_id` 来自商城订单 `transaction_id`，生成时保存并回填历史值。结果持久化为 `MATCHED`（成功）或 `MISSING`（缺失），空值表示未匹配。分页支持按此状态筛选；重新拉取账单后新明细均为未匹配。
- Div 增加应收应付批量匹配：按账单日期、最多 100 家店铺范围，以 Div `paymentId`（CSV“支付对象id”）关联当前租户应收应付的 `payment_id`。结果持久化为 `MATCHED`（成功）或 `MISSING`（缺失），空值表示未匹配；分页支持按此状态筛选。重新拉取账单后新明细均为未匹配。该匹配仅核对支付 ID 是否存在，不改写账单或应收应付数据。
- 新增权限 `pay:adapay-bill:query` 和 `pay:adapay-bill:download`；所有接口按当前租户隔离。详见 [AdaPay 对账单管理契约](feature-docs/2026-11-11-adapay-bill-management/contract-changes.md)。

## 后台订单详情费用字段

- `/admin-api/order/store-order/get` 与 `/admin-api/order/store-order/getInfo` 响应包含 `platformSubsidyAmount`（平台补贴金额），并新增 `boxFeeForPlatform`（平台餐盒费抽成）和 `serviceFee`（订单服务费）；后两个字段暂不由业务流程赋值，数据库默认 `0.00`。原 `boxFeePrice` 仍表示餐盒费。详见[后台订单详情费用字段契约](feature-docs/2026-11-07-order-detail-fee-fields/contract-changes.md)。

## 订单应收应付可计算金额

- 商城订单可计算金额 = 券前金额 - 优惠金额；平台补贴作为订单计费属性参与明细分配，但不增加整单可分配上限。应收应付生成时平台主体最低分配 0.20 元，优先从商家剩余补足；商家剩余不足时按模板逆序扣减其他非平台计费项，整单可计算金额不足 0.20 元时平台取得整单金额，且总分配不超过可计算金额。详见[订单计费模板与应收应付契约](feature-docs/2026-08-14-order-billing-template/contract-changes.md)。
- 订单计费快照中的 `transactionId` 取自订单表 `transaction_id`；生成应收应付时将其保存到 `yshop_pay_receivable_payable_order.payment_id`，供 AdaPay PaymentConfirm 匹配。
- 计费模板明细收款类型支持 `CURRENT_MERCHANT`（当前商家）、`FIXED`（指定分账收款人）和 `PLATFORM`（AdaPay 平台）。`PLATFORM` 仅作收款目标标记，不关联分账收款人记录；模板及应收应付明细的 `recipientId` 为空，执行 AdaPay 分账时直接使用 `memberId=0`。

## 外卖订单应收应付状态与手工生成

- `GET /admin-api/order/store-order/page` 每条订单响应增加 `receivablePayableGenerated`：直接读取订单表冗余标记；仅 `SUCCESS` / `SUCCESS_WITH_DIFFERENCE` 应收应付记录置为 `true`，无记录或 `FAILED` 置为 `false`。列表不得为该字段联查应收应付表。
- `POST /admin-api/order/store-order/generate-receivable-payable?id={storeOrderId}` 使用 `order:store-order:update` 权限。仅当前租户下已支付、未退款、`TAKEOUT` 或 `SITE` 类型且订单状态为 `2`（待评价）或 `3`（已完成）的未生成订单可触发；若已有成功应收应付则不重算。失败记录允许按现有幂等计费逻辑重试，响应 `true` 表示本次生成成功，`false` 表示不符合条件、已生成或生成未成功。
- `POST /admin-api/order/store-order/generate-receivable-payable/batch` 使用 `order:store-order:update` 权限，请求体为 `{ "ids": [storeOrderId, ...] }`，最大 100 个 ID。服务端逐单复用单笔生成校验和幂等逻辑，仅处理当前租户下已支付、未退款、`TAKEOUT` 或 `SITE` 类型、状态为 `2/3` 且尚未成功生成的订单；重复、越权、不符合条件或生成失败的订单均不生成。响应包含 `totalCount`、`successCount` 和逐 ID 结果（`generated` 布尔值），允许部分成功。
- 管理端外卖订单列表展示应收应付生成状态；只有状态 `2/3` 且尚未成功生成的订单，在“更多”菜单显示“生成应收应付”。
- 订单模块内部 `OrderApi` 按租户和订单号更新该冗余标记；pay 计费成功时置为 `true`，失败时置为 `false`。数据库迁移为订单表新增默认 `false` 的字段，并按租户/订单号回填历史成功记录。

## 订单计费项表达式

- 计费项 `billingType` 支持 `ORDER_PERCENTAGE`（订单比例）、`ORDER_ATTRIBUTE`（单一订单金额属性）和 `ORDER_EXPRESSION`（订单属性表达式）。表达式保存在计费项 `orderExpression` 字段，仅允许受控订单金额属性、十进制数字、括号及 `+ - * /` 运算符；属性名为标识符（如 `pay_postage`），不支持函数或任意代码。运算遵循常规优先级和括号，除零或属性值为空时计费失败。表达式结果作为该明细的理论金额，并按两位小数四舍五入；既有订单结算快照不回算。
- OpenAPI AdaPay 支付创建直接接收普通订单金额属性（如 `deductionPrice`、`boxFeeForPlatform`、`serviceFee`、`payPostage`、`freightPrice`），金额以人民币分传入；`discountAmount` 按普通订单语义由优惠券金额和抵扣金额计算。模板实际引用的属性按普通订单相同白名单求值，并复用同一模板选择及金额分配规则。详见[第三方支付 OpenAPI 契约](feature-docs/2026-11-02-third-party-payment-openapi/contract-changes.md#支付创建-dto)。

## 外卖与家政服务订单按日生成应收应付

- 支付模块通过现有独立 Quartz 任务每日扫描前一自然日的外卖及家政服务订单，按现有计费幂等规则生成应收应付；仅处理已支付、商城订单状态为待评价/已完成且退款正常或已驳回的订单。失败记录可重试，已成功记录跳过。
- 定时任务参数按 `租户ID:商圈代码,商圈代码,租户ID:商圈代码` 填写；每个租户前缀后的商圈代码归属于该租户，直到下一个租户前缀。示例 `158:NT005,XTRJ001,156:NT005` 表示租户 158 扫描两个商圈、租户 156 扫描一个商圈。空参数扫描所有租户的全部商圈；租户前缀后不填代码时扫描该租户全部商圈。未列出的租户跳过。
- 外卖和家政服务候选都按共享商城订单 `get_time` 筛选前一自然日的本地时间区间。该口径不读取 Site 扩展表的 `site_start_time`，也不等同于 `pay_time` 或通用更新时间。
- 通用 `OrderApi.listReceivablePayableOrderIds` 按显式 `StoreOrderTypeEnum` 列表游标查询共享商城订单；每日任务一次传入 `TAKEOUT` 与 `SITE`，共用相同的日期、租户、支付/退款/订单状态、系统删除、逻辑删除及可选商圈筛选。商城订单模块不需要访问 Site Mapper 或表。
- `BillingOrderDataDTO` 返回共享订单 `StoreOrderTypeEnum`，未知存储值映射为 `UNKNOWN`。该枚举只描述订单类型；Pay 模块拥有应收应付支持集合并只为 `TAKEOUT`、`SITE` 计算。商城订单模块的候选筛选不承载应收应付类型规则。
- Pay 的 `calculate` 与 `recalculate` 都校验共享订单已支付且类型属于 `TAKEOUT`/`SITE`；其他类型不生成、不重算应收应付。管理端重算接口返回 Pay 的实际重算结果。
- 支付模块按统一的共享商城订单主键游标执行幂等生成；成功/处理中记录跳过，失败记录重试。候选查询由 OrderApi 按当前租户执行。
- 现有 Quartz handler 标识保持不变以兼容已注册任务；任务显示名称/参数仍由生产运维配置管理。代码变更不会自动扩大任何租户的 `handler_param` 范围。
- Flyway 注册 `takeoutReceivablePayableDailyJob`，默认每日 03:10 执行；租户及商圈范围通过 `handler_param` 配置。

## 家政服务订单手动生成应收应付

- 管理端单笔和批量入口沿用共享已支付、商城订单状态 `2/3`、未退款和未系统删除校验并委托 Pay 计算；Pay 仅为 `site` 与 `takeout` 类型生成，其它类型安全跳过。
- 按支付时间和店铺批量生成/重算接口继续使用 `pay_time` 口径，不随每日家政服务日期口径变更。
- 家政服务订单应收应付金额继续使用共享商城订单计费快照及店铺计费模板，不从 Site 扩展订单表推算金额。

## 按日期和店铺批量生成或重新生成应收应付

- 应收应付管理页提供独立的批量生成入口，按支付日期范围（起止日期闭区间，最大跨度 90 天；兼容单日 `payDate`）及 1–1000 个店铺筛选本地订单；仅处理当前租户下已支付、未退款或退款已拒绝、状态为待评价/已完成的订单。默认仅处理订单表 `receivable_payable_generated=false` 的订单；勾选“重新生成”时也纳入已生成订单，并按当前计费模板重算，即使已有分账/结算明细也更新应收应付计算结果。重算保留已有分账及外部结算事实，不自动发起第二次结算；已有结算明细的记录禁止再次发起结算。对账将重算后的应收主体与保留的实际分账明细比较。
- `POST /admin-api/pay/receivable-payable/generation-tasks` 使用 `pay:receivable-payable:generate` 权限，接收 `{ "payDateStart": "YYYY-MM-DD", "payDateEnd": "YYYY-MM-DD", "shopIds": [1, ...], "regenerate": false }`（或兼容单日 `{ "payDate": "YYYY-MM-DD", ... }`）并快速返回任务 ID。省略 `regenerate` 等同 `false`。生成在后台逐单执行，任务进度持久化；`GET /admin-api/pay/receivable-payable/generation-tasks/{id}` 仅允许创建任务的当前租户/用户读取，返回状态、起止日期（`payDate`、`payDateStart`、`payDateEnd`）、总数、已处理数、成功数、跳过数、失败数及进度百分比。`POST /admin-api/pay/receivable-payable/generation-tasks/{id}/cancel` 使用相同权限，只能中断当前用户在当前租户创建的任务。任务终态还包括 `CANCELLED`；收到中断请求后，在当前订单处理完成时停止，已完成订单保留结果，未处理订单不再执行。
- 一个租户同一时刻最多运行一个此类任务。任务按订单主键游标扫描和现有计费幂等逻辑执行，单笔失败不阻断后续订单。管理端轮询进度，任务运行期间冻结生成表单和页面操作并展示进度；页面刷新后可继续查询该用户未完成的任务。
- `OrderApi` 的候选订单查询增加是否包含已生成订单的参数；仍由订单模块负责租户隔离和订单筛选，Pay 模块不直接访问订单表。
- 详见[按日期和店铺批量生成应收应付契约](feature-docs/2026-11-10-batch-receivable-payable-generation/contract-changes.md)。

## 订单结算状态远端同步

- 订单结算管理页为 AdaPay 订单提供“同步分账状态”操作；后端按当前租户调用 AdaPay 查询支付确认对象。已有本地分账记录时，读取相关支付确认并同步远端状态、手续费；远端返回完整 `div_members` 时，在单一事务内以远端明细替换本地明细，本地分账主记录及支付级记录保留。拼单中已回退到本地 Revenue 的支付级明细保留，其余支付级明细按各自 AdaPay 确认重建。远端明细缺失时只更新状态和手续费，保留已有明细；查询失败或无有效确认时不改写本地记录。若尚无本地分账记录，则按订单支付流水号查询并导入查询结果。
- 同步只查询远端既有支付确认，不创建或重试分账，响应为页面结算状态（0 未结算、1 待分账、2 分账中、3 已结算、4 分账失败）；确认列表为空时返回 0。远端 Member ID 为 `0` 时分账角色记为“平台”，不据此匹配平台级收款人；其他 Member ID 可按租户和 Member ID 匹配启用的平台级收款人，或按该订单店铺的有效绑定历史匹配店铺级收款人。候选收款人不唯一时不猜测归属。同步读取 AdaPay `div_members[].fee_flag` 更新本地明细 `feeFlag`，并读取支付确认的 `fee_amt` 保存手续费金额；详情将手续费金额显示在承担手续费的明细行。未查询到金额时响应 `null`。非 AdaPay 订单不适用。详见[订单结算管理契约](feature-docs/2026-07-13-order-settlement-management/contract-changes.md)。
- 管理后台可提交支付日期（兼容单日 `payDate` 或 `payDateStart`~`payDateEnd`，范围不超过 90 天）、可选商圈（`businessRegionId`）、可选店铺（`shopIds`，最多 1000 家）和可选 `onlyNonTerminal`（默认 `false`），创建异步分账状态同步任务。指定店铺时优先按所选店铺；未选店铺但选了商圈时按该商圈全部店铺；都不选时处理当前租户全部店铺。`onlyNonTerminal=true` 时任务类型为 `SYNC_SETTLEMENT_STATUS_NON_TERMINAL`，跳过本地最新分账状态已为终态（已结算成功/已回退）的订单并计入 `skippedCount`，仅同步无记录或非终态订单；否则任务类型为 `SYNC_SETTLEMENT_STATUS`。查询与中断接口兼容两种同步任务类型。任务复用应收应付生成任务表并通过 `task_type` 区分，按批并发复用 AdaPay 状态同步规则并按批持久化进度，页面轮询且刷新后恢复。`POST /admin-api/pay/receivable-payable/sync-settlement-status/tasks/{id}/cancel` 使用 `order:settlement:query` 权限，只能中断当前用户在当前租户创建的任务；中断请求在当前批次同步完成后生效，已完成同步结果保留。订单模块提供通用的订单支付信息单条及批量查询 API；Pay 模块用批量信息筛选 AdaPay 已支付且退款正常的自动结算候选。订单生成和状态同步使用通用的按支付日期（或日期范围）、店铺、支付方式、退款状态及主键游标查询已支付订单的 `OrderApi`；Pay 模块传入 AdaPay 支付方式及可选退款状态。结算状态同步只选取退款正常或已驳回（`refund_status` 0、3）的订单，排除退款中或已退款订单；订单模块不提供结算专用查询，Pay 模块不直接访问订单表。详见[订单结算管理契约](feature-docs/2026-07-13-order-settlement-management/contract-changes.md)。
- `GET /order/store-order/settlement-page` 响应增加 `estimatedPaymentDate`（`date | null`），仅对已成功分账且有 `sharingTime` 的订单，按当前 AdaPay 结算策略推算；详见[订单结算管理契约](feature-docs/2026-07-13-order-settlement-management/contract-changes.md)。

## 订单结算管理商圈筛选

- `GET /admin-api/order/store-order/settlement-page` 新增可选 `businessRegionId`（商圈 ID）查询参数，按应收应付记录保存的商圈快照筛选结算记录；原 `shopId` 店铺筛选继续有效，同时传入时结果需同时满足两个条件。租户隔离以结算记录的租户 ID 为准。
- 管理后台订单结算管理页提供商圈下拉筛选；选择商圈后查询分页接口，清空商圈则恢复全部商圈范围。
- 详细契约见[订单结算管理商圈筛选契约](feature-docs/2026-11-09-order-settlement-business-region/contract-changes.md)。

## 订单结算管理分账日期筛选

- `GET /admin-api/order/store-order/settlement-page` 新增可选 `sharingTimeStart`、`sharingTimeEnd` 查询参数，格式为 `YYYY-MM-DD HH:mm:ss`，按订单关联的最新本地分账记录的实际分账时间筛选；起止时间均包含，未分账记录不因该条件命中。
- 管理后台订单结算管理页提供“分账日期”范围筛选；日期范围默认覆盖所选日期的 `00:00:00` 至 `23:59:59`，与支付时间及其他查询条件同时生效。

## 应收应付订单级结算对账

- 店铺设置增加 `localSettlementEnabled`（是否本地结算，默认关闭），保存于 `yshop_store_shop`；生成应收应付时将该值快照冗余到 `yshop_pay_receivable_payable_order`，创建本地结算记录时再复制到 `yshop_adapay_profit_sharing_order`。历史快照按店铺标志回填。应收应付列表使用记录快照；关闭时禁止单笔、批量及自动本地结算，后台结算按钮置灰并提示订单不适用本地结算，结算状态通过同步结算数据流程更新。服务端结算入口校验应收应付快照，店铺配置变更不改写已有记录的结算适用性。
- `GET /admin-api/pay/receivable-payable/page` 支持可选筛选参数 `businessRegionId`（商圈 ID）和 `shopIds`（店铺 ID 列表）；商圈 ID 作为快照冗余保存在应收应付主记录中，订单计费和 OpenAPI 计费保存对应店铺的商圈 ID，历史记录由迁移回填。商圈与店铺筛选均直接匹配应收应付主记录字段，分页列表和总数使用相同条件。管理后台使用 `ShopTagSelect` 多选店铺进行筛选。
- 应收应付列表记录增加 `reconciliation_status`：`MATCHED`（一致）、`DIFFERENT`（有差异）、`PENDING`（结算未完成或缺少可比较明细）、`NOT_APPLICABLE`（已回退等不适用场景）。仅使用本地应收应付主体快照与本地分账结算记录比较，不在读取列表或明细时请求 AdaPay。店铺收入类应收主体（`subject_type=MERCHANT`）与实际店铺角色分账（`role=SHOP`）按订单店铺收入总额比较，不以应收快照中的店铺收款人 `recipientId` 作为匹配键；该快照仍保留其原分账收款人含义。平台及其他收款主体继续按收款人 ID 独立比较。
- `GET /admin-api/pay/receivable-payable/page` 列表响应增加 `sharing_time`，取该应收应付记录关联的最新本地分账记录的实际分账时间；无分账记录或尚未分账时为 `null`。管理后台应收应付列表以“分账时间”列展示，时间格式为 `YYYY-MM-DD HH:mm:ss`。
- 应收应付明细接口增加 `settlement_items`，仅在结算成功时从本地分账订单明细读取结算主体、角色、收款人、Member ID（脱敏）和金额；`parties` 也返回收款人 Member ID（脱敏）。两张表分别展示本地应收主体汇总与实际分账明细；分账明细优先按 `receivable_payable_party_id` 归属当前应收订单，再按本地收款人 ID 保留收款人级明细，防止拼单支付把其他订单的分账记录并入当前对账。店铺绑定收款人的实际分账仍逐收款人显示；仅用于店铺收入对账时，将该订单 `role=SHOP` 的实际金额合计与 `subject_type=MERCHANT` 的应收金额比较。应收上的收款人 ID 不用于决定店铺收入归属；平台及配送、固定/其他主体等仍按各自收款人 ID 独立比较。Member ID 只用于展示，不以脱敏值作为匹配键。
- 分页查询新增可选 `sharingTimeStart`、`sharingTimeEnd`（`YYYY-MM-DD`）日期参数，按关联的最新本地分账记录 `sharing_time` 筛选；起止日期均包含，无分账时间的记录不匹配日期筛选。分页结果与总数使用相同条件。管理后台店铺下拉支持输入搜索，分账日期使用日期范围筛选。
- 分页查询新增可选 `payTimeStart`、`payTimeEnd`（`YYYY-MM-DD`）日期参数，按本地店铺订单 `pay_time` 或 OpenAPI 支付单 `paid_time` 筛选；起止日期均包含。分页结果与总数使用相同条件。管理后台应收应付页提供支付时间范围筛选。
- 分页查询新增可选 `reconciliationStatus` 筛选参数，支持 `MATCHED`、`DIFFERENT`、`PENDING`、`NOT_APPLICABLE`；按现有订单级对账状态语义筛选，分页结果与总数均在对账状态过滤后计算。管理后台应收应付页提供对账状态下拉筛选。
- 分页查询新增可选 `settlementStatus` 筛选参数：`0` 未结算、`1` 处理中、`2` 已成功、`3` 失败、`4` 已回退、`5` 退款中、`6` 已退款；状态按列表展示规则从最新本地分账记录及订单退款状态计算，分页结果与总数使用相同筛选条件。管理后台应收应付页提供结算状态下拉筛选。
- `GET /admin-api/pay/receivable-payable/page` 列表记录与 `GET /admin-api/pay/receivable-payable/get` 详情响应新增布尔字段 `group_payment`：当关联商城订单为拼单订单（`group_status` 为 `1` 或 `2`，或 `group_total_count > 1`）或当前租户下该订单存在多笔已成功支付流水（`pay_out_order_no.status = 1` 数量大于 1）时为 `true`，否则为 `false`。管理后台应收应付列表与明细弹窗在订单号旁展示“拼单支付”标签。

## AdaPay 分账收款人同步

- `POST /admin-api/pay/profit-recipient/sync` 使用 `pay:profit-recipient:create` 权限，普通 Member 按当前租户 AdaPay 配置及输入的 `memberId` 查询个人或企业 Member，并查询其已有结算账户；只允许关联当前租户 AdaPay 商户下可查到的 Member。
- 创建店铺级收款人请求中的 `shopId` 只用于 Member ID 命名空间，不写入收款人记录或建立店铺绑定；实际绑定在店铺编辑页或同步请求的 `shopIds` 中维护。
- 店铺级同步请求可选传入 `shopIds: Long[]`，只创建或刷新一条本地收款人记录；传入店铺时将同一收款人 ID 写入所选店铺的 `yshop_store_shop.profit_sharing_recipient_id` 和绑定历史，未传店铺时暂不关联店铺。若店铺已有不同主收款人，将旧主收款人转入“其他店铺收款人”关系；已有标记保留，新关系标记 `VALID`，新收款人若已在其他收款人中则移除重复关系。店铺关联只保存在店铺主收款人字段及 `yshop_adapay_profit_recipient_binding_history`，收款人表不再保存单店 `shop_id` / `shop_name`。收款人分页响应以 `shopIds` / `shopNames` 返回当前绑定店铺集合，`shopId` 筛选按绑定关系查询。管理后台同步创建的收款人默认禁用，OpenAPI 同步新建的收款人直接启用；店铺分账开关保持原状态。门店编辑页可调整绑定，候选项包含当前租户已启用的店铺级收款人及当前店铺已绑定的收款人。平台级同步仍使用单条平台记录，不能提交 `shopIds`。
- 当 `memberId="0"` 时表示当前租户的 AdaPay 平台商户，按平台级“平台”角色同步，跳过 Member/CorpMember 查询。平台商户使用 AdaPay 基本账户，不创建结算账户对象；本地以 Member 类型 `0` 标记平台商户、账户绑定状态标记为已绑定且结算账户 ID 为空。平台商户银行卡详情不从本同步接口读取或保存。
- 店铺级同步以当前租户 `memberId` 查找并复用本地收款人；若传入店铺，则写入相应主绑定与关系历史，不把某个店铺固化到收款人记录。未选择店铺时允许创建未绑定的店铺级收款人，之后可在门店编辑页绑定。每个所选店铺的绑定通过店铺服务写入；更换已有主收款人时同步将旧主收款人转入非主对账关系。旧版 `shopId` 单店请求继续兼容。管理后台同步新建收款人默认禁用，OpenAPI 同步新建收款人直接启用。普通 Member 没有远端结算账户时保存为未绑定。平台商户同步规则见上项。
- 门店可绑定同一租户下任意店铺级收款人；候选列表包括所有已启用的店铺级收款人及当前门店已关联的收款人。当前主绑定保存在 `yshop_store_shop.profit_sharing_recipient_id`，历史及非主对账关系保存在 `yshop_adapay_profit_recipient_binding_history`；两者均与 `profit_sharing_enabled` 独立维护。启用分账仍要求收款人已启用。同步更换主收款人时自动将原收款人移入其他店铺收款人并保留分账启用状态。
- 同步为幂等操作，不创建或修改 AdaPay Member/结算账户；不返回完整银行卡号或证件号码。结算账户摘要只保存脱敏卡号/姓名、银行及地区信息。
- 个人 Member 缺少姓名或证件字段时，按已查询结算账户 `account_info` 回退；银行名称为空时按 `bank_code` 匹配本地银行字典，号码仅按远端脱敏值保存和展示。详见[分账收款人同步类型选择契约](feature-docs/2026-11-07-adapay-member-type-sync/contract-changes.md)。
- 企业 Member 同步时保存 AdaPay `CorpMember.query` 返回的 `audit_state` / `audit_desc`，在收款人查询响应中返回枚举字段 `memberAuditState` 和说明字段 `memberAuditDesc`，并于管理后台详情展示；个人 Member 和平台商户不设置这两个字段。状态码 `A/B/C/D/E` 分别表示待审核、审核失败、开户失败、开户成功但未创建结算账户、开户和创建结算账户成功；未知码映射为 `UNKNOWN`。保留 AdaPay 返回的原始状态描述。详见[企业 Member 审核状态同步契约](feature-docs/2026-11-09-adapay-corp-audit-state/contract-changes.md)。

## AdaPay 分账收款人信息与结算账户维护

- `PUT /admin-api/pay/profit-recipient/update` 更新本地分账收款人资料。请求只含 `memberInfo` 时更新本地 Member 信息快照，不改绑定的结算账户；请求只含 `settleAccount` 时创建并绑定/更换 AdaPay 结算账户，不改 Member 信息。收款人级别、角色和 Member 类型保持不变；店铺关系由店铺绑定接口维护，不属于收款人资料更新。
- 管理页面将 Member 信息编辑与结算账户绑定/更换作为两个独立操作；完整银行卡信息只在绑定/更换请求中提交，列表与详情仅返回脱敏摘要。
- 结算账户类型 `1` 为个人借记卡，对应 AdaPay `bank_acct_type=2`；必填卡号、户名、手机号及证件号/类型，其中手机号和证件信息从 Member 资料带入，银行代码和开户省市无需填写。类型 `2` 为对公账户，对应 AdaPay `bank_acct_type=1`；卡号、户名、手机号、银行代码及开户省市必填，银行支行可选。

## 后台订单按商圈和店铺筛选

- `GET /admin-api/order/store-order/page` 支持可选 `businessRegionId`、`shopId` 和 `shopIds` 查询参数。`businessRegionId` 通过当前租户有效店铺筛选订单；`shopId` 保持单店兼容；`shopIds` 为店铺 ID 集合，按所选店铺筛选订单。多条件同时传入时取交集，且保留登录用户自身店铺的数据范围限制；空 `shopIds` 不作为筛选条件。
- 管理后台外卖订单列表提供商圈和多选店铺筛选；店铺候选项通过门店分页接口远程查询，并按商圈、营业状态（`status=1` 营业中，`status=0` 已停业）、店铺标签等条件组合过滤。输入至少 2 个字符后按店铺名称远程搜索，少于 2 个字符不发起名称搜索。切换商圈会清空已选店铺；选择商圈后候选项仅来自该商圈，未选择商圈时可从全部店铺中选择。

## 管理后台订单详情支付流水号

- `GET /admin-api/order/store-order/get?id={id}` 与 `GET /admin-api/order/store-order/getInfo?orderId={orderId}` 的 `data` 响应新增可空字符串字段 `transactionId`，表示订单支付流水号；未记录时为 `null`。
- 字段从订单记录的 `transaction_id` 返回；不改变支付状态、写入行为、权限或租户隔离规则。详见[订单详情支付流水号契约](feature-docs/2026-11-05-order-detail-transaction-id/contract-changes.md)。

## 门店批量标签与标签筛选

- 门店分页查询支持可选 `tagId`，按 `yshop_store_tag_ref` 中存在的门店-标签关联过滤结果。
- `PUT /admin-api/store/shop/batch-tags` 接收 `shopIds` 与 `tagIds`，为所选门店追加标签并保留已有标签；重复标签幂等处理。操作按当前租户及用户可管理门店范围校验。

## OAuth2 客户端凭证授权

- `POST /admin-api/system/oauth2/token` 支持 `grant_type=client_credentials`；客户端通过 HTTP Basic 传递 `client_id` / `client_secret`，可选 `scope` 必须是该客户端登记范围的子集，且客户端须启用该授权类型并处于启用状态。
- 成功响应返回 Bearer `access_token`、`expires_in` 和授权范围，不返回 `refresh_token`。令牌主体类型为 OAuth2 客户端，不代表会员或管理员；客户端凭证不授予 `/app-api` 或 `/admin-api` 的会员/管理员身份。外部业务接口须使用独立 OpenAPI 路由并显式校验 scope。
- `POST /open-api/oauth2/raw-token` 是 Knife4j 手动获取客户端令牌的入口；支持 JSON 或 `application/x-www-form-urlencoded` 请求体提交 `client_id`、`client_secret`、`grant_type=client_credentials` 和 `scope`，`tenant-id` 请求头指定签发租户。程序化客户端也可使用 HTTP Basic 提交客户端凭证。客户端必须在指定租户下启用且授权该 grant type 和请求的 scope；令牌绑定请求租户。响应为未包装的 OAuth2 token JSON（`access_token`、`token_type`、`expires_in`、`scope`），不返回 `refresh_token`。现有 `POST /open-api/oauth2/token` 继续使用相同租户头及校验规则，并保留 `CommonResult` 响应。
- agent-tools Knife4j 分组包含 raw-token 与工具接口；raw-token 使用表单字段或 HTTP Basic 客户端凭证，工具接口使用 Bearer token 并要求 `agent` scope。客户端不能跨租户访问。
- 客户端令牌可通过 `DELETE /admin-api/system/oauth2/token?token={access_token}` 撤销；到期后重新申请。客户端密钥仅保存在服务端，调用必须使用 HTTPS。

## 第三方支付 OpenAPI（实现中）

- 第三方业务支付接口使用独立 `/open-api` 前缀，不使用会员 `/app-api` 或后台 `/admin-api` 身份；支持微信 JSAPI 与汇付支付创建、支付查询、全额退款，以及统一使用 `payment` scope 的微信商家转账发起。商家转账复用当前租户已配置的微信小程序商户和转账场景，第三方提交当前租户会员 `userId`，平台读取其小程序 OpenID 并返回用户确认收款所需 `packageInfo`；最终状态由微信回调/查单确认并通过现有 Webhook 通知。OpenAPI 不提供独立转账查询或撤销接口。详细契约见 [第三方支付 OpenAPI Feature Contract](feature-docs/2026-11-02-third-party-payment-openapi/contract-changes.md)。
- 后端 Web MVC 根据 `controller.openapi` 包自动附加 `/open-api` 前缀；OAuth2 客户端表启用标准多租户隔离。客户端在当前租户上下文中创建、查询和认证，申请 token 与调用支付接口均须携带匹配的 `tenant-id` 请求头，令牌固化当前租户。客户端不能跨租户访问。
- OpenAPI 支付统一使用 `payment` scope，创建、查询、退款接口均校验此范围。客户端 scope 以逗号分隔文本维护，不支持通配符；申请 token 时可显式请求已登记的 scope 子集，省略 `scope` 时授予客户端登记的全部 scope。商户支付配置页负责启用租户的 OpenAPI 支付接入并维护 Webhook 地址，不建立 client 到支付配置的绑定表。业务订单和支付结果按租户及 client 隔离。
- 详细 API、状态和通知契约见 [第三方支付 OpenAPI Feature Contract](feature-docs/2026-11-02-third-party-payment-openapi/contract-changes.md)。

- `POST /open-api/v1/payments/transfers` 使用 `payment` scope 向微信 OpenID 发起商家转账；请求含 `openid`、`openidType`（`MINIAPP` 或 `MP`，缺省 `MINIAPP`）、`amount`（人民币分正整数）、租户内唯一 `outBillNo` 和可选 `remark`。后端要求该类型 OpenID 对应当前租户会员，并复用对应微信支付配置及统一用户转账记录。请求未知时使用原 `outBillNo` 重试；接口受理不代表款项到账。详见[第三方用户转账契约](feature-docs/2026-11-07-openapi-user-transfer/contract-changes.md)。

## OpenAPI AdaPay 结算与对账

- 新增每日外部结算状态同步任务：按前一日支付的 AdaPay 商城订单，且退款状态为正常或已驳回（`refund_status` 0、3），逐单复用管理后台“批量同步分账状态”的 AdaPay 查询和本地状态更新规则。任务每天执行一次，可通过 `handler_param` 配置租户与商圈代码，例如 `158:NT005,XTRJ001`；未配置时按当前任务租户的全部商圈处理。订单查询和 AdaPay 调用均在各自租户上下文中执行。
- 商圈未配置 OpenAPI 默认店铺时仍允许创建支付；支付款直接由 AdaPay 商户（Member `0`）收取，不生成店铺计费和延迟分账记录。配置默认店铺时沿用其计费模板及分账快照规则。
- 所有 OpenAPI AdaPay 支付（含无默认店铺的纯平台收款）均须向 AdaPay 传 `pay_mode=delay`；有默认店铺时按计费模板结算，无默认店铺时后续 PaymentConfirm 全额确认给平台商户 Member `0`。详见[第三方支付 OpenAPI 契约](feature-docs/2026-11-02-third-party-payment-openapi/contract-changes.md#支付创建-dto)。
- AdaPay `WX_LITE` OpenAPI 支付要求请求提供 `payerOpenId`；后端从 AdaPay 商户配置的子 AppID 组装 `expend.open_id` 和 `expend.wx_app_id`，用于微信小程序支付。
- OpenAPI 支付响应顶层 `appId` 返回实际调起支付的微信应用 AppID：微信 JSAPI 取微信支付配置 `appid`，AdaPay `WX_LITE` 取 AdaPay 配置 `subAppId`；不返回 AdaPay 控制台应用 `app_id`。详见[第三方支付 OpenAPI 契约](feature-docs/2026-11-02-third-party-payment-openapi/contract-changes.md#支付创建-dto)。
- [AdaPay 分账收款人同步类型选择](feature-docs/2026-11-07-adapay-member-type-sync/contract-changes.md)：普通 Member 请求必须显式提交个人/企业类型，后端不再从 `member_id` 推断；`member_id=0` 固定表示平台商户并使用 AdaPay 平台商户基本账户。
- [AdaPay 分账收款人本地删除](feature-docs/2026-11-07-adapay-recipient-local-delete/contract-changes.md)：新增仅删除本地收款人记录及本地结算账户快照的操作，不调用 AdaPay 删除接口；保留现有远端删除操作。
- OpenAPI 支付创建请求提交商圈代码；若商圈配置了默认店铺，平台解析该店铺，不接受客户端指定店铺、计费模板或收款人。请求金额全额作为计费基数，无优惠和平台补贴。
- AdaPay 支付成功时，以支付创建时保存的快照幂等生成通用应收应付事实；配置默认店铺时按模板保存分账明细，无默认店铺时保存无门店的平台商户全额收款明细。主动结算均通过 PaymentConfirm 发起；OpenAPI 内部使用 paymentId 关联账务，clientOrderNo 保持为客户端外部订单号，不关联商城订单表。
- 客户端可用 `payment` scope 按自身 clientOrderNo 主动请求 AdaPay 结算；系统每日 00:05 自动任务处理相同待结算队列。主动/自动执行及全额退款互斥；分账处理中或成功时拒绝退款，退款成功后不再结算，退款失败恢复资格。
- 现有 02:00 AdaPay 日终对账增加 OpenAPI AdaPay 支付来源；成功分账沿用 PaymentConfirm/Div 对账。微信账单对账和 AdaPay Refund/RefundDiv 退款对账不在本 feature。
- 详细字段、路由、状态和迁移见 [OpenAPI AdaPay 结算与对账 Feature Contract](feature-docs/2026-11-04-openapi-adapay-settlement/contract-changes.md)。

### AdaPay 对账账单店铺筛选

- `GET /admin-api/pay/adapay-bill/{charge,confirm,div}-details/page` 均可选传入 `shopIds: Long[]`，按明细保存的 `shop_id` 过滤；未传或空数组表示不按店铺筛选。租户隔离和账单日期/版本筛选保持不变。
- 店铺快照仍仅在账单导入时通过 Charge `payment_id` 匹配同租户店铺订单 `transaction_id` 后保存；筛选不会补写或回填历史快照。详见 [AdaPay 对账单管理契约](feature-docs/2026-11-11-adapay-bill-management/contract-changes.md)。

## 活动模板画像及近期中奖策略（2026-11-18）

活动模板现有中奖策略统一接收 `UserActivityContext`，用户阶段在 Activity 内映射为枚举，并包含当前期次状态和同模板最近 10 个参与期次记录；即时抽奖纳入当前期次已有结果，统一开奖因当前结果尚未产生而仅取更早期次。现有策略权重统一叠加近期中奖降权：最近 3 个参与期次中至少一期中奖时再乘以 `0.1`。不新增模板策略选项或 API 字段。统一开奖和即时抽奖均应用修正；模板字段、模板/期次 API 结构和策略快照字段不变，游戏模式策略仍固定为 `FAIR`。数据库增加用户历史查询索引。详见 [活动模板中奖策略契约](feature-docs/2026-10-30-activity-winning-strategy/contract-changes.md)。

## 微信支付配置选项调整

- 管理后台不再提供微信支付 V2 配置选项或微信付款码配置 ID；配置 API 拒绝新增或更新 `payType=wxPay`。
- 运行时不再注册微信 V2 支付平台，也移除了微信付款码（V2 MICROPAY）分支；已有 V2 配置记录保留在数据库，但不能用于支付。
- 不变更请求/响应结构和数据库 schema。

## 支付商户配置签名方式

- 商户支付配置新增、更新 API 中 `signType` 为可选字段；不再对其做必填校验，省略或传 `null` 时按空值保存。已有配置值继续保留，管理后台允许未选择签名方式时提交。
- `merchant_details.sign_type` 允许为 `NULL`，以兼容未填写该字段的配置。

## 微信支付 V3 应答验签模式

- 管理端可在微信支付配置表单中下载平台证书。后端使用当前表单中的商户号、商户 API 私钥、商户 API 证书序列号和 APIv3 密钥调用平台证书接口，并解密返回当前有效的证书 PEM 与序列号；管理端回填到当前表单（存为 `STR`），由用户提交配置后持久化。
- 商户配置 API 增加 `wechatPayVerifyMode`：`PUBLIC_KEY`（默认）或 `PLATFORM_CERTIFICATE`，新增和编辑配置均保存该值。
- `PUBLIC_KEY` 模式下，`wechatPayPublicKeyId` 是微信支付公钥 ID，`wechatPayPublicKey` 保存微信支付公钥 PEM 内容或后端可读文件路径。
- `PLATFORM_CERTIFICATE` 模式下，`wechatPayPublicKeyId` 是微信支付平台证书序列号，`wechatPayPublicKey` 保存平台证书 PEM 内容或后端可读文件路径；`certStoreType` 仅支持 `STR`（内容）和 `PATH`（路径）。
- 退款查询和商家转账创建/查询的应答验签按所选模式加载对应 RSA 公钥，并校验响应 `Wechatpay-Serial` 与配置 ID 匹配。请求签名仍使用商户 API 私钥和商户 API 证书序列号，不受此模式影响。
- `keyPrivate` / `keyPublic` 属于 Adapay RSA 配置；微信 V3 配置表单不展示这两个字段。

## 会员详情微信打款

- `POST /admin-api/pay/member-transfer/create`：请求 `userId`、`amount`、`outBillNo`（客户端生成并在同一次打款重试中复用）。后端按当前租户读取会员，仅使用 `routineOpenid`；缺失时拒绝打款。金额以元传入，必须大于 0，精度最多两位。
- 成功响应包含 `outBillNo`、`transferBillNo`、`state`、`packageInfo`。该接口创建微信支付 API v3 商家转账单；微信可能要求用户确认收款，接口受理不等于款项到账。
- `GET /admin-api/pay/member-transfer/query?outBillNo={outBillNo}`：查询该商户转账单，返回单号、状态、转账金额（分）、备注和失败原因。管理端显示公众号 OpenID 与小程序 OpenID；只有存在 `routineOpenid` 时允许发起打款。
- `GET /admin-api/pay/member-transfer/page`：按 `userId` 分页查询该会员的微信打款记录，返回商户单号、微信转账单号、金额（分）、状态、转账备注、失败原因和创建时间。记录由后端在会员打款请求时持久化，按当前租户隔离；查询单笔转账结果时同步更新记录状态。
- `POST /admin-api/pay/member-transfer/cancel?outBillNo={outBillNo}`：撤销当前租户下该会员打款记录对应的转账单；仅允许本地状态为 `ACCEPTED`、`PROCESSING`、`WAIT_USER_CONFIRM` 或 `TRANSFERING` 时发起。响应状态为 `CANCELING` 或 `CANCELLED`；撤销受理不代表撤销完成，仍需查单确认最终状态。
- 新增会员微信打款记录表，保存会员 ID、商户单号（租户内唯一）、微信转账单号、`package_info`、金额（分）、状态、备注、失败原因及标准审计字段；不保存 OpenID 或支付密钥。历史上已经提交的打款单无法从本地记录恢复，该列表自部署后记录新发起的打款。
- 接口权限为独立的 `member:user:transfer`。复用当前租户微信小程序支付商户配置及商家转账能力。

## App 用户微信打款记录

- `GET /app-api/pay/member-transfer/page`：分页查询当前登录会员自己的微信打款记录。支持 `userId` 或 `externalUserId` 至少传一个；两者同时传入时必须指向同一会员。查询条件必须与当前登录会员一致，禁止按其他用户标识读取记录。
- 请求分页字段为 `pageNo`、`pageSize`（最大 100）。记录按创建时间倒序，受当前租户隔离。
- 响应包括 `id`、`userId`、`outBillNo`、`transferBillNo`、`appId`、`mchId`、`packageInfo`、`transferAmount`（分）、`state`、`transferRemark`、`failReason`、`createTime`。`appId` / `mchId` 通过当前租户的 `wx_miniapp` 支付配置关联查询，需与前端调起用户确认收款页时传入的值一致；不单独保存在打款记录表中。`packageInfo` 仅用于用户确认收款，记录无该参数时为空。

## 活动微信打款

- 活动奖品规则新增微信打款现金兑奖；后台财务新增只读“用户转账”列表，会员详情和财务列表复用同一转账明细数据源。
- 统一记录新增类型：`MEMBER_MANUAL`、`ACTIVITY_WINNER_CASH`、`ACTIVITY_REFERRAL_REWARD_CASH`。推荐奖励现金类型独立可筛选，备注包含活动、期次和推荐阶梯；既有会员人工打款记录迁移为 `MEMBER_MANUAL`。
- Activity 通过 `yshop-module-pay-api` 发起转账；统一记录增加 `transfer_type` 和业务 `remark`，活动/期次/层级写入备注，不增加来源 ID 或期次字段。转账使用由兑奖来源派生的稳定商户单号及现有租户内唯一约束幂等。
- `GET /admin-api/pay/user-transfer/page` 使用独立 `pay:user-transfer:query` 权限，支持分页以及类型、状态、用户、备注关键字和时间过滤；`GET /admin-api/pay/member-transfer/page?userId={id}` 保持会员详情范围并扩展返回类型/备注。上述分页响应包含可选 `clientId`（由第三方 OpenAPI 客户端发起时返回对应 OAuth2 `clientId`，非第三方发起时为 `null`），管理端“用户转账”列表对第三方发起的转账记录展示 `clientId`。
- `POST /admin-api/pay/user-transfer/refresh?outBillNo={outBillNo}` 使用 `pay:user-transfer:query` 权限，按当前租户查询微信商家转账单并同步本地转账状态；仅允许刷新当前租户已保存的转账记录，返回微信最新转账单信息。
- 商家转账复用商户配置中的异步 `notifyUrl`；同一回调入口按事件类型分发普通支付成功 `TRANSACTION.SUCCESS` 和转账终态 `MCHTRANSFER.BILL.FINISHED`。微信终态通知验签、解密并幂等更新；非终态转账由后端查单兜底。未知请求结果复用原商户单号，不生成重复打款。
- 本期目标仓库为 backend/admin；用户确认收款页面和 H5/小程序集成延期，后台现金规则开放前须完成客户端调起确认收款阶段。详见 [活动微信打款 Feature Contract](feature-docs/2026-10-27-activity-wechat-transfer/contract-changes.md)。

## 活动报名推荐人 ID（2026-10-11）

`POST /app-api/activity/registration/create` 新增可选 query 参数 `referrerUserId`（Long，backend 会员 ID）。H5 从小程序入口 `referrerUserId` 读取推荐人，报名时以 API 参数 `referrerUserId` 原样传递，不得映射为外部 ID。后端按当前租户校验该会员存在；不存在则报名失败。移除 `referrerExternalUserId` 参数支持。活动分享短链接统一使用下划线参数 `referrer_user_Id`（当前登录会员 ID）。`channelCode` 保持不变，无数据库变更。

平台规则见 [ARCHITECTURE.md](ARCHITECTURE.md)，机器快照见 `CONTRACT/`；功能契约按功能目录维护。

- [小程序码生成](feature-docs/2026-09-07-miniapp-qrcode/contract-changes.md)：新增 app-api，复用微信 SDK 与 infra 临时文件存储。
- [活动页面小程序短链接](feature-docs/2026-09-21-activity-miniapp-short-link/contract-changes.md)：app-api 根据活动模板和推荐人生成微信小程序短链接文本。
- [管理后台生成活动小程序短链接](feature-docs/2026-10-16-activity-admin-short-link/contract-changes.md)：新增 admin-api，根据活动期次生成不带会员推荐人的微信小程序短链接。
- [企业微信外部素材](feature-docs/2026-09-08-wecom-external-material/contract-changes.md)：素材组支持由系统 Provider 配置驱动的有序多结果外部素材。
- [会员企微客户筛选](feature-docs/2026-09-11-member-wecom-customer-filter/contract-changes.md)：会员分页接口支持按是否存在已匹配企微客户关联记录筛选。
- [会员 ID 查询](feature-docs/2026-09-25-member-id-query/contract-changes.md)：会员分页接口支持按会员 ID 精确查询。
- [会员外部用户 ID](feature-docs/2026-09-13-member-external-user-id/contract-changes.md)：会员增加可选外部系统用户 ID，供后台维护和查询展示。
- [会员详情企业微信信息](feature-docs/2026-10-20-member-detail-wecom-info/contract-changes.md)：会员详情展示当前租户内通过会员 ID 或 UnionID 关联的企业微信客户资料和匹配状态。
- [企业微信客户朋友圈](feature-docs/2026-09-11-wecom-customer-moments/contract-changes.md)：朋友圈素材组支持文字、图片或单个链接附件，并按企业微信接口规则校验附件类型。
- [企业微信客户联系人客户标签](feature-docs/2026-09-20-wecom-customer-contact-tags/contract-changes.md)：客户联系人支持单个和批量添加、移除企业微信客户标签，不使用内部标签。
- [企业微信客户联系人按客户员同步](feature-docs/2026-09-13-wecom-customer-contact-follow-user-sync/contract-changes.md)：客户联系人同步接口支持可选客户员 UserID，未传时保持全部客户员同步。
- [企业微信群临时二维码](feature-docs/2026-10-22-wecom-customer-group-temporary-qrcode/contract-changes.md)：管理端临时生成指定客户群进群二维码，通过 Redis 延迟队列在 1 小时后调用企业微信删除进群配置，不持久化业务数据。
- [企业微信群每日成员增减](feature-docs/2026-12-18-wecom-customer-group-daily-members/contract-changes.md)：客户群分页返回按租户、群和自然日累计的新增/减少成员数；由成功同步时对比前后成员名单计算，首轮同步不计历史增减。
- [活动抽奖次数与中奖限制](feature-docs/2026-09-13-activity-management/contract-changes.md)：报名默认 1 次抽奖机会，支持后台和用户端增加次数，并支持按活动限制每人最多中奖一次；用户端报名身份从登录态解析，不再由客户端传入当前用户 `externalUserId`。
- [活动报名订单条件](feature-docs/2026-09-13-activity-management/contract-changes.md)：报名条件支持按配置天数判断会员在 N 天内是否有已确认订单；当前外部订单接口仅支持 1 天；同一条件类型可配置多个条件实例。
- [活动推荐报名查询](feature-docs/2026-09-13-activity-management/contract-changes.md)：用户端支持按活动期次查询当前登录用户推荐的有效报名记录。
- [商圈开放活动列表](../docs/api/activity.md#查询商圈开放活动)：`GET /app-api/activity/period/open-list` 接收必填的 `regionCode`（当前租户启用商圈编码），无需会员登录，按 `tenant-id` 隔离。返回报名入口已开放且尚未结束的活动期次，包含活动正文 HTML、主图、宣传图列表和背景图，按报名截止时间、期次 ID 升序排列，无匹配项时返回空数组。
- [活动报名条件分类与说明编辑](feature-docs/2026-09-17-activity-management-refactor/contract-changes.md)：报名条件分为内置和扩展两类，支持按租户编辑条件说明。
- [活动报名条件实例管理](feature-docs/2026-09-18-activity-condition-instance-management/contract-changes.md)：条件类型由后端注册，租户可管理带参数的条件实例，并按模板引用阻止删除。
- [活动模板奖品回显](feature-docs/2026-09-13-activity-management/contract-changes.md)：管理端活动模板详情和分页响应返回 `prizes`，用于编辑表单回显模板奖品配置；实际份数允许为 `0`，表示该奖品无可发放库存。
- 活动模板可在关联期次未结束时编辑保存；变更只作用于模板和之后生成的期次。已生成期次继续使用创建时的快照及期次奖品记录；删除模板仍受历史期次关联限制。详见[活动管理契约](feature-docs/2026-09-13-activity-management/contract-changes.md)。
- [活动群活码配置](feature-docs/2026-09-13-activity-management/contract-changes.md)：活动模板支持从图片素材库选择群活码图片，并在生成期次时写入快照供用户端详情返回。
- [活动中奖记录兑奖](feature-docs/2026-09-19-activity-winner-claim/contract-changes.md)：开奖只生成中奖记录；后台支持单条中奖记录兑奖、中奖管理批量兑奖和期次批量兑奖，兑奖状态随中奖记录返回。
- [活动中奖企业微信通知](feature-docs/2026-09-21-activity-winner-notification/contract-changes.md)：中奖管理支持由活动管理员向中奖客户发送企业微信中奖通知。
- [活动中奖通知状态](feature-docs/2026-09-21-activity-winner-notification/contract-changes.md)：中奖记录持久化企业微信通知状态，后台支持展示和筛选。
- [活动中奖批量通知](feature-docs/2026-09-25-activity-winner-batch-notification/contract-changes.md)：中奖管理支持按勾选记录批量创建企业微信中奖通知任务。
- [活动线下兑奖码](feature-docs/2026-09-21-activity-offline-claim-code/contract-changes.md)：开奖规则支持线下兑奖，并为每条中奖记录生成唯一兑奖码。
- [活动模板报名人数限制](feature-docs/2026-09-21-activity-registration-limit/contract-changes.md)：后台按活动模板配置每期报名人数上限，报名时由后端原子校验。
- [活动中奖公示长图](feature-docs/2026-09-21-activity-winner-public-poster/contract-changes.md)：管理端和用户端按活动期次查询最多展示 100 条有效中奖记录，管理端生成公示长图，名称按企业微信客户联系人名称、用户昵称、`吃货友友` 的顺序展示，不脱敏。
- [活动排行榜与游戏兜底奖励](feature-docs/2026-11-21-activity-leaderboards-and-game-fallback/contract-changes.md)：开奖结果页展示前 10 名中奖名单，游戏结果页展示前 10 名闯关排名；两类榜单名称优先使用企业微信客户联系人名称，其次用户昵称，均为空时显示 `吃货友友`；游戏模板支持常规关卡奖无法发放时使用期次兜底奖。
- [活动邀请报名增加抽奖机会](feature-docs/2026-09-21-activity-invite-chance/contract-changes.md)：活动模板提供邀请奖励总开关，并可分别配置邀请人增加 N 次机会、被邀请人增加 N 次机会、第三关邀请加时。按期次快照执行；邀请人奖励仅在推荐人与被推荐人均有效报名后发放，被邀请人奖励在其成功报名后发放，均以报名请求中的有效推荐关系为准。
- [活动推荐阶梯奖励](feature-docs/2026-10-16-activity-referral-rewards/contract-changes.md)：保留推荐增加抽奖/游戏机会配置，另按期次统计新人和普通推荐阶梯并使用独立奖品数量；管理后台按推荐人查询统计并可兑换，推荐人也可通过用户端自助兑奖；中奖管理不包含推荐奖励。
- [活动即时抽奖模式](feature-docs/2026-09-22-activity-lottery-mode/contract-changes.md)：活动模板支持开奖/抽奖两种模式，抽奖模式由 app-api 按概率即时抽奖并以 requestId 幂等。
- [活动模板兜底奖励](feature-docs/2026-09-18-activity-prize-draw-rule-management/contract-changes.md)：模板可独立选择一个不配置数量或概率的兜底奖品；开奖/即时抽奖常规规则未命中有效奖品，或游戏关卡奖无法发放时，使用期次兜底快照生成中奖结果。
- [活动游戏模式](feature-docs/2026-10-15-activity-game-mode/contract-changes.md)：管理员手动新增游戏展示名称，活动模板选择游戏并配置三关奖品；新配置使用现有 H5 跳跃玩法，用户端会话由后端推进和结算。
- 活动游戏模式中奖去重规则：游戏模式（`drawMode=3`）固定执行“每人每期同一关卡奖品最多获得 1 次、兜底奖励最多获得 1 次”，不再受模板/期次快照的 `singleWinner` 开关控制；管理端在游戏模式下隐藏开关并展示固定规则提示，模板保存与新期次快照统一将游戏模式 `singleWinner` 归一化为 `false`，历史已生成期次快照不回写。1/2/3 关各自独立按期次奖品 ID 去重；重复停在已领奖关卡时直接终局，不扣库存、不发新奖、不转兜底奖，返回 `noPrizeReason = "LEVEL_PRIZE_ALREADY_WON"`，仍消耗游戏次数并刷新闯关排行榜最佳成绩。兜底奖励仅在未通过第 1 关、对应关未配置奖品或对应关库存耗尽时尝试发放；同一用户每期最多获得 1 次兜底奖，已领过兜底奖后再次触发兜底时返回 `noPrizeReason = "FALLBACK_PRIZE_ALREADY_WON"`，且已领过兜底奖不影响后续通关领取 1/2/3 关奖品。定时开奖与即时抽奖模式的 `singleWinner` 开关语义不变；本次不修改 H5 客户端。
- 活动游戏配置为每关维护 `levelTimeouts`（第 1–3 关超时秒数，1–3600）；游戏配置增改和分页使用同一字段，缺省兼容值为 `[30,20,12]`。生成期次时将三关时间写入期次快照，`game/start` 返回该数组，H5 本地游戏按当前关倒计时；更新游戏配置仅影响之后生成的期次。详见[活动游戏模式契约变更](feature-docs/2026-10-15-activity-game-mode/contract-changes.md#活动游戏管理-api)。
- 游戏模式活动模板可配置邀请好友增加第三关时间：每达到配置人数增加指定秒数，累计增加秒数不超过上限；只统计同一期次中通过该用户邀请且报名有效的好友。模板与期次快照支持可选布尔配置 `gameInviteTimeNewcomerOnly`（默认 `false`）：为 `true` 时仅统计同一期次中通过该用户邀请、报名有效（`status=1`）且为活动新人（`activity_newcomer=1`）的好友；旧模板与旧期次兼容为 `false`。该配置随期次快照固定，`POST /app-api/activity/period/game/start` 仅对第 3 关返回增加后的 `levelTimeouts[2]`，并以同一时长延长服务端尝试截止时间；前两关不变。配置人数、秒数或上限为 0 时不增加时间，旧期次兼容为不增加。用户端期次详情（`AppActivityPeriodDetailRespVO`）返回上述四项只读配置（`gameInviteTimeReferralCount`、`gameInviteTimeBonusSeconds`、`gameInviteTimeMaxBonusSeconds`、`gameInviteTimeNewcomerOnly`），`GET /app-api/activity/period/my-result`（`AppActivityMyResultRespVO`）在游戏模式开启加时时返回当前有效邀请人数 `gameInviteTimeValidReferralCount`；H5 仅在第三关未过（`gameStatus=2 && gameHighestPassedLevel=2`）跳转领奖页时展示加时助力效果。详见[活动游戏加时契约](feature-docs/2026-11-26-activity-game-invite-time/contract-changes.md)。
- 活动游戏配置增加 `launchType`（`LOCAL` / `REMOTE`）；远程基础域名由系统参数 `game.remote-url`（参数分类 `url`）维护。游戏配置管理列表返回入口类型，用户端期次详情和 `game/start` 返回入口类型及远程基础 URL；远程基础 URL 必须为 HTTPS，H5 按 `/games/{gameCode}/index.html` 跳转并传入 `mode`、`levelNo`、`attemptId` 和 H5 当前域名下的绝对 `returnUrl`（`/activity.html`）。游戏端必须使用 `returnUrl` 回跳，不得依赖浏览器 `referrer` 推断地址。数字匹配游戏代码为 `number-match`。期次快照保留入口类型。详见[活动游戏入口配置契约](feature-docs/2026-11-20-activity-cocos-number-match/requirements-spec.md)。
- 活动游戏配置支持维护 `ruleDescription` 富文本说明。管理端游戏配置分页、创建和更新接口读写该字段，数据库以 `MEDIUMTEXT` 保存 HTML；用户端活动期次详情按期次快照中的游戏配置 ID 返回当前规则说明。详见[活动游戏规则说明契约](feature-docs/2026-11-21-activity-game-rules/contract-changes.md)。
- [活动期次更换群活码](feature-docs/2026-10-18-activity-period-group-qrcode/contract-changes.md)：管理后台可为未结束活动期次更新群活码图片快照，不影响活动模板和历史业务记录。
- 活动游戏关卡提交不再使用数字挑战：`POST /app-api/activity/period/game/submit` 改为接收客户端报告的 `passed` 布尔值；后端保留会话、关卡顺序、幂等和奖品结算校验，响应移除 `challenge`。
- 活动 H5 与游戏页面解耦：活动页先调用 `POST /app-api/activity/period/game/start` 创建或恢复会话，再按期次快照中的 `gameCode` 跳转到独立游戏入口（`jump-game.html` / `racing-game.html`），传入 `periodId`、`sessionId`、当前 `levelNo`、`gameCode` 与关卡总数。游戏页只运行单个关卡，结束后回到活动页并携带本关结果；活动页再调用 `POST /app-api/activity/period/game/submit`，根据后端响应刷新进度/奖品并决定是否允许继续。`sessionId`、`levelNo`、`gameCode` 和关卡总数均为客户端导航参数，后端会话状态仍是业务进度依据；`passed` 仍是客户端报告值，服务端按既有契约校验会话归属、关卡顺序、幂等和奖品结算，但不验证游戏过程本身。
- 活动游戏单关防重玩（一关一票与退出判负）：`POST /app-api/activity/period/game/start` 响应新增服务端签发的 `attemptId`（当 `status=1` 时非空），并在 `yshop_activity_registration.game_progress` 中持久化当前进行中尝试 `activeAttempt`（`levelNo`、`attemptId`、`startedAt`、`deadlineAt`）。若在 `gameStatus=1` 且 `activeAttempt` 尚存时再次调用 `game/start`，服务端直接将该未完成关卡按 `passed=false` 结算为终局失败（按 `highestPassedLevel` 结算奖品、扣减 1 次机会、清空 `activeAttempt` 并按 `attemptId` 缓存响应），本次调用直接返回 `status=2` 终局结果而不立即重开下一局。`POST /app-api/activity/period/game/submit` 在幂等重放检查之后校验 `activeAttempt` 与 `levelNo`、`requestId` 一致，且若当前时间超过 `deadlineAt` 则强制按失败结算；第 1/2 关通过后清空 `activeAttempt` 并推进 `gameCurrentLevel`。`GET /app-api/activity/period/my-result` 响应新增只读字段 `gameActiveAttemptId`（仅在 `gameStatus=1` 且存在与当前关匹配的未结算 `activeAttempt` 时返回）。H5 统一使用服务端下发的 `attemptId` 跳转本地或远程游戏；远程回跳 `gameOutcome=exit`、本地游戏退出或刷新、以及活动页重新打开或 `pageshow` 恢复时检测到未结算 `gameActiveAttemptId` 均自动按失败结算，第 1/2 关通过后自动进入下一关及 Cocos URL 协议保持不变。
- [活动用户端兑奖](feature-docs/2026-09-19-activity-winner-claim/contract-changes.md)：用户端可兑奖自己的中奖记录，报名和中奖结果返回兑奖状态；执行失败保持待兑奖并可重试。
- [活动期次状态与结束操作](feature-docs/2026-09-13-activity-management/contract-changes.md)：期次生命周期状态与报名开关解耦，后台支持显式结束期次，状态扫描任务每 5 分钟推进期次状态和报名开关。
- 用户端 `GET /app-api/activity/period/detail` 与 `/latest` 的期次详情响应新增 `drawStatus`：`0` 未开奖、`1` 开奖中、`2` 已开奖、`3` 开奖失败。H5 定时开奖模式仅在 `drawStatus=2` 且用户无中奖记录时展示未中奖结果。
- 用户端 `GET /app-api/activity/period/detail` 与 `/latest` 的期次详情响应新增 `templateId`（活动模板 ID），H5 分享生成短链等依赖模板 ID 的场景在路由未携带 `templateId`（如远程游戏回跳仅带 `periodId`）时回退使用该字段。
- [活动用户端奖品展示](feature-docs/2026-09-23-activity-app-prize-display/contract-changes.md)：用户端活动详情奖品响应移除库存、已中奖数量和中奖概率字段，保留内部抽奖数据。
- [活动 H5 Ticket 认证](feature-docs/2026-09-15-activity-h5-auth/contract-changes.md)：已登录客户端通过一次性 ticket 安全进入 H5，兑换 backend Bearer Token。
- [外卖用户画像](feature-docs/2026-10-19-member-user-profile/contract-changes.md)：新增租户隔离的画像数据、按订单频率和注册时间计算并持久化的用户阶段、由后端阶段枚举统一提供编码/中文名称/颜色及阶段选项接口、会员 ID 和主商圈代码展示与筛选、只读管理端分页查询和全量阶段分布统计。
- [用户画像企微关联筛选](feature-docs/2026-10-20-user-profile-wecom-filter/contract-changes.md)：用户画像分页和阶段分布新增是否关联企业微信筛选，分页响应返回关联状态；后端按当前租户会员与企微联系人关系判定。
- [活动报名管理画像展示](feature-docs/2026-10-20-activity-registration-profile-display/contract-changes.md)：报名分页响应补充期次奖品名称和会员用户阶段，用户阶段从当前租户关联会员的最新用户画像读取；新增 `activityNewcomer`，表示该报名是否为用户首次成功报名此活动模板。
- [店铺商品导入异步确认](feature-docs/2026-10-28-store-product-import-async/contract-changes.md)：店铺商品导入预览和确认均改为后台异步处理，管理端通过现有查询接口跟踪 `PREVIEWING`、`DRAFT`、`PROCESSING`、`IMPORTED` 和 `FAILED` 状态。

活动 H5 认证在 dev 环境额外支持 Mock Ticket：当 `yshop.security.mock-enable` 和
`yshop.security.mock-webview-ticket-enable` 同时开启时，`test` 前缀加数字用户 ID（例如
`test590471`）可直接兑换该 dev 用户的 backend Token；租户由
`yshop.security.mock-webview-ticket-tenant-id` 配置。该能力不使用 Redis Ticket，生产环境必须关闭。

## 小程序无手机号登录

- `POST /app-api/member/auth/auth-session` 继续接收 `wx.login()` 返回的一次性 `code`。
- 后端通过微信 `jscode2session` 获取并校验 `openid`，按当前 `tenant-id` 查询小程序会员；不存在时创建一个手机号为空的会员并绑定 `routine_openid`。
- 查询或创建成功后统一签发并返回 `accessToken`、`refreshToken`、`expiresTime`、`openId`、`userInfo` 和 `wecomAdded`（布尔值，表示当前用户在当前租户下是否已添加企业微信，按企微客户联系人关联状态判定）。
- 客户端不得直接提交 `openid` 作为身份凭证；重试必须重新调用 `wx.login()` 获取新 `code`。
- `auth-session` 的登录副作用是明确的：首次调用可能创建会员并写入登录记录。旧客户端只读取 `openId` 的行为保持兼容。

## 饭火轮新店外部素材

- 新店素材复用当前租户的 `we7_mall_host`（微擎商城域名），不再读取 `fhl_new_store_request_url`。
- 客户端参照热门商品接口，以商城域名拼接 `/app/index.php`，通过 GET 查询新店，携带 `i=2`、`c=entry`、`a=wxapp`、`do=getTopFixedPriceProducts`、`m=hlmall`、`businessModule=store` 和商圈参数 `region_code`。
- 响应沿用 `status=success`、`data` 数组，每个门店包含 `id`、`name`、`logo`；素材继续随机选取最多 3 家有效门店。

## 饭火轮每日活动红包外部素材

- Provider：`FHL_DAILY_ACTIVITY_COUPON_MINI_PROGRAM`，输出类型为 `MINI_PROGRAM`，每次最多返回 1 条。
- Provider 参数为 `businessRegionCode`（商圈编码）和 `coverImageUrl`（优惠券封面图片）；封面由管理端图片组件选择，不写入外部接口凭据。
- 后端复用当前租户的 `we7_mall_host`，以商城域名拼接 `/app/index.php`，通过 GET 调用 `GetDailyShareCoupon`，携带 `i=2`、`t=0`、`v=4.9.9`、`from=wxapp`、`c=entry`、`a=wxapp`、`m=hlmall`、`businessModule=coupon`、签名和 `region_code`。
- 响应要求 `status=success`；从 `data` 中只取第一条有效优惠券，使用 `id` 生成小程序页面 `hlmall/pages/coupon/receive?scene={id}`，标题取优惠券 `name`，图片取 Provider 的 `coverImageUrl`。

## 企业微信客户朋友圈周期发送

- `POST /admin-api/mp/wecom-moment/schedule/create`：创建周期发送计划。请求包含 `accountId`、`materialGroupId`、`senderUserids`、`dailyTimes`（`HH:mm` 数组，单计划每天可配置多个时间），以及可选 `startDate`、`endDate`。
- `GET /admin-api/mp/wecom-moment/schedule/page`：查询周期发送计划及执行状态。
- `POST /admin-api/mp/wecom-moment/schedule/cancel`：取消尚未结束的周期发送计划。
- 每个到期时间点独立创建一条 `mp_wecom_moment_task` 朋友圈任务；原有 `POST /admin-api/mp/wecom-moment/create` 即时发送接口保持兼容。
- backend Quartz handler `wecomMomentScheduledPushJob` 每 10 分钟扫描执行。图片和链接封面在实际执行时调用朋友圈专用素材上传接口，不复用普通素材上传逻辑。

## 店铺多分账收款人绑定与结算匹配

- `yshop_store_shop.profit_sharing_recipient_id` 继续唯一表示店铺主分账收款人；本系统订单分账与应收应付店铺收款主体只使用该主收款人。
- 店铺可另绑多个非主收款人并标记 `VALID` / `INVALID`；标记仅作关系记录，不改变本系统出账授权，也不影响订单结算管理同步分账状态时按该店铺绑定关系匹配 AdaPay `Member ID`。
- 订单结算管理同步时，主收款人及全部非主收款人均可匹配；按完整 Member ID 匹配，不能唯一解析时不猜测归属。外部账单不含来源渠道时，不推断分账渠道来源。
- `GET /admin-api/store/shop/profit-recipient-bindings` 与 `PUT /admin-api/store/shop/profit-recipient-bindings` 维护绑定；分别使用 `store:shop:query` 和 `store:shop:update` 权限。原单主收款人绑定接口保持兼容。详细 DTO、数据迁移与匹配规则见[店铺多分账收款人绑定与结算匹配契约](feature-docs/2026-11-09-shop-profit-recipient-roles/contract-changes.md)。


### AdaPay 对账单管理：门店快照与筛选

- Charge 明细支持支付ID、商户订单号精确筛选；PaymentConfirm 支持商户支付ID筛选；Div 支持支付对象ID、MemberId 和匹配状态筛选。Div 的支付对象ID可按当前租户应收应付 `payment_id` 批量匹配，状态为 `MATCHED`、`MISSING` 或 NULL（未匹配）。
- 三类明细表冗余 `shop_id`、`shop_name`（迁移 V2026111103）：导入时 Charge 以账单支付ID匹配订单 `transactionId` 取得门店快照，PaymentConfirm 经商户支付ID关联同版本 Charge 继承；Div 以自身支付对象ID直接匹配订单 `transactionId`；分页查询直接读冗余字段，不实时联表。
- 关联只补充展示字段，不改变原始账单、不执行对账判断；未匹配时仍返回原始明细，门店字段为空。查询必须保持租户隔离。

## 活动游戏会员标签与游戏难度、关卡进度回写

- 游戏结束时，按当前租户、会员和游戏代码统计已参与的不同期次，每个期次只计一次；第三关通过期次数 ÷ 参与期次数达到 20%（含）时标为“高手”，否则标为“路人”。暂不设置“菜鸟”；没有游戏标签的会员按“路人”处理。
- 游戏标签枚举位于 `yshop-module-activity-api`，提供稳定代码、显示名称及分类规则，供其他后端模块引用。
- 活动模块通过 `MemberUserApi.replaceUserTagInGroup(userId, groupName, tagName)` 写入会员标签，并通过 `MemberUserApi.getUserTagInGroup` / `getUserTagsInGroup` 按当前租户读取“游戏标签”分组标签；替换仅影响指定分组，保留其他分组标签。
- 游戏标签仅使用同一 `game_code` 的游戏记录；每次终局按不同期次的第三关通过率重新计算，以一个标签替换游戏标签分组内的旧标签。存量标签由迁移 `V2026120405` 按新规则回填，标签定义仅保留“高手”和“路人”。
- 游戏模式活动模板新增 `gameDifficultyConfig`（含“高手”“路人”两种标签对应的 `low` / `medium` / `high` 难度；无标签会员按“路人”匹配；新建模板统一默认 `medium`），生成期次时快照至 `yshop_activity_period_snapshot.game_difficulty_config`；非游戏模式保存时清空。
- `POST /app-api/activity/period/game/start` 读取当前会员的“游戏标签”与期次难度快照，计算并返回实际生效难度 `difficulty`（`low` | `medium` | `high`），不向 C 端暴露会员标签名称；H5 跳转远程游戏时附加 `difficulty` 参数（仅区分第 3 关体验，不改变限时且活动模式下不对玩家展示）。
- 游戏回跳 `returnUrl` 时附加 `gameAttemptId`、`gameOutcome` 及当前关卡完成进度 `gameProgress`（`0~100` 百分比整数；通关固定 `100`，失败且未完成全部目标时最高 `99`）。H5 调用 `POST /app-api/activity/period/game/submit` 上报可选 `gameProgress` 与结果状态；后端将每次关卡尝试的局次、关卡号、开局游戏标签快照、下发难度、生效限时、完成进度及耗时持久化至租户隔离表 `yshop_activity_game_attempt`。游戏标签定义收敛后，存量快照中的 `NEWBIE`、`CLUMSY` 由迁移 `V2026121001` 合并为 `PASSERBY`；该迁移不重算闯关结果，既有 `PASSERBY` / `EXPERT` 保持不变。
- 游戏结算响应新增可选字段 `attemptOutcome`，记录服务端判定的尝试结果。客户端上报通关且超过服务端截止时间时，返回 `attemptOutcome=EXPIRED_FAIL` 和 `levelResult=FAIL`，活动 H5 提示「本关超时，挑战失败」。`levelResult` 继续使用 `PASS` / `FAIL`。旧版响应及历史幂等响应可缺少 `attemptOutcome`，H5 保留原有超时判断作为兼容。
- 管理端报名记录分页 `GET /admin-api/activity/registration/page` 及导出补充返回会员当前游戏标签与最近闯关进度摘要，供后台查看与分析。

## 用户画像商品推荐

- 管理后台 `GET /admin-api/member/recommend-profile/recommendations?userId={id}` 复用 `member:recommend-profile:query` 权限，在当前租户和用户主商圈的已入池商品中按固定画像相似度计算并返回最多 30 条；按分数、销量和商品 ID 稳定排序。首版不调用 LLM、不做回测调参。字段、候选条件、维度权重和解释信息见[用户画像商品推荐契约](feature-docs/2026-12-05-profile-product-recommendations/contract-changes.md)。
- C 端 `GET /app-api/member/recommend-profile/random` 接受可选 `scene`、`businessRegionCode` 和 `count`；`count` 默认为 `1`，范围为 `1~10`。响应类型为推荐商品数组，最多返回 `count` 个不同商品，并从当前用户对应的推荐结果中随机抽取；无候选商品时返回空数组。省略 `count` 时响应仍为单元素数组或空数组。响应项 `MemberRecommendRecommendationRespVO` 包含 `externalShopId`（当前暂取 `yshop_store_shop.shop_code`）。

## 商品画像销量与创建时间

- 商品画像分页、详情响应提供商品 `sales7d`、`sales30d`、店铺 `shopSales7d`、`shopSales30d` 和 `productCreateTime`；原 `salesSnapshot` 仍是入池时累计销量快照。商品和店铺周/月销量分别按滚动近 7×24 小时、30×24 小时的已支付未退款商品件数统计，由每天 02:00 的多租户任务统一重算，过期订单销量随重算清零；店铺销量按订单 `shop_id` 汇总该店所有订单商品明细件数，并在该店商品画像行重复展示。`productCreateTime` 是商品 `create_time`，不承诺等于首次上架时间；完整口径、订单 API 和迁移见[商品画像销量契约](feature-docs/2026-12-05-product-profile-sales/contract-changes.md)。

## 商品画像与全局商品池更新时间

- 商品画像管理端 `GET /admin-api/product/profile/page` 和 `GET /admin-api/product/profile/get` 返回的 `updateTime` 为画像记录最近更新时间，单位为 Unix 毫秒。管理端列表和详情显示该字段，详情同时保留画像生成时间 `generatedAt`。
- 管理端 `GET /admin-api/member/recommend-profile/recommendations/global/pool` 接受 `businessRegionCode` 和可选 `scene`，复用全局池列表的查询权限，返回 `{ updateTime, items }`。时间和列表来自当前租户、商圈及场景的同一份 Redis 缓存。 `updateTime` 为该池最近生成时间，单位为 Unix 毫秒，缓存无时间时为空。 `items` 沿用实时可售过滤，即使为空也可返回池的更新时间。原 `/recommendations/global` 接口继续返回数组。

## 活动浏览记录的用户注册时间

- 活动浏览记录表 `yshop_activity_browse_record` 增加冗余字段 `user_registered_at`，取会员表 `yshop_user.create_time`，用于展示会员账号注册时间；按 `tenant_id` 与 `user_id` 同租户读取。
- 首次记录活动浏览时写入注册时间，已存在的浏览记录不覆盖已保存的值；迁移 `V2026121401` 为现有浏览记录回填注册时间。用户记录不存在时允许该字段为空。
- 管理后台活动浏览分页响应和导出增加 `userRegisteredAt`，列表列名为“用户注册时间”；原 `registeredAt` 仍表示本次活动报名时间，含义不变。详细字段见[活动浏览用户注册时间契约](feature-docs/2026-12-14-activity-browse-registration-time/contract-changes.md)。
