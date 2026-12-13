# 活动浏览记录契约变更

## App API

统一前缀 `/app-api/activity`。所有接口要求当前用户登录，使用当前租户上下文；禁止客户端传入 `tenantId`、`userId` 或其他用户身份标识。

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | `/period/view-record` | 活动详情成功加载后记录一次打开；请求含 `periodId` |

请求示例：

```json
{"periodId":123}
```

接口仅返回成功标识，不向客户端暴露其他用户的浏览数据。该统计允许因网络重试和请求失败出现少量偏差，不维护逐次打开的幂等明细。

现有 `GET /app-api/activity/period/eligibility?periodId={id}` 在成功完成资格检查后，若当前用户已存在该期浏览汇总，则同步更新其中的资格结果；不因单独资格查询创建浏览记录。其响应语义保持不变。

## Admin API

统一前缀 `/admin-api/activity/browse`，复用现有 `CommonResult`、分页响应和导出约定。

| 方法 | 路径 | 权限 | 说明 |
|---|---|---|---|
| GET | `/page` | `activity:browse:query` | 按期次、用户、报名状态和资格状态分页查询 |
| GET | `/export` | `activity:browse:export` | 导出当前筛选范围的浏览汇总 |

分页响应字段：

| 字段 | 类型 | 说明 |
|---|---|---|
| `periodId` | Long | 活动期次 ID |
| `userId` | Long | 会员用户 ID |
| `userNickname` | String? | 会员昵称 |
| `viewCount` | Long | 打开次数 |
| `firstViewedAt` | LocalDateTime | 首次打开时间 |
| `lastViewedAt` | LocalDateTime | 最近打开时间 |
| `eligibilityStatus` | Enum | `PASSED`、`FAILED`、`UNCHECKED` |
| `conditionResults` | Array | 条件标识、名称、通过状态和安全失败说明 |
| `registrationStatus` | Enum | `REGISTERED`、`NOT_REGISTERED`、`UNKNOWN` |
| `registrationId` | Long? | 有效报名记录 ID |
| `registeredAt` | LocalDateTime? | 报名时间 |
| `finalizedAt` | LocalDateTime? | 报名状态和资格结果冻结时间 |

`UNKNOWN` 仅用于报名截止前尚未冻结的记录；冻结后未报名为 `NOT_REGISTERED`。资格状态为 `UNCHECKED` 时 `conditionResults` 为空。期次报名截止时间之后，条件和报名字段读取冻结快照；打开次数仍可递增至期次结束。

## Database

新增活动浏览汇总表，建议名 `yshop_activity_browse_record`。唯一键为 `(tenant_id, period_id, user_id)`；管理端只展示该表的一行用户汇总，不保存逐次浏览详情。

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | BIGINT | 主键 |
| `tenant_id` | BIGINT | 当前租户 |
| `period_id` | BIGINT | 活动期次 |
| `user_id` | BIGINT | 当前登录会员 |
| `view_count` | BIGINT | 打开次数，初始为 1 |
| `first_viewed_at` | DATETIME | 首次打开时间 |
| `last_viewed_at` | DATETIME | 最近打开时间 |
| `eligibility_status` | VARCHAR(16) | `PASSED` / `FAILED` / `UNCHECKED` |
| `condition_results` | JSON | 安全的条件结果快照 |
| `registration_id` | BIGINT NULL | 有效报名关联 |
| `registration_status` | VARCHAR(20) | `REGISTERED` / `NOT_REGISTERED` / `UNKNOWN` |
| `registered_at` | DATETIME NULL | 报名时间 |
| `finalized_at` | DATETIME NULL | 截止时冻结时间 |
| `create_time` / `update_time` | DATETIME | 基类审计字段 |
| `creator` / `updater` | VARCHAR(64) | 基类审计字段 |
| `deleted` | BIT | 逻辑删除标记 |

表字符集和排序规则显式使用 `utf8mb4` / `utf8mb4_0900_ai_ci`。增加唯一索引 `(tenant_id, period_id, user_id)` 和查询索引 `(tenant_id, period_id, last_viewed_at)`。迁移使用 Flyway，版本号需在实现阶段基于当时最高版本确定。


## Permission and Data Scope

- App API 必须从登录上下文取得 `userId` 和 `tenantId`，并验证期次属于当前租户。
- Admin API 使用独立的活动浏览查询/导出权限码；查询期次时复用活动期次现有部门/商圈数据权限。
- 会员昵称通过现有会员 API 批量补齐；不得以客户端提供的昵称、用户 ID 或 tenant ID 作为可信字段。
- 条件结果仅含可供运营查看的描述；不包含外部用户 ID、群/标签内部 ID、认证信息或堆栈。

## Cross-Repository Changes

- `backend`：新增 App 浏览记录写入、后台分页/导出、Flyway 表迁移及权限菜单。
- `h5`、`miniapp`：活动详情成功加载后调用记录接口；资格查询由现有调用链更新汇总资格结果。
- `admin`：增加活动浏览页、筛选、条件明细和导出。
