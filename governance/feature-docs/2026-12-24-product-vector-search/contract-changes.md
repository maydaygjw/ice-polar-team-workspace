# 商品向量相似度搜索 — 契约变更

## API 契约

### `POST /open-api/agent/tools/products/search`（MCP 工具：`search_takeout_products`）

**请求体增量（向后兼容）：**

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `query` | `string` | 否 | 新增。Agent 解析出的自然语言搜索意图短句（如 `"想喝点清爽解腻不甜的下午茶"`），用于向量相似度检索；为空时后端自动拼接 `keywords` 作为 `query`。 |
| `keywords` | `string[]` | 否 | 语义收紧。精确关键词列表，仅用于匹配商品名称与分类名；开放式推荐传空列表。 |
| `scene` | `string` | 否 | 约束为枚举：`breakfast` / `main_meal` / `afternoon_tea` / `late_night`（移除不存在的 `default`）。 |
| `tastePreferences` | `string[]` | 否 | 元素约束为 10 个有效枚举：`savory_sauce` / `fresh_umami` / `fragrant_spicy` / `mala_numbing_spicy` / `sour_spicy` / `sweet_sour` / `sweet_aroma` / `light_original` / `creamy_cheesy` / `fruity_tea_coffee`。 |

**响应体：** 无变化（沿用 `ProductAgentSearchResultDTO`）。

## 跨模块接口（Java `-api`）

- `ProductAgentSearchReqDTO` 新增可选字段 `private String query;`。

## 数据库 Schema

Flyway 迁移文件：`backend/sql/migrations/V2026122401__product_profile_embedding.sql`

```sql
ALTER TABLE `yshop_store_product_profile`
  ADD COLUMN `embedding_vector` BLOB DEFAULT NULL COMMENT '商品语义向量（float32 二进制）' AFTER `generated_at`;
```

- 仅新增可空列，无索引/约束变更，无历史数据改写。

## MQ / 事件

N/A: 本期无新增或变更 MQ 消息/事件。

## 权限 / 数据范围

N/A: 沿用现有 OAuth2 `agent` scope 鉴权、租户隔离与 `businessRegionCode` 校验，无新增权限点。

## 外部系统 / 依赖

- 复用已登记外部系统 **阿里云百炼（DashScope）**，新增调用路径 `/compatible-mode/v1/embeddings`（模型默认 `text-embedding-v3`，维度 `1024`），复用环境变量 `${DASHSCOPE_API_KEY}`，无新增外部系统或 Maven 依赖。
