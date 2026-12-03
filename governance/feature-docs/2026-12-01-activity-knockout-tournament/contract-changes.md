# 活动游戏淘汰赛契约变更

## 管理端活动模板

现有 `/admin-api/activity/template/create`、`update`、`get`、`page` 扩展以下字段，权限继续沿用 `activity:template:create/update/query`：

| 字段 | 类型 | 说明 |
|---|---|---|
| `gamePlayType` | `LEVEL \| KNOCKOUT` | 仅 `drawMode=3` 可使用；缺失按 `LEVEL` 兼容 |
| `cycleType` | integer | 保留既有按天/按周编码；新增自定义编码 |
| `customRegistrationStartAt` / `customRegistrationEndAt` | datetime nullable | 旧模板自定义日期兼容字段；新模板可不填，期次起止时间在生成期次时提交 |
| `knockoutStageConfigs` | array | `KNOCKOUT` 必填；包含 `ROUND_OF_128/64/32/16/8/4/FINAL` 七个阶段键、每人基础机会和阶段开放时长；不含奖品 |
| `knockoutPrizePlan` | array | 在活动奖品步骤按晋级结果映射奖品；包含各标准阶段晋级奖励和独立 `CHAMPION` 奖品，不包含资格轮奖励 |
| `knockoutMaxEntrants` | integer | 固定为 128；报名可超过该值，截止后按历史成绩筛选入围名单 |
| `knockoutInviteChanceLimit` | integer | 单个参赛者本期通过邀请奖励获得的额外游戏次数上限；0 表示关闭邀请机会奖励。只统计邀请人/被邀请人奖励次数，不含每阶段基础机会 |

自定义周期模板 create/update 中起止字段可同时为空或同时提供；只提供一个字段、或开始不早于截止时拒绝。生成期次接口为 `POST /admin-api/activity/period/generate?templateId={id}&occurrence=1&registrationStartTime={yyyy-MM-dd HH:mm:ss}&registrationEndTime={yyyy-MM-dd HH:mm:ss}`；自定义周期需要有效起止时间，新管理端在生成期次对话框提交。旧客户端未传起止时间时，仅当模板保存了兼容日期才可生成。相同模板/日期重复生成且时间相同时幂等返回原期次；同日期传不同时间返回期次日期冲突错误。按天/按周继续使用现有每日/每周规则。期次快照固化实际报名时间。阶段截止时间由阶段实际开放时间加配置时长计算。新模板阶段键为 `ROUND_OF_128/64/32/16/8/4/FINAL`；非 2 的幂人数按向上补齐后的首轮键编排（10 人使用 `ROUND_OF_16`，6 人轮空），本期人数不足时未启用阶段不创建。历史期次中已保存的 `QUALIFIER` 阶段和奖励键继续按原快照展示与结算。请求不支持 `drawMode!=3` 携带非默认淘汰赛配置。

报名截止后锁定有效报名者。若超过 128 人，按同租户、同游戏、当前期次前有效历史期次的个人最好成绩排名，通关关数降序、对应耗时升序，仍相同随机；无历史成绩者排在有历史成绩者之后并在其内部随机。排名及结果冻结到期次。非 2 的幂人数直接生成向上补齐的首轮：例如 10 人进入 `16→8` 阶段，随机安排 4 人进行 2 场对阵、6 人轮空；轮空者自动晋级，和胜者组成 8 强。奖品配置在活动奖品步骤中按晋级结果设置，并按最大获奖人数校验；后端校验 `prizeId` 属于当前租户、有效且份数足够；失败返回字段级业务错误，包括阶段键/奖励键和字段路径。

邀请奖励字段沿用现有 `inviteRewardEnabled`、`inviterChanceEnabled/count`、`inviteeChanceEnabled/count`、`gameInviteTimeEnabled`、`gameInviteTimeReferralCount`、`gameInviteTimeBonusSeconds`、`gameInviteTimeMaxBonusSeconds`、`gameInviteTimeNewcomerOnly`。这些配置在 `KNOCKOUT` 模式下复用同一推荐关系和有效报名规则；邀请额外机会复用 `drawChances/drawChancesUsed`，淘汰赛报名时该余额初始化为 0；游戏加时只改每次挑战的第三关时间，不改轮次截止时间。

