# 代码审查报告：商品画像与用户画像（一期）

## 审查范围

- Backend worktree: `.worktrees/backend-product-user-profiling` (`feat/product-user-profiling`)
- Admin worktree: `.worktrees/admin-product-user-profiling` (`feat/product-user-profiling`)

## 审查结论：通过（Implementation Complete）

### 检查项核对
1. **模块边界与依赖**：
   - `yshop-module-product-biz` 负责商品筛选、LLM 特征提取与商品画像管理；`yshop-module-member-biz` 仅依赖 `yshop-module-product-api` 与 `yshop-module-order-api`，无循环依赖。
2. **多租户与权限**：
   - 4 张新建业务表均包含 `tenant_id` 与 `BaseDO` 审计/逻辑删除字段，DO 均继承 `TenantBaseDO`。
   - 管理端控制器均配置 `@PreAuthorize("@ss.hasPermission(...)")`，与 `V2026120401__product_user_profiling.sql` 中 `system_menu` 权限标识一致。
3. **LLM 安全与容错**：
   - 复用现有 DashScope 配置（`yshop.ai-format` / 兜底 `yshop.ai-image.api-key`），无硬编码密钥；15s 超时控制；严格 JSON Schema 与 `taxonomy-v1` 枚举校验；失败时不覆盖历史有效 `e_*` 特征。
4. **数据清洗与一致性**：
   - `OrderProfileQueryApiImpl` 按 `paid=1, refund_status=0, deleted=0` 与 `ci.price >= minItemPrice`（默认 `0.01`）过滤零价提示语/小料/必选占位项。
   - `admin` 端新增页面落点与规格一致：「商品 → 商品画像」(`mall/product/productProfile/index`)、「会员 → 用户画像」(`member/recommendProfile/index`)。

### 残余风险
- 单次批量生成商品画像接口限制最多 50 个商品同步串行调用 LLM，若网络较慢可能耗时数十秒，建议运营单批勾选 10–20 个。
- `V2026120401__product_user_profiling.sql` 需在应用启动/部署时执行以完成建表与菜单初始化。
