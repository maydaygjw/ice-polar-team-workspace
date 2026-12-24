# Test Notes — 商品向量相似度搜索

## 已执行验证

1. **OpenAPI MCP YAML 校验**
   - 命令：`python3 -c "import yaml; ..."`
   - 结果：PASS（`query` 字段已存在，`scene.enum` 4 项，`tastePreferences.items.enum` 10 项）。

2. **后端定向编译与单元测试（worktree）**
   - 命令：
     ```bash
     (cd .worktrees/backend-product-vector-search && mvn test -pl yshop-module-mall/yshop-module-product-api,yshop-module-mall/yshop-module-product-biz,yshop-module-agent-tools-biz -am -Dsurefire.failIfNoSpecifiedTests=false -Dtest=ProductEmbeddingClientTest,ProductAgentSearchApiImplTest,StoreProductProfileServiceImplTest,AgentToolControllerTest)
     ```
   - 结果：BUILD SUCCESS
     - `ProductAgentSearchApiImplTest`：4 passed / 0 failed
     - `ProductEmbeddingClientTest`：4 passed / 0 failed
     - `StoreProductProfileServiceImplTest`：6 passed / 0 failed
     - `AgentToolControllerTest`：pass（`yshop-module-agent-tools-biz` SUCCESS）

## 未执行项及原因

- **全量 `mvn test`**：首次带 `-am` 执行全量单测时，上游未改动模块 `yshop-module-pay-biz` 的 `BillingSettlementServiceImplTest` 存在 4 个预存失败用例（与本功能无关），导致 Reactor 提前中断。
- **Flyway 迁库与真实 DashScope 联调**：需在具备 MySQL 与 `DASHSCOPE_API_KEY` 的 dev 环境执行。