## 用户端活动详情与游戏挑战

### 期次详情

`GET /app-api/activity/period/detail` 与 `/latest` 响应增加：

- `gamePlayType`：`LEVEL` 或 `KNOCKOUT`，旧期次缺失按 `LEVEL`。
- `knockoutStageConfigs`：淘汰赛公开阶段规则摘要（阶段键、开放时长、基础机会数）；实际截止时间在阶段开放后可查询。
- `knockoutPrizePlan`：晋级结果和冠军奖品名称/图片摘要；不包含尚未产生的对阵和用户资料。
- `knockoutMaxEntrants`：最多入围人数（128）。
- `registrationStartAt` / `registrationEndAt`：该期实际报名起止日期时间。
- `knockoutInviteChanceLimit`：淘汰赛邀请额外次数上限；旧期次返回 `0`。

自定义报名周期在活动详情返回完整 `registrationStartAt`、`registrationEndAt`。现有邀请加时字段继续返回；淘汰赛邀请机会继续通过既有 `drawChances`、`drawChancesUsed` 和 `remainingDrawChances` 返回，不增加专用响应字段。

### 个人赛程

新增登录接口：`GET /app-api/activity/period/knockout/my-schedule?periodId={id}`。按登录用户查当前租户有效报名；响应包括赛事状态、当前轮次、每轮个人赛果、本人对阵状态、对手微信昵称、截止时间、成绩和机会余额。对手微信昵称取企业微信客户联系人同步资料中的 `name`（外部联系人微信昵称）；无匹配联系人或昵称为空时显示“微信用户”，不得退回会员昵称、手机号或外部联系人 ID。接口不返回对手用户 ID、报名 ID、联系方式或其他对阵的私有信息。

报名人数超过 128 且报名尚未截止时，响应可包含暂排名 `qualificationRank`、当前有效报名人数 `qualificationPopulation`、上限 `qualificationLimit`、历史最好成绩及 `qualificationStatus=PROVISIONAL`；这些字段只作提示。截止后返回冻结的正式排名、入围状态和最终历史成绩；未入围者不返回对阵。

### 游戏挑战接口

- 复用 `POST /app-api/activity/period/game/start` 和 `/game/submit`，不接受客户端提交 `matchId`、胜者 ID、成绩或耗时。
- 在 `gamePlayType=KNOCKOUT` 时，服务端由当前登录用户和 `periodId` 解析当前开放的唯一对阵。`start` 校验轮次窗口并原子消耗基础或邀请机会；进行中挑战重试恢复现有会话。
- 响应增加 `gamePlayType`、本次 `challengeId`、`chanceSource`、本轮剩余基础机会和剩余邀请机会。`submit` 继续使用现有 `requestId` 幂等，返回该局结果与本人最佳成绩；对阵未锁定时状态保持 `IN_PROGRESS`（H5 文案“进行中”）。
- 结果 DTO 只在对阵锁定后返回胜负、晋级/淘汰/弃权结果及双方可展示成绩；进行中时不暴露对手实时成绩。

## 管理端期次赛程查询

新增只读接口 `GET /admin-api/activity/period/knockout/matches`，参数包括 `periodId`、可选 `stageKey`、可选状态和分页参数。返回轮次、对阵双方微信昵称、轮空、当前状态、最佳成绩、胜者/结果原因、奖励发放/兑奖状态。昵称取企业微信客户联系人同步资料中的 `name`；缺失时使用“微信用户”，不得回退到会员昵称、手机号或外部联系人 ID。接口复用活动期次查询权限及现有商圈/部门数据权限，所有查询显式限定 `tenant_id` 和 `period_id`。

