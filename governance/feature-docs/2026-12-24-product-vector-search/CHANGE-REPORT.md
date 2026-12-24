# Change Report — 商品向量相似度搜索

## 业务结果

为 AI 点餐商品检索接口引入基于语义向量的混合检索能力，并在商品画像生成时同步维护商品向量，实现“精准关键词匹配 + 自然语言语义召回 + 场景/口味/画像偏好 + 热度”归一化打分排序，并保留完整向后兼容与异常降级能力。

## 影响仓库

- `backend`（worktree: `.worktrees/backend-product-vector-search`，分支: `feat/product-vector-search`）：
  - `sql/migrations/V2026122401__product_profile_embedding.sql`
  - `yshop-server/src/main/resources/application.yaml`
  - `yshop-module-mall/yshop-module-product-api/.../ProductAgentSearchReqDTO.java`
  - `yshop-module-mall/yshop-module-product-biz/.../ProductEmbeddingClient.java`
  - `yshop-module-mall/yshop-module-product-biz/.../StoreProductProfileDO.java`
  - `yshop-module-mall/yshop-module-product-biz/.../StoreProductProfileMapper.java`
  - `yshop-module-mall/yshop-module-product-biz/.../StoreProductProfileMapper.xml`
  - `yshop-module-mall/yshop-module-product-biz/.../StoreProductProfileServiceImpl.java`
  - `yshop-module-mall/yshop-module-product-biz/.../ProductAgentSearchApiImpl.java`
  - `yshop-module-agent-tools-biz/.../AgentToolProductSearchReqVO.java`
  - `yshop-agent-service/takeout-tools-openapi.yaml`
  - 新增/更新单测：`ProductEmbeddingClientTest.java`、`ProductAgentSearchApiImplTest.java`、`StoreProductProfileServiceImplTest.java`

## 契约与迁移

- **API**：`POST /open-api/agent/tools/products/search` 新增可选字段 `query`；`keywords` 仅匹配商品名与分类名。
- **DB**：`yshop_store_product_profile` 新增可空列 `embedding_vector BLOB DEFAULT NULL`（Flyway `V2026122401__product_profile_embedding.sql`）。
- **外部依赖**：复用 DashScope `${DASHSCOPE_API_KEY}`，调用 `/compatible-mode/v1/embeddings`（默认 `text-embedding-v3`，1024 维）。

## 验证结果

- `takeout-tools-openapi.yaml` YAML 解析与枚举断言：PASS
- 定向 Maven 单测（`ProductEmbeddingClientTest`、`ProductAgentSearchApiImplTest`、`StoreProductProfileServiceImplTest`、`AgentToolControllerTest`）：PASS（BUILD SUCCESS）
- 上游无关模块 `yshop-module-pay-biz` 的 `BillingSettlementServiceImplTest` 存在 4 个预存失败用例（未修改）。

## 残余风险

- 需在 dev 环境执行 Flyway 迁移并配置 `DASHSCOPE_API_KEY` 验证端到端效果及调优 `minSimilarity` 阈值。
- 存量商品向量需在迁库后重跑画像生成补齐。

## 建议 PR 标题与描述

**Title:** `feat(product): 增加商品语义向量相似度混合搜索`

```markdown
## Summary
- 为 AI 点餐商品检索接口增加可选参数 `query` 与向量相似度混合检索能力（关键词 + 向量 + 偏好 + 热度归一化打分）
- `keywords` 收紧为仅匹配商品名与分类名；取消关键词未命中一票否决；`query` 为空时回退取 `keywords`
- 商品向量随 `yshop_store_product_profile` 画像生成同步写入，Embedding 失败不影响画像或搜索可用性

## Repositories
- `backend`: 新增 Embedding 客户端、混合检索打分、DTO/VO/OpenAPI 字段、Flyway 迁移及单元测试

## Contracts
- API: `POST /open-api/agent/tools/products/search` 新增可选字段 `query`
- DB: `yshop_store_product_profile` 新增 `embedding_vector BLOB DEFAULT NULL`

## Migration
- `backend/sql/migrations/V2026122401__product_profile_embedding.sql`

## Verification
- `python3 yaml.safe_load` 校验 `takeout-tools-openapi.yaml`: pass
- 定向 `mvn test` (`ProductEmbeddingClientTest`, `ProductAgentSearchApiImplTest`, `StoreProductProfileServiceImplTest`, `AgentToolControllerTest`): pass
- 全量 `-am` 中 `yshop-module-pay-biz` `BillingSettlementServiceImplTest` 存在 4 个预存失败（与本变更无关）

## Risks
- `minSimilarity` 阈值与打分权重需在 dev 真实数据上观察微调
- 存量已生成画像商品需补算向量

## References
- `governance/feature-docs/2026-12-24-product-vector-search/`
```
