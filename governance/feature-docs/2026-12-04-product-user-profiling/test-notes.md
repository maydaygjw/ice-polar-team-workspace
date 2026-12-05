# 测试记录：商品画像与用户画像（一期）

## 后端验证（`.worktrees/backend-product-user-profiling`）

- **编译**：
  - `(cd .worktrees/backend-product-user-profiling && mvn -pl yshop-module-mall/yshop-module-product-biz,yshop-module-mall/yshop-module-order-biz,yshop-module-member/yshop-module-member-biz -am test-compile -q)` → **PASS**（exit 0，36s）
- **单元测试（Mockito）**：
  - `(cd .worktrees/backend-product-user-profiling && mvn -pl yshop-module-mall/yshop-module-product-biz,yshop-module-member/yshop-module-member-biz -am -Dtest=StoreProductProfileServiceImplTest,MemberRecommendProfileServiceImplTest -Dsurefire.failIfNoSpecifiedTests=false test)` → **PASS**（exit 0，34s）
    - `StoreProductProfileServiceImplTest`：3 run, 0 failures, 0 errors, 0 skipped
    - `MemberRecommendProfileServiceImplTest`：1 run, 0 failures, 0 errors, 0 skipped

## 管理端验证（`.worktrees/admin-product-user-profiling`）

- **生产构建**：
  - `(cd .worktrees/admin-product-user-profiling && NODE_OPTIONS="--max-old-space-size=8192" pnpm build:prod)` → **PASS**（exit 0，59s，产物生成至 `dist/`）
- **类型检查（`pnpm ts:check`）**：
  - 全仓 `vue-tsc --noEmit` 存在仓库既有历史报错（如 `src/api/express/index.ts`、`src/api/mall/product/product.ts` 等）。
  - 本次新增文件 `src/views/member/recommendProfile/index.vue` 初次检查发现 1 处 `TS2488`（`Object.entries(attrs)` 迭代器类型），已修复；其余仅涉及全仓共有的 Vite auto-import 全局符号（`ref`/`reactive`/`computed`/`onMounted`/`useMessage`）。

## 未执行项与说明

- Flyway SQL 迁移脚本 `V2026120401__product_user_profiling.sql` 尚未在远端 dev 库执行（等待人工/部署阶段执行）。
- DashScope `qwen3.8-flash` 真实联网调用未在单测中执行（单测通过 Mock `ProductProfileLlmClient` 验证）。