奖励发放异常使用现有错误/重试工作流；接口不得提供手工修改胜者或重排赛程操作。

## 数据库

在 `backend/sql/migrations/` 增加一条高于当前最高版本的 Flyway 迁移（当前设计基线建议 `V2026120102__activity_knockout_tournament.sql`，实现前需重新检查版本）：

1. 模板已有的自定义报名日期字段保留为 nullable 兼容字段；新模板无需填写，期次快照保存生成期次时确定的报名时间。`yshop_activity_template` 与 `yshop_activity_period_snapshot` 还包括 `game_play_type`（默认 `LEVEL`）、`knockout_stage_configs`、`knockout_prize_plan`、`knockout_max_entrants`（128）和 `knockout_invite_chance_limit`（默认 `0`）。快照写入完整阶段规则和奖品方案。
2. 复用 `yshop_activity_registration.draw_chances/draw_chances_used` 管理邀请奖励机会，不新增淘汰赛邀请机会计数字段；淘汰赛报名时余额初始化为 `0`，邀请奖励按 `knockoutInviteChanceLimit` 原子封顶。每轮基础机会按该阶段 `knockout_challenge` 记录统计，与邀请机会余额分开。
3. `yshop_activity_game_attempt` 增加可空 `knockout_challenge_id`，逐关游戏记录可追溯到一次淘汰赛完整挑战。
4. `yshop_activity_winner` 增加奖励来源类型/来源 ID，并对非空淘汰赛来源建立唯一约束；每个晋级参赛条目至多一份本轮奖励。
5. 新建 `yshop_activity_knockout_round`、`_match`、`_entry`、`_challenge` 及入围排名快照（或等效 entry 资格字段）。每表均含 `tenant_id`、必要的 `period_id`、创建/更新时间；字符列显式 `utf8mb4` / `utf8mb4_0900_ai_ci`。轮次表包含阶段键、阶段类型、人数、开放时间和截止时间；资格记录包含历史排名、历史成绩来源、入围状态和稳定随机结果。为期次/轮次状态和截止扫描、轮次对阵序号、对阵参赛者、挑战唯一标识增加查询/唯一索引。

迁移仅新增字段和表，不修改历史值。应用回滚保留淘汰赛赛程、得分和中奖记录；不随应用回滚删除已部署迁移或历史派奖信息。

## 幂等与并发

- 报名截止锁定期次，唯一的 `(period_id, round_no, match_no)` 和 `(match_id, registration_id)` 阻止重复赛程/参赛条目。
- 开始挑战锁定报名与 entry，按基础机会优先、邀请机会其次原子扣减；挑战 ID、逐关 `requestId` 唯一，重复请求返回先前结果。
- 对阵结算锁定 match；胜者、随机平局结果和 `resolved_at` 一次写入。轮次推进锁定 round 并按状态条件从 `OPEN` 变为 `FINISHED`。
- 奖励来源唯一约束与库存原子更新保证一人每轮最多获奖一次。异常奖品保留待重试状态，不重开奖、不撤销晋级。
- 截止有效性以服务端关卡挑战最终提交时间 `<= deadlineAt` 为准；超过本轮截止的新挑战拒绝开始，截止后已开始但未提交的游戏不参与有效成绩。

## 权限与兼容

- 用户接口均使用现有 H5 ticket/access token 和 `@PreAuthenticated`；管理端复用现有活动权限。
- 多租户读取必须带当前 `TenantContext`，每个 ID 同时校验 period、registration、match 和 tenant 归属；后台查询再执行商圈/部门数据范围。
- 旧模板、旧快照和旧报名都默认为 `gamePlayType=LEVEL`；现有邀请次数、第三关加时、整期闯关排行榜、中奖/兑奖结果字段保持原语义。
- 不改变 `/app-api/activity/period/my-result` 既有开奖/抽奖/闯关语义；淘汰赛个人赛程由新增接口返回，奖励记录仍出现在现有中奖明细中。
