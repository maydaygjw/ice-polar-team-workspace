# 契约变更：商品画像与用户画像（一期）

## 1. API 契约（Admin 管理端）

统一前缀：`/admin-api`，鉴权遵循现有管理端 `@PreAuthorize("@ss.hasPermission(...)")` 与多租户拦截。

### 1.1 商品画像管理（`product/profile`）

| 方法与路径 | 权限标识 | 说明 |
|---|---|---|
| `GET /product/profile/config` | `product:profile:query` | 获取当前租户商品筛选参数配置（无记录返回默认值） |
| `PUT /product/profile/config` | `product:profile:config` | 保存商品筛选参数配置 |
| `POST /product/profile/screen` | `product:profile:screen` | 按配置（支持请求体临时覆盖）执行历史商品筛选入池，返回 `{ totalMatched, newlyAdded, updated }` |
| `GET /product/profile/page` | `product:profile:query` | 分页查询商品画像列表（支持 `shopId`、`storeName`、`inPool`、`profileStatus`、`eStandardCategory`） |
| `GET /product/profile/get?id={id}` | `product:profile:query` | 获取单条商品画像详情 |
| `POST /product/profile/generate` | `product:profile:generate` | 为单个或批量商品生成画像（参数：`productIds: Long[]`, `force: Boolean`），返回 `{ successCount, skipCount, failCount, failures }` |

### 1.2 用户画像管理（`member/recommend-profile`）

| 方法与路径 | 权限标识 | 说明 |
|---|---|---|
| `GET /member/recommend-profile/config` | `member:recommend-profile:query` | 获取当前租户用户画像计算参数配置 |
| `PUT /member/recommend-profile/config` | `member:recommend-profile:config` | 保存用户画像计算参数配置 |
| `POST /member/recommend-profile/recalculate` | `member:recommend-profile:recalculate` | 手动触发用户画像重算（支持可选 `userIds: Long[]` 指定用户或全量达标用户），返回 `{ processedUsers, updatedUsers, skippedUsers }` |
| `GET /member/recommend-profile/page` | `member:recommend-profile:query` | 分页查询用户画像列表（支持 `userId`、`nickname`、`minOrderCount`） |
| `GET /member/recommend-profile/get?id={id}` | `member:recommend-profile:query` | 获取用户画像详情（含 `preferredAttributes`、`recentSummary` 与完整画像 JSON） |

## 2. 跨模块内部 API（`backend/`）

- `yshop-module-product-api`：新增 `ProductProfileApi`（`Map<Long, ProductProfileDTO> getProfileMapByProductIds(Collection<Long> productIds)`）。
- `yshop-module-order-api`：新增 `OrderProfileQueryApi`（查询指定时间窗口内有效支付订单数达标的用户及其有效订单商品明细，已过滤 `paid=1, refund_status=0, deleted=0, ci.price > minItemPrice`）。

## 3. 数据库增量（`backend/sql/migrations/`）

新增迁移脚本（按时间戳顺序，如 `V2026120401__product_user_profiling.sql`）：

1. **`yshop_store_product_profile_config`**（商品筛选参数配置表）
   - 核心字段：`id`, `tenant_id` (UNIQUE), `min_price` (默认 `8.00`), `max_price` (默认 `30.00`), `min_sales` (默认 `10`), `max_per_shop` (默认 `5`), `max_total` (默认 `500`), `taxonomy_version` (默认 `'taxonomy-v1'`), `creator`, `create_time`, `updater`, `update_time`, `deleted`。
2. **`yshop_store_product_profile`**（商品候选池与画像表）
   - 核心字段：`id`, `tenant_id`, `product_id` (与 `tenant_id` 唯一索引), `shop_id`, `store_name`, `single_price`, `sales_snapshot`, `in_pool` (`tinyint`, 1=当前在池 0=历史移出), `profile_status` (`0=未生成, 1=已生成, 2=生成失败`), `content_hash`, `e_standard_category`, `e_standard_ingredients` (`json`/`text`), `e_taste_profile` (`json`/`text`), `e_price_range`, `e_consumption_scene` (`json`/`text`), `e_feature_confidence` (`decimal(4,3)`), `e_feature_version`, `raw_eval_json` (`text`), `fail_reason`, `screened_at`, `generated_at`, 审计字段及 `deleted`。
   - 索引：`uk_tenant_product (tenant_id, product_id)`、`idx_tenant_pool_status (tenant_id, in_pool, profile_status)`。
3. **`yshop_member_recommend_profile_config`**（用户画像计算参数配置表）
   - 核心字段：`id`, `tenant_id` (UNIQUE), `window_days` (默认 `30`), `min_order_count` (默认 `3`), `recent_order_count` (默认 `3`), `recent_order_weight` (默认 `0.65`), `history_order_weight` (默认 `0.35`), `min_item_price` (默认 `0.01`), `profile_version` (默认 `'profile-v1'`), 审计字段及 `deleted`。
4. **`yshop_member_recommend_profile`**（用户画像表）
   - 核心字段：`id`, `tenant_id`, `user_id` (与 `tenant_id` 唯一索引), `monthly_order_count`, `covered_order_count`, `covered_item_count`, `top_category`, `top_scene`, `preferred_attributes_json` (`text`), `negative_preferences_json` (`text`), `recent_summary` (`varchar(500)`), `profile_confidence` (`decimal(4,3)`), `profile_version`, `profile_json` (`mediumtext`), `calculated_at`, 审计字段及 `deleted`。
   - 索引：`uk_tenant_user (tenant_id, user_id)`。
5. **回滚方案**：若需回滚，按逆序 `DROP TABLE` 上述 4 张新建表并删除对应 `system_menu` 新增记录，不影响现有商品、订单与会员主表。

## 4. 权限与菜单变更（`system_menu`）

- 在父菜单 `path = '/product'`（「商品」，`parent_id = 0`）下新增页面菜单：
  - 名称：`商品画像`，`path`: `productProfile`，`component`: `mall/product/productProfile/index`，`component_name`: `MallProductProfile`。
  - 按钮权限：`product:profile:query`、`product:profile:config`、`product:profile:screen`、`product:profile:generate`。
- 在父菜单 `path = '/member'`（「会员」，`parent_id = 0`）下新增页面菜单：
  - 名称：`用户画像`，`path`: `recommendProfile`，`component`: `member/recommendProfile/index`，`component_name`: `MemberRecommendProfile`。
  - 按钮权限：`member:recommend-profile:query`、`member:recommend-profile:config`、`member:recommend-profile:recalculate`。

## 5. 外部系统契约（DashScope 文本模型）

- **接口**：复用 `yshop.ai-format` 配置的 DashScope OpenAI 兼容端点（`/compatible-mode/v1/chat/completions`，默认模型 `qwen3.8-flash`）。
- **超时与失败策略**：单次请求超时 15s；HTTP 非 2xx 或 JSON Schema/枚举校验失败时记录失败原因，不覆盖已有有效画像，不抛出阻断其他商品操作的未捕获异常。
- **数据脱敏**：仅发送商品 ID、名称、描述、单价与商家分类名，不发送用户或商户敏感信息。
