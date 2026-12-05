# 技术设计：商品画像与用户画像（一期）

> 契约与表结构增量见 [contract-changes.md](contract-changes.md)，管理端交互见 [ui-ux-design.md](ui-ux-design.md)。

## 1. 模块影响与依赖边界

| 仓库/模块 | 职责 | 依赖变化 |
|---|---|---|
| `backend/yshop-module-product-api` | 暴露商品画像查询 API 与标准枚举常量（`taxonomy-v1`、`consumption-scene-v1`） | 无新增外部依赖 |
| `backend/yshop-module-product-biz` | 候选商品池参数化筛选、DashScope 商品特征提取、商品画像持久化与 Admin 接口 | 新增 `ProductProfileClient`（复用 `yshop.ai-format` / DashScope 配置） |
| `backend/yshop-module-order-api` | 提供近 N 天有效支付订单及清洗后明细的只读查询 API | 无新增外部依赖 |
| `backend/yshop-module-order-biz` | 实现订单与明细聚合查询（过滤 `paid=1, refund_status=0, deleted=0, price>0`） | 无 |
| `backend/yshop-module-member-biz` | 用户画像参数配置、确定性画像汇总计算、持久化与 Admin 接口 | 新增依赖 `yshop-module-product-api`（已有 `yshop-module-order-api`） |
| `backend/sql/migrations` | 新增画像表、配置表及 `system_menu` 菜单权限脚本 | Flyway 迁移脚本 |
| `admin/` | 新增「商品 → 商品画像」「会员 → 用户画像」两个页面及 API 封装 | 无新增三方依赖 |

## 2. 关键架构决策与权衡

1. **模块归属与解耦**
   - 商品画像归属 `product-biz`，用户画像归属 `member-biz`。`member-biz` 仅通过 `product-api` 与 `order-api` 获取商品画像和订单明细，避免模块间产生循环依赖。
2. **参数化配置持久化**
   - 商品筛选参数（价格区间、销量下限、每店上限、池总量上限等）与用户画像计算参数（统计天数、最小有效订单数、近期订单数及权重等）分别落库到租户级配置表，无记录时按默认值懒初始化，保证多租户隔离且无需重启生效。
3. **LLM 调用与文本配置复用**
   - 一期新建独立轻量客户端（如 `ProductProfileLlmClient`），读取 `yshop.ai-format`（或兜底 `yshop.ai-image.api-key` 若 `ai-format.api-key` 未配置，均走环境变量/现有配置文件，不硬编码新密钥）。
   - 仅在内容指纹（`store_name + store_info + price + taxonomy_version` 的 SHA-256）变更或人工勾选「强制重算」时调用 LLM；输出使用严格 JSON Schema 提示词并做枚举/范围二次校验，校验失败不覆盖已有有效画像。
4. **订单明细噪声明细清洗**
   - 基于 dev 库实测（`ci.is_combo=1` 与 `option_snapshot` 为 0，`ci.price=0` 占比 ~30.9% 为提示语、必选规格、免费小料与套餐子菜），用户画像汇总时显式过滤 `ci.price <= 0` 的行，并可配置最低单品价格阈值（默认 `min_item_price = 0.01`，可按需调至 `8.00` 以过滤低价加料）。
5. **定时任务预留与幂等保护**
   - 在 `product-biz` 与 `member-biz` 中提供无参/租户级任务方法（预留 `@Scheduled` 注释或开关控制，一期默认关闭自动调度），同时使用 Redis 分布式锁（或 `ConcurrentHashMap` 单机防重 + 状态机）防止同一租户并发重复触发筛选/批量生成。

## 3. 核心业务流程

### 3.1 参数化筛选候选商品池
1. 管理员保存或使用当前租户配置（默认：`minPrice=8, maxPrice=30, minSales=10, maxPerShop=5, maxTotal=500`）。
2. 查询 `yshop_store_product`：`deleted=0 AND is_show=1 AND is_combo=0 AND is_single_no_delivery=0 AND price BETWEEN minPrice AND maxPrice AND sales > minSales`。
3. 使用窗口函数（`ROW_NUMBER() OVER (PARTITION BY shop_id ORDER BY sales DESC, id DESC)`）限制每店最多 `maxPerShop` 个，再按 `sales DESC` 截断前 `maxTotal` 个。
4. Upsert 到 `yshop_store_product_profile`（标记 `in_pool = 1`，未本次命中的历史记录置 `in_pool = 0` 但保留已生成的画像特征）；若已有记录且内容指纹未变，保留 `profile_status` 与 `e_*` 字段。

### 3.2 商品画像生成（单个 / 批量）
1. 校验目标商品属于当前租户；计算内容指纹 `content_hash`。
2. 若非强制重算且 `profile_status = SUCCESS` 且 `content_hash` 与 `e_feature_version` 未变，直接跳过。
3. 置状态为 `GENERATING`（或同步执行），调用 DashScope `qwen3.8-flash`（`temperature=0.1`），要求仅输出符合 `taxonomy-v1` 与 `consumption-scene-v1` 的 JSON。
4. 解析并校验：`standard_category`、`standard_ingredients`、`taste_profile`、`price_range`、`consumption_scene` 枚举合法性及 `confidence ∈ [0, 1]`。
5. 成功则更新 `e_*` 字段、`content_hash`、`profile_status = SUCCESS`、`generated_at`；失败则记录 `fail_reason`，若已有历史 `e_*` 数据则保留不清空（仅更新 `fail_reason` 与最近一次失败时间，或状态为 `FAILED` 时前端仍可查看上一版快照）。

### 3.3 用户画像确定性计算
1. 读取租户配置（默认：`windowDays=30, minOrderCount=3, recentOrderCount=3, recentWeight=0.65, historyWeight=0.35`）。
2. 通过 `order-api` 查询近 `windowDays` 天内 `paid=1 AND refund_status=0 AND deleted=0` 订单数 `> minOrderCount` 的用户及其有效订单与明细（过滤 `ci.price <= 0`）。
3. 关联 `product-api` 获取明细商品的 `e_*` 特征；缺失画像的商品跳过维度统计并拉低 `profile_confidence`。
4. 区分最近 `recentOrderCount` 单与更早订单分别聚合各维度频次与权重，加权归一化生成 `preferred_attributes`、`negative_preferences`、`recent_summary` 与 `profile_confidence`，Upsert 到 `yshop_member_recommend_profile`。

## 4. 风险与缓解

- **LLM 输出不稳定或超时**：设置合理超时（如 15s）与单批上限（如每次批量最多 20–50 个商品同步/异步处理），校验失败不覆盖历史有效特征。
- **批量生成耗时**：管理端单次批量勾选建议限制上限（如 ≤ 50 条）或后端分批处理并返回成功/跳过/失败计数，避免 HTTP 请求超时。
- **与现有会员画像冲突**：`admin/src/views/member/userProfile` 已用于企微会员画像，本次新页面命名为 `recommendProfile`（路由与组件名独立），避免命名与权限冲突。
