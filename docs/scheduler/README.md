# 定时任务清单与参数说明

本文档梳理当前 `backend` 工程中所有实现 `JobHandler` 的 Quartz 定时任务（共 **24 个**）、支持的处理器参数格式，以及任务日志开关与保留策略。

> 核对范围：基于 `backend` 源码中全部 `implements JobHandler` 的 Spring Bean，以及 `2026-12-26` 查询到的 `dev` 环境 `infra_job` 表注册状态（含本次新增迁移脚本 `V2026122601__infra_job_log_settings.sql`）。

---

## 一、通用机制与日志策略

### 1. 日志记录优先级（全局开关 + 任务级开关）

1. **全局开关**：系统参数 `infra.job-log.enabled`（表 `infra_config`）。仅当值为 `true`（忽略大小写）时允许写入 `infra_job_log`；为 `false` 或缺失时**全局不记录任何任务日志**，不影响任务本身调度执行。
2. **任务级开关**：表 `infra_job.log_enabled`（默认 `1` 开启）。在全局开关开启的前提下，关闭某高频任务的开关可单独停止记录该任务日志。
3. **日志保留天数**：表 `infra_job.log_retention_days`（默认 `14` 天）。**`0` 表示永不清理**；由 `jobLogCleanJob` 按各任务自身配置分批物理删除过期日志，已不存在/已删除任务的残留日志按默认 14 天清理。

> 修改上述配置均实时查库生效，无需重启服务。新增/修改 `infra_job` 记录（如数据库迁移插入）后，需在管理后台 **定时任务** 页面点击一次 **「同步任务」** 才能注册到 Quartz。

### 2. 多租户标注

- `@TenantJob`：由框架自动按租户列表逐租户执行，执行期间 `TenantContextHolder` 持有当前租户 ID。
- `@TenantIgnore`：忽略租户上下文，全局执行一次。
- 无标注：不绑定租户维度（如基础设施类任务）。

---

## 二、通用任务参数格式（租户 + 商圈）

当前所有**支持 `handlerParam` 的 5 个任务**均采用相同的「租户 + 商圈代码」参数格式（见 `TenantRegionParamUtils.parseTenantRegionCodes`；`takeoutReceivablePayableDailyJob` 内联了等价解析逻辑）：

```text
租户ID:商圈代码,商圈代码,租户ID:商圈代码
```

### 规则与示例

| 参数写法 | 含义 |
|---|---|
| 留空 / 空白 | 对**所有租户**、各租户下的**全部有效商圈/店铺**执行 |
| `158:` | 仅对租户 `158` 的**全部有效商圈/店铺**执行；其他租户跳过 |
| `158:REGION_A` | 仅对租户 `158` 的商圈 `REGION_A` 执行 |
| `158:REGION_A,REGION_B` | 仅对租户 `158` 的商圈 `REGION_A` 和 `REGION_B` 执行 |
| `158:REGION_A,REGION_B,160:REGION_C` | 对租户 `158` 的 `REGION_A`/`REGION_B`，以及租户 `160` 的 `REGION_C` 执行；其他租户跳过 |

校验规则：
- 租户 ID 必须为大于 `0` 的整数。
- 每个商圈代码前必须已通过 `租户ID:` 指定所属租户。
- 同一租户下的重复商圈代码会自动去重。

---

## 三、全量定时任务清单

### 1. 基础设施与系统（`infra` / `system`）

| handlerName | 类名 | 租户模式 | 支持参数 | 建议/常见 Cron | 说明 |
|---|---|---|---|---|---|
| `jobLogCleanJob` | `JobLogCleanJob` | `@TenantIgnore` | 否 | `0 0 2 * * ?` | 按各任务 `infra_job.log_retention_days` 分批物理删除过期 `infra_job_log`；`0` 永不清理；已删除任务的残留日志按 14 天清理（每批 100 条）。由迁移 `V2026122601` 注册 |
| `accessLogCleanJob` | `AccessLogCleanJob` | `@TenantIgnore` | 否 | 未在 dev 注册 | 物理删除超过 **14 天**的 API 访问日志（固定每批 100 条） |
| `errorLogCleanJob` | `ErrorLogCleanJob` | `@TenantIgnore` | 否 | 未在 dev 注册 | 物理删除超过 **14 天**的 API 错误日志（固定每批 100 条） |
| `redisPendingMessageResendQuartzJob` | `RedisPendingMessageResendQuartzJob` | 无标注 | 否 | `35 * * * * ?` | 扫描并重试 Redis Stream Pending 消息（高频任务，可按需关闭调度日志） |
| `demoJob` | `DemoJob` | `@TenantJob` | 否 | `0 0 * * * ?` | 示例任务：查询当前租户管理员用户数量 |

### 2. 支付与结算（`pay`）

