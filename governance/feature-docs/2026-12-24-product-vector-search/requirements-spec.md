# 商品向量相似度搜索 — 需求规格

## Scope

为 AI 点餐商品检索接口（`POST /open-api/agent/tools/products/search`，MCP 工具 `search_takeout_products`）引入基于语义向量的相似度混合检索能力，并在商品画像表 `yshop_store_product_profile` 中随画像生成同步维护商品向量。

**不包含：**
- 独立向量数据库（Milvus / Qdrant / pgvector / ES 等）。
- C 端小程序普通商品搜索页改造。
- 管理后台商品画像页面的 UI 变更（`ui: false`）。
- 商品向量模型切换的自动多版本兼容（切换模型时采用全量重刷）。

## Use Cases

1. **自然语言语义检索**：Agent 传入 `query`（如“想喝点清爽解腻不甜的下午茶”），系统即使没有字面关键词命中，也能按语义相似度召回相关在售可配送商品。
2. **关键词与语义混合检索**：Agent 同时传入 `keywords`（如 `["美式"]`）和 `query`（如 `"冰美式咖啡"`），系统结合字面匹配分与向量相似度分融合排序。
3. **老调用方兼容回退**：调用方仅传 `keywords` 不传 `query` 时，系统自动将 `keywords` 拼接作为 `query` 进行向量检索。
4. **开放式推荐**：`query` 与 `keywords` 均为空时，不调用 Embedding API，直接按消费场景、口味偏好、用户画像与近 30 天销量排序推荐。
5. **商品向量随画像生成**：执行商品画像生成（`generateProfiles`）时，同步计算并写入商品向量；存量已生成画像商品支持补算。

## Business Rules

1. **数据规模与存储约束**：单商圈在售商品规模在 1 万以内，向量直接存储在 MySQL `yshop_store_product_profile.embedding_vector`（`BLOB`，float32 二进制），检索时在应用内存计算余弦相似度。
2. **单字段存储原则**：仅新增 `embedding_vector` 一个字段，不新增 `embedding_dim`、`embedding_model`、`embedding_updated_at` 等冗余列；维度通过 `bytes.length / 4` 计算并在比对前与查询向量长度校验一致。
3. **查询回退规则**：
   - `effectiveQuery = isNotBlank(query) ? query.trim() : String.join(" ", keywords)`。
   - `effectiveQuery` 为空时跳过 Embedding 调用。
4. **关键词匹配范围收紧**：`keywords` 仅匹配 `storeName`（商品名称）与 `categoryName`（中文分类名），不再对 `e_standard_category`、`e_standard_ingredients`、`e_taste_profile` 等英文枚举字段做 `contains` 匹配。
5. **取消关键词一票否决**：当存在搜索意图（`keywords` 或 `effectiveQuery` 非空）时，满足 `keywordScore > 0` 或 `vectorSimilarity >= minSimilarity` 即保留候选；两者均未命中时丢弃。
6. **异常降级**：Embedding API 未配置、超时或调用异常时，记录 warn 日志并自动降级为纯关键词 + 偏好 + 销量排序，不得使搜索接口失败。
7. **画像生成容错**：画像 LLM 提取成功但 Embedding 生成失败时，**不回滚画像成功状态**，仅记录 warn 日志并保留向量为空，允许后续补算。
8. **租户与商圈隔离**：向量读写与检索严格遵循现有多租户拦截及 `businessRegionCode` 过滤，不得跨租户或跨商圈召回。

## Frontend Requirements

N/A: 本期仅改造后端商品检索与画像向量生成，无管理端或小程序 UI 变更。

## Edge Cases

- **历史商品无向量（`embedding_vector IS NULL`）**：视为向量相似度 `0`，不影响其通过关键词命中或开放式推荐返回。
- **向量维度不一致**（如更换模型未重刷导致 `bytes.length != queryVec.length * 4`）：跳过该条向量相似度计算（按 `0` 处理），避免异常。
- **Embedding 调用失败/超时**：搜索接口不报错，降级为非向量打分。
- **排除商品与预算上限**：`excludeProductIds`、`maxPrice`、实时上架/库存校验（`getLiveAvailableMap`）继续作为硬过滤条件。
- **MCP 工具枚举约束**：`takeout-tools-openapi.yaml` 中 `scene` 与 `tastePreferences` 使用 `enum` 约束合法值，与 `ProductTaxonomyConstants` 对齐。

## Acceptance Criteria

1. `yshop_store_product_profile` 通过 Flyway 迁移新增 `embedding_vector BLOB DEFAULT NULL`，历史数据不受影响。
2. 调用 `generateProfiles` 生成画像时同步生成并写入 `embedding_vector`；Embedding 失败时画像状态仍为成功。
3. `POST /open-api/agent/tools/products/search` 接受可选字段 `query`；不传 `query` 仅传 `keywords` 时自动用 `keywords` 作为 `query`。
4. 字面关键词未命中但语义相近（如搜“美式咖啡”命中“冰美式”、搜“解腻饮品”命中“柠檬茶”）时，能够通过向量相似度召回并返回商品。
5. `query` 和 `keywords` 均为空时，不触发 Embedding 外部请求。
6. Embedding 接口未配置或异常时，搜索接口正常返回（降级为关键词/偏好/销量排序）。
7. `keywords` 不再匹配英文枚举字段。
8. `backend` 相关模块单元测试与编译通过。

## Assumptions

- 复用项目已配置的阿里云百炼（DashScope）API Key 与端点（`https://dashscope.aliyuncs.com`），使用 OpenAI 兼容接口 `/compatible-mode/v1/embeddings`。
- 切换 Embedding 模型属于低频维护操作，届时通过脚本清空旧向量并全量重刷。
