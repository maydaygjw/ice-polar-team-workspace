# 活动游戏邀请加时契约

## 管理端模板

活动模板保存三个可选非负整数：`gameInviteTimeReferralCount`（每达到多少个有效邀请报名）、`gameInviteTimeBonusSeconds`（每档增加秒数）、`gameInviteTimeMaxBonusSeconds`（累计加时上限），以及一个可选布尔开关：`gameInviteTimeNewcomerOnly`（是否仅限活动新人，默认 `false`）。仅 `drawMode=3` 生效。旧模板和任意整数项缺失/为 0 时视为关闭。建议范围：邀请人数 1–10000、每档秒数 1–3600、上限 1–3600；关闭时允许均为 0。模板字段在创建、更新、详情及分页接口中使用相同名称。

## 期次快照及开局

生成期次时将四项配置写入 `yshop_activity_period_snapshot`（含 `game_invite_time_newcomer_only`，缺失时按 `false` 处理），模板更新不回写已生成期次。有效邀请人数是同一租户、同一期次中 `referrer_user_id` 等于当前玩家且 `status=1` 的报名记录数；当快照 `game_invite_time_newcomer_only=true` 时，额外限定 `activity_newcomer=1`（活动新人），为 `false` 或缺失时保持原语义。新增时长为 `min(floor(有效邀请人数 / gameInviteTimeReferralCount) * gameInviteTimeBonusSeconds, gameInviteTimeMaxBonusSeconds)`。该数仅用于第 3 关；不改变第 1、2 关基础时长。

`POST /app-api/activity/period/game/start` 响应继续使用 `levelTimeouts`，其中第三项是第 3 关基础时长加本用户本期邀请加时。服务端创建第 3 关 `activeAttempt.deadlineAt` 时也使用同一计算结果并保留原有宽限时间。其他响应字段、关卡提交和游戏配置管理接口保持不变。

## 用户端详情、结果与 H5 展示

- `GET /app-api/activity/period/detail` 与 `GET /app-api/activity/period/latest`（`AppActivityPeriodDetailRespVO`）返回期次快照的四项只读配置：`gameInviteTimeReferralCount`（默认 `0`）、`gameInviteTimeBonusSeconds`（默认 `0`）、`gameInviteTimeMaxBonusSeconds`（默认 `0`）与 `gameInviteTimeNewcomerOnly`（默认 `false`）。
- `GET /app-api/activity/period/my-result`（`AppActivityMyResultRespVO`）新增只读可选整数 `gameInviteTimeValidReferralCount`：仅当 `drawMode=3`、当前用户已报名且期次快照启用了邀请加时（`referralCount > 0 && bonusSeconds > 0 && maxBonusSeconds > 0`）时填充；按当前租户、当前期次统计有效邀请人数（`status=1`，当 `gameInviteTimeNewcomerOnly=true` 时额外限定 `activity_newcomer=1`），与 `ActivityGameServiceImpl` 口径一致，未启用时返回 `null`。
- H5 仅在游戏模式（`drawMode=3`）、期次开启了推荐加时、且用户第二关未过（`gameStatus=2 && gameHighestPassedLevel=1`）跳转到领奖结果页（`winner-result`）时，展示“邀请好友加时间”卡片及当前有效邀请加时进度。

## 数据库

Flyway 迁移在模板表和期次快照表分别新增三项整数列（默认 0）和布尔列 `game_invite_time_newcomer_only`（默认 `0`）；不新增表。所有邀请人数统计限定当前租户和当前期次。