| handlerName | 类名 | 租户模式 | 支持参数 | 建议/常见 Cron | 说明 |
|---|---|---|---|---|---|
| `takeoutReceivablePayableDailyJob` | `TakeoutReceivablePayableDailyJob` | `@TenantJob` | **是**（租户:商圈） | `0 10 3 * * ?` | 按前一自然日服务日期扫描**外卖和家政服务**（`TAKEOUT`、`SITE`）可结算订单，生成应收应付记录 |
| `settlementStatusDailyJob` | `SettlementStatusDailyJob` | `@TenantJob` | **是**（租户:商圈） | `0 30 3 * * ?` | 按前一日支付日期扫描 AdaPay 已支付订单（`REFUND_STATUS_0` / `REFUND_STATUS_3`），同步外部结算状态 |
| `profitSharingIncomeDailySyncJob` | `ProfitSharingIncomeDailySyncJob` | `@TenantJob` | **是**（租户:商圈） | `0 0 5 * * ?` | 每日凌晨按前一自然日重建所选店铺的收入报表日报投影（带 Redis 分布式锁 `pay:store-income-report:sync:{tenantId}:{shopId}`） |
| `profitRecipientSettlementJob` | `ProfitRecipientSettlementJob` | `@TenantJob` | 否 | `0 30 2 * * ?` | 每日拉取前一日（`Asia/Shanghai`）所有分账收款人（含平台商户）的 AdaPay 结算明细；未配置 AdaPay 的租户自动跳过 |
| `adapayReconciliationJob` | `AdapayReconciliationJob` | `@TenantJob` | 否 | 建议 `0 0 2 * * ?`（未在 dev 注册） | AdaPay 日终统一对账（前一日），下载账单 ZIP 执行支付 → 分账确认 → 角色金额三阶段匹配 |
| `profitSharingSettlementJob` | `ProfitSharingSettlementJob` | `@TenantJob` | 否 | 建议 `0 5 0 * * ?`（未在 dev 注册） | AdaPay 分账结算日终任务，每批 100 条处理待结算记录，失败时尝试回退 |

### 3. 门店与商品（`store` / `product`）

| handlerName | 类名 | 租户模式 | 支持参数 | 建议/常见 Cron | 说明 |
|---|---|---|---|---|---|
| `revenueJob` | `RevenueJob` | `@TenantJob` | 否 | `0 0 0 * * ?` | 店铺收入每日结算任务，扫描未完成普通订单收入记录并更新店铺余额与完成状态 |
| `productProfileCalculateJob` | `ProductProfileCalculateJob` | `@TenantJob` | **是**（租户:商圈） | `0 30 2 * * ?` | 筛选商品池并调用 LLM 生成商品画像（未配置 LLM 时仅入池、跳过提取；每批 50 个商品） |
| `productProfileSalesRefreshJob` | `ProductProfileSalesRefreshJob` | `@TenantJob` | 否 | `0 0 4 * * ?` | 每日刷新商品画像中商品与所属店铺的近 7/30 天销量 |

### 4. 会员画像（`member`）

| handlerName | 类名 | 租户模式 | 支持参数 | 建议/常见 Cron | 说明 |
|---|---|---|---|---|---|
| `memberRecommendProfileJob` | `MemberRecommendProfileJob` | `@TenantJob` | **是**（租户:商圈） | `0 0 3 * * ?` | 重算用户推荐偏好画像，并刷新对应商圈用户在 Redis 中的推荐商品缓存与冷启动推荐池 |
| `memberUserProfileStageJob` | `MemberUserProfileStageJob` | `@TenantJob` | 否 | `0 0 3 * * ?` | 计算待处理用户画像阶段，并刷新匹配的企业微信客户 ID |

### 5. 公众号 / 企业微信（`mp`）

| handlerName | 类名 | 租户模式 | 支持参数 | 建议/常见 Cron | 说明 |
|---|---|---|---|---|---|
| `privatePromoteJob` | `PrivatePromoteJob` | `@TenantJob` | 否 | `0 0 10 * * ?` | 私域热门商品推送 |
| `wecomCustomerGroupScheduledPushJob` | `WecomCustomerGroupScheduledPushJob` | `@TenantJob` | 否 | `0 */5 * * * ?` | 企业微信客户群定时推送扫描（高频任务，可按需关闭调度日志） |
| `wecomMomentScheduledPushJob` | `WecomMomentScheduledPushJob` | `@TenantJob` | 否 | `0 */10 * * * ?` | 企业微信客户朋友圈周期发送扫描（高频任务，可按需关闭调度日志） |
| `wecomCustomerContactMemberMatchJob` | `WecomCustomerContactMemberMatchJob` | `@TenantJob` | 否 | `0 0 0 * * ?`（代码注释建议每 10 分钟） | 企业微信客户联系人会员关联重试 |

### 6. 活动与竞价排名（`activity` / `bidrank`）

| handlerName | 类名 | 租户模式 | 支持参数 | 建议/常见 Cron | 说明 |
|---|---|---|---|---|---|
| `activityStatusJob` | `ActivityStatusJob` | `@TenantJob` | 否 | `0 */5 * * * ?` | 活动报名状态开放扫描及淘汰赛到期流程推进（高频任务，可按需关闭调度日志） |
| `activityDrawJob` | `ActivityDrawJob` | `@TenantJob` | 否 | 未在 dev 注册 | 活动到期开奖扫描 |
| `bidCycleScheduleJob` | `BidCycleScheduleJob` | `@TenantJob` | 否 | 未在 dev 注册 | 竞价周期同步，确保当前周期存在 |
| `bidRankSettleJob` | `BidRankSettleJob` | `@TenantJob` | 否 | 未在 dev 注册 | 竞价周期结算：标记中标店铺并更新排序，未中标/预付未成单订单自动退款或作废 |

---

## 四、高频任务日志建议

以下任务触发频率较高（1~10 分钟一次），在全局日志开关 `infra.job-log.enabled = true` 时，建议在后台「定时任务」编辑页面将 **「记录调度日志」** 设为关闭，或将 **「日志保留天数」** 调小（如 `3` 天），避免 `infra_job_log` 快速膨胀：

- `redisPendingMessageResendQuartzJob`（每分钟）
- `activityStatusJob`（每 5 分钟）
- `wecomCustomerGroupScheduledPushJob`（每 5 分钟）
- `wecomMomentScheduledPushJob`（每 10 分钟）
