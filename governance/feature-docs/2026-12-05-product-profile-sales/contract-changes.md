# 商品画像销量与商品创建时间

## 管理端契约

- `GET /admin-api/product/profile/page` 与 `GET /admin-api/product/profile/get` 响应新增 `sales7d`、`sales30d`、`productCreateTime`。
- 管理端列表展示近 7 天销量、近 30 天销量和商品创建时间。`productCreateTime` 来自商品记录 `create_time`；当前系统没有首次上架时间字段，因此不得将其标记为真实首次上架时间。
- 候选池仍保留原 `salesSnapshot`，表示商品筛选/入池时商品主表的累计销量快照，不代表近 7/30 天销量。

## 统计口径与定时任务

- `sales7d` / `sales30d` 分别为最近滚动 7×24 小时 / 30×24 小时内商品订单明细件数之和，按订单支付时间 `pay_time` 归属。
- 只计入 `paid=1`、`refund_status=0`、未删除订单；销量为购物明细 `number` 之和。订单模块在当前租户上下文内提供按商品聚合的查询 API。
- 新增每日 02:00（Asia/Shanghai）租户任务，逐租户全量重算近 7/30 天销量并写回当前租户商品画像记录；没有命中销量的商品明确更新为 0。全量重算用于自然移除滚出窗口的历史销量，任务可幂等重跑。
- 新增画像表字段迁移与定时任务 `infra_job` 配置迁移，数据库迁移按独立 Flyway 脚本交付。

## 内部模块 API

- `yshop-module-order-api` 新增通用的商品销量聚合查询 DTO/API，按当前租户返回两个支付时间窗口内每个商品的商品件数汇总；不接受调用方传入租户 ID。
