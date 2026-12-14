# 活动浏览用户注册时间契约

## 数据快照

- `yshop_activity_browse_record.user_registered_at` 保存会员账号注册时间，即同租户 `yshop_user.create_time`。
- 首次浏览插入时复制该值；已有浏览记录不随之后的打开覆盖。对存量活动浏览记录通过迁移 `V2026121401` 回填。会员行缺失时字段为空。
- 读取会员来源时同时限定 `tenant_id` 和 `user_id`，避免跨租户读取。

## 管理后台

- `GET /admin-api/activity/browse/page` 与 `GET /admin-api/activity/browse/export` 响应新增可空字段 `userRegisteredAt`。
- 活动浏览列表展示“用户注册时间”；导出列使用同一字段。
- `registeredAt` 继续表示用户报名当前活动的时间，不改变其含义。
