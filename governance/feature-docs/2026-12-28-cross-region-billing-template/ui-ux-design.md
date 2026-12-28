# UI/UX 设计：计费模板管理跨商圈交互优化

## 目标页面

- [index.vue](file:///Users/gejunwen/code/holun-team/ice-polar-team-workspace/admin/src/views/finance/billing-template/index.vue)

## 变更点

1. **列表“商圈”列展示**
   - 当 `business_region_id` 为空时，由 `"全局默认"` 调整为 `"跨商圈"`（更准确地反映跨商圈与店铺标签组合时的语义）。
   - “商户标签”列读取兼容 `row.shop_tag_id ?? row.shopTagId`，为空时显示 `"全部商户"`。

2. **新增/编辑弹窗文案与提示**
   - “商圈”下拉框保持 `clearable`（非必填），占位符由 `"不选表示全局默认模板"` 调整为 `"不选表示跨商圈模板（对所有商圈生效）"`。
   - 在表单基础字段区下方增加一行轻量提示（`el-alert` 或次要说明文字，不占大空间）：
     > 匹配优先级：指定商圈+商户标签 > 指定商圈 > 跨商圈+商户标签 > 跨商圈（全部商户）；同层级内按优先级从高到低匹配。

3. **状态管理 bug 修复**
   - `form` 初始定义补充 `shopTagId: undefined`。
   - `openCreate()` 显式重置 `shopTagId: undefined`，避免编辑带标签模板后再点“新增”残留旧标签。
   - `openTemplate()` 将 `result.shopTagId || result.shop_tag_id` 改为 `result.shopTagId ?? result.shop_tag_id`。

## 无变化项

- 列表操作按钮、权限指令（`pay:billing-template:*`）、计费明细编辑区布局、分页逻辑均保持不变。
