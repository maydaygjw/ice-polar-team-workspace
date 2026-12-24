# 商品向量相似度搜索 — 技术设计

## 模块影响

| 模块 | 影响内容 |
|------|----------|
| `backend/sql/migrations` | 新增 Flyway 迁移脚本，为 `yshop_store_product_profile` 增加 `embedding_vector` |
| `yshop-server` | `application.yaml` 增加 `yshop.embedding.*` 配置（复用 `${DASHSCOPE_API_KEY}`） |
| `yshop-module-product-api` | `ProductAgentSearchReqDTO` 增加可选字段 `query` |
| `yshop-module-product-biz` | 新增 `ProductEmbeddingClient`；更新 `StoreProductProfileDO`、`StoreProductProfileMapper(.xml)`、`StoreProductProfileServiceImpl`、`ProductAgentSearchApiImpl` 及单元测试 |
| `yshop-module-agent-tools-biz` | `AgentToolProductSearchReqVO` 增加可选字段 `query` |
| `yshop-agent-service` | `takeout-tools-openapi.yaml` 增加可选参数 `query`，收紧 `keywords` 说明（`scene`、`tastePreferences` 已补充 `enum`） |

## 关键决策

1. **向量存储格式**：采用 MySQL `BLOB` 存储 **float32 大端二进制**（`1024` 维仅 `4 KB/行`，1 万行约 `40 MB`），比 JSON 文本省约 2/3 存储与网络传输，且可通过 `ByteBuffer` 零解析开销还原为 `float[]`。
2. **查询端防抖与避免拖慢后台**：
   - `StoreProductProfileDO.embeddingVector` 标注 `@TableField(select = false)`，避免管理端分页查询拉取二进制列。
   - 仅在 `selectLiveTakeoutCatalogByRegion` 中显式查询 `pp.embedding_vector AS embeddingVector`。
3. **Embedding 客户端与缓存**：
   - 新增 `ProductEmbeddingClient`（位于 `service/productprofile/embedding/`），对接 DashScope OpenAI 兼容接口 `/compatible-mode/v1/embeddings`，默认模型 `text-embedding-v3`，默认维度 `1024`。
   - 对查询 `query` 增加短 TTL（默认 10 分钟、上限 1000 条）本地内存缓存，减少高频短句重复调用延迟与成本。
   - 设置短超时（查询路径默认 `3000ms`），失败时返回空向量触发降级。
4. **商品向量文本构造**：
   - 拼接：`商品名称 + 分类名（可选） + 标准类目(中文) + 核心食材(中文) + 口味风味(中文) + 消费场景(中文) + 商品描述`。
   - 枚举码到中文标签的映射放在 `ProductEmbeddingClient`（或同包 helper）内部维护，不改动 `yshop-module-product-api` 常量契约。
5. **混合打分公式（归一化到 `[0, 1]`）**：
   - `keywordNorm = min(keywordScore, 100.0) / 100.0`（`storeName` 命中 `+50`，`categoryName` 命中 `+35`）。
   - `vectorNorm = clamp(cosineSimilarity, 0.0, 1.0)`。
   - `preferenceNorm`：场景 `+0.35`、口味偏好 `+0.25`、画像偏好类目 `+0.20`、正向属性 `+0.20`、负向属性 `-0.25`，结果裁剪到 `[0.0, 1.0]`。
   - `popularityNorm = min(sales30d, 100) / 100.0`。
   - **有搜索意图时**（`keywords` 或 `effectiveQuery` 非空）：
     - 保留条件：`keywordScore > 0 || (vectorAvailable && vectorSim >= minSimilarity)`；降级无向量时退化为 `keywordScore > 0`。
     - `total = 0.40 * keywordNorm + 0.35 * vectorNorm + 0.15 * preferenceNorm + 0.10 * popularityNorm`。
   - **开放式推荐时**（`keywords` 和 `effectiveQuery` 均为空）：
     - 不调用 Embedding API。
     - `total = 0.60 * preferenceNorm + 0.40 * popularityNorm`。
6. **存量向量补算**：
   - 在 `generateProfiles()` 中，如果画像已成功且 `content_hash` 未变，仅当 `force == true` 时重新生成；常规新生成/更新画像时同步计算 `embedding_vector`。如需对已存在画像的商品批量补算，可直接调用 `generateProfiles` 并传 `force: true`（后续如有需要再增加独立补算接口）。

## 契约增量

详见 [contract-changes.md](contract-changes.md)。

## 迁移与回滚

- **迁移**：`backend/sql/migrations/V2026122401__product_profile_embedding.sql`，通过 `db-migrator` 执行。新增列为可空 `BLOB`，兼容老版本应用读写，属于非破坏性变更。
- **回滚**：如需回滚功能，直接回滚应用代码即可；新增可空列可保留，无需删除数据或修改 Flyway 历史。如需清理列，另行新增更高版本迁移 `ALTER TABLE yshop_store_product_profile DROP COLUMN embedding_vector;`。

## 风险与应对

| 风险 | 应对措施 |
|------|----------|
| DashScope Embedding 接口超时或波动拖慢点餐对话 | 查询路径短超时（`3s`）+ 失败自动降级非向量排序 + 高频 query 短 TTL 缓存 |
| 历史商品尚未生成向量 | 向量为空时相似度记 `0`，仍可被关键词/开放式推荐召回；按批次执行画像生成补齐 |
| `minSimilarity` 阈值在不同语料下过严或过松 | 通过 `yshop.embedding.min-similarity` 配置项控制，默认 `0.40`，后续可按日志调优 |
| 更换 Embedding 模型导致空间不一致 | 切换模型时统一执行 `UPDATE yshop_store_product_profile SET embedding_vector = NULL` 并全量重算；比对时校验字节长度防报错 |
