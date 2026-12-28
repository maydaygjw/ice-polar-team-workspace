# 审查报告

## 结论

**通过（Implementation Complete）**。改动范围最小、无 DB/API 契约破坏、租户隔离保持严格，符合 `requirements-spec.md` 与 `technical-design.md`。

## 审查检查项

- **租户隔离**：`selectTemplateByRegion`、`selectCrossRegionTemplateByShopTag` 及 `selectDefault` 均保留 `tenant_id` 与 `deleted = 0`（DslMapper 自动逻辑删除）过滤；标签关联子查询也包含 `r.tenant_id = #{tenantId}` 和 `r.deleted = 0`。
- **覆盖优先级正确性**：
  1. `selectTemplateByRegion` 使用 `ORDER BY (t.shop_tag_id IS NOT NULL) DESC, t.priority DESC, t.id ASC LIMIT 1`，保证指定商圈下“命中标签 > 不限标签”。
  2. `selectCrossRegionTemplateByShopTag` 显式限定 `business_region_id IS NULL AND shop_tag_id IS NOT NULL`，仅在商圈未命中且 `shopId != null` 时调用。
  3. `selectDefault` 补充 `.isNull(BillingTemplateDO::getShopTagId)`，修复跨商圈+标签模板误兜底的隐患。
- **前端状态管理**：`form` 初始值与 `openCreate()` 均已重置 `shopTagId: undefined`；`openTemplate()` 与表格列已兼容 `??`。
- **历史数据不可变**：未改动历史应收应付记录，无回算逻辑。
- **非预期文件/密钥检查**：仅涉及 4 个后端文件、1 个管理端文件及本功能治理文档，无密钥或无关改动。

## 验证缺口与后续建议

1. 建议上线前在目标数据库排查是否存在 `business_region_id IS NULL AND shop_tag_id IS NOT NULL AND status = 1 AND deleted = 0` 的存量模板，确认其在新规则下仅对目标标签店铺生效是否符合业务预期。
2. 4 个既有 `BillingSettlementServiceImplTest` 用例缺少 `orderType`，建议另行补齐。
3. 尚未在真实 MySQL 与浏览器环境完成联调验证，合并前或部署后按 `test-notes.md` 核验。
