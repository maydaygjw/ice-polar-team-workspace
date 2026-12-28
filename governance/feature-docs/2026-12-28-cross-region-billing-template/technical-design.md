# 技术设计：跨商圈计费模板与覆盖优先级

## 现状与问题

当前实现已允许 `yshop_pay_billing_template.business_region_id` 为 `NULL`（后端 `BillingTemplateSaveReq` 无 `@NotNull` 校验，管理端下拉框可清空），但匹配逻辑存在两个缺口：

1. **跨商圈标签模板误命中**：`BillingTemplateDslMapper.selectDefault(tenantId)` 未加 `shop_tag_id IS NULL` 条件，导致“跨商圈 + 指定店铺标签”的模板会被当作全局默认模板命中所有无商圈模板的店铺。
2. **覆盖层级未严格落实**：`BillingSettlementMapper.selectTemplateByRegion` 在同商圈下仅按 `priority DESC, id ASC` 排序，未保证 `shop_tag_id IS NOT NULL`（标签覆盖）高于 `shop_tag_id IS NULL`（商圈默认）；且 `selectBillingTemplate` 未独立查询“跨商圈 + 店铺标签”层级。

## 关键设计决策

- **复用 `business_region_id = NULL` 表示跨商圈**：无 DB Schema 变更、无迁移脚本、无 API 契约变更。
- **在 SQL 层直接落实层级顺序**：通过 `BillingSettlementMapper` 的两个明确查询 + `BillingTemplateDslMapper.selectDefault` 的严格条件，确保 4 层优先级清晰可读、可单测、无全表拉取开销。
- **保持 `selectDefault(Long tenantId)` 方法签名不变**：仅补齐 `.isNull(BillingTemplateDO::getShopTagId)` 条件，语义收敛为“跨商圈 + 不限标签（全局默认）”，降低对现有测试和调用方的改动面。

## 模块影响与改动清单

### Backend (`backend/yshop-module-pay/yshop-module-pay-biz`)

1. **`BillingSettlementMapper.java` & `BillingSettlementMapper.xml`**
   - 遵循“禁止在 Java 代码中写内联 SQL”的规范，将 `selectTemplateByRegion` 与新增的 `selectCrossRegionTemplateByShopTag` 均定义在 `BillingSettlementMapper.xml` 中，Mapper 接口仅保留方法签名。
   - 调整 `selectTemplateByRegion(tenantId, businessRegionId, shopId)` 的 `ORDER BY`：
     ```sql
     SELECT id
     FROM yshop_pay_billing_template t
     WHERE t.tenant_id = #{tenantId}
       AND t.business_region_id = #{businessRegionId}
       AND t.merchant_type = 'DEFAULT'
       AND t.status = 1
       AND t.deleted = 0
       AND (t.shop_tag_id IS NULL OR EXISTS (
            SELECT 1
            FROM yshop_store_tag_ref r
            WHERE r.shop_id = #{shopId}
              AND r.tag_id = t.shop_tag_id
              AND r.tenant_id = #{tenantId}
              AND r.deleted = 0
       ))
     ORDER BY (t.shop_tag_id IS NOT NULL) DESC, t.priority DESC, t.id ASC
     LIMIT 1
     ```
     说明：单条 SQL 内完成第 1 层（指定商圈 + 命中标签）与第 2 层（指定商圈 + 不限标签）的优先级判定。

   - 新增 `selectCrossRegionTemplateByShopTag(tenantId, shopId)`：
     ```sql
     SELECT id
     FROM yshop_pay_billing_template t
     WHERE t.tenant_id = #{tenantId}
       AND t.business_region_id IS NULL
       AND t.merchant_type = 'DEFAULT'
       AND t.status = 1
       AND t.deleted = 0
       AND t.shop_tag_id IS NOT NULL
       AND EXISTS (
            SELECT 1
            FROM yshop_store_tag_ref r
            WHERE r.shop_id = #{shopId}
              AND r.tag_id = t.shop_tag_id
              AND r.tenant_id = #{tenantId}
              AND r.deleted = 0
       )
     ORDER BY t.priority DESC, t.id ASC
     LIMIT 1
     ```
     说明：负责第 3 层（跨商圈 + 命中店铺标签）。

2. **`BillingTemplateDslMapper.java`**
   - 在 `selectDefault(Long tenantId)` 的 `LambdaQueryWrapperX` 中增加：
     ```java
     .isNull(BillingTemplateDO::getShopTagId)
     ```
   - 负责第 4 层（跨商圈 + 不限标签，全局默认）。

3. **`BillingSettlementServiceImpl.java`**
   - 调整 `selectBillingTemplate(Long tenantId, Long businessRegionId, Long shopId)`：
     ```java
     private Map<String, Object> selectBillingTemplate(Long tenantId, Long businessRegionId, Long shopId) {
         if (businessRegionId != null) {
             Map<String, Object> regionTemplate =
                     billingSettlementMapper.selectTemplateByRegion(tenantId, businessRegionId, shopId);
             if (regionTemplate != null) {
                 return regionTemplate;
             }
         }
         if (shopId != null) {
             Map<String, Object> crossRegionTagTemplate =
                     billingSettlementMapper.selectCrossRegionTemplateByShopTag(tenantId, shopId);
             if (crossRegionTagTemplate != null) {
                 return crossRegionTagTemplate;
             }
         }
         return billingTemplateDslMapper.selectDefault(tenantId);
     }
     ```
   - 提示文案保持向后兼容或按需要微调（“未找到有效的计费模板”）。

4. **单元测试**
   - `BillingSettlementServiceImplTest.java`：验证 4 层回退调用顺序（指定商圈命中直接返回、指定商圈未命中且有 `shopId` 时查跨商圈标签、再未命中才查全局默认、`businessRegionId == null` 时跳过商圈查询）。
   - `BillingTemplateDslMapper` / `BillingSettlementMapper` SQL 测试（如模块已有 SQL 验证方式则沿用，否则在服务测试或轻量 mapper 测试中校验）。

### Admin (`admin/src/views/finance/billing-template/index.vue`)

- 文案调整与 `shopTagId` 状态重置修复，详见 [ui-ux-design.md](ui-ux-design.md)。

## 契约增量

- **API**：N/A（请求/响应字段不变）
- **DB**：N/A（复用 `business_region_id IS NULL`）
- **MQ**：N/A
- **权限/数据范围**：N/A（仍按 `tenant_id` 严格隔离）
- **依赖/外部系统**：N/A

## 迁移与回滚

- **迁移**：无 DDL/DML 迁移。上线前建议排查生产/测试环境中是否已存在 `business_region_id IS NULL AND shop_tag_id IS NOT NULL AND status = 1` 的存量模板；若有，上线后将立即修复为仅命中对应标签店铺。
- **回滚**：直接回退后端与前端代码即可，无数据状态不可逆变更。

## 风险评估

- **行为变化风险（中）**：若现有某租户配置了“商圈默认（低 priority）+ 商圈标签（更低 priority）”，或“跨商圈 + 标签”模板，上线后按新的 4 层优先级命中结果可能与旧逻辑不同。
- **性能风险（低）**：沿用现有索引 `idx_billing_template_match(tenant_id, business_region_id, merchant_type, status, priority)`；新增查询仅在商圈未命中时执行一次。
- **兼容风险（低）**：历史已冻结应收应付记录不受影响。
