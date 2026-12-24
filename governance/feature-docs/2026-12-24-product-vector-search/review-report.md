# Review Report — 商品向量相似度搜索

## 结论

通过（Implementation complete）。代码符合已冻结的需求规格、技术设计与契约变更，未发现阻塞性问题或安全/租户隔离缺陷。

## 检查要点

- **契约一致性**：`ProductAgentSearchReqDTO`、`AgentToolProductSearchReqVO`、`takeout-tools-openapi.yaml` 均已新增可选字段 `query`；`keywords` 说明收紧；`scene` 与 `tastePreferences` 具备 `enum` 约束。
- **数据库迁移**：仅新增可空列 `embedding_vector BLOB`，位于 `backend/sql/migrations/V2026122401__product_profile_embedding.sql`，未修改基线 SQL 或历史迁移。
- **租户隔离与权限**：复用现有多租户拦截与 `businessRegionCode` 校验，无新增越权风险。
- **容错与性能**：`embeddingVector` 标注 `@TableField(select = false)` 避免后台列表拖慢；查询路径短超时（3s）+ 短 TTL 本地缓存 + 失败降级；画像生成中 Embedding 失败不回滚画像成功状态。
- **敏感信息**：复用 `${DASHSCOPE_API_KEY}` 环境变量，无硬编码密钥。

## 验证缺口（残余风险）

- `yshop-module-pay-biz` 存在 4 个与本功能无关的预存测试失败（`BillingSettlementServiceImplTest`）。
- 真实 `minSimilarity` 阈值（默认 `0.40`）与权重（`0.40 / 0.35 / 0.15 / 0.10`）建议在 dev 环境接入真实语料与 `DASHSCOPE_API_KEY` 后微调。
- 存量已生成画像的商品需执行一次 `generateProfiles(force=true)` 或后续补算以写入 `embedding_vector`。
