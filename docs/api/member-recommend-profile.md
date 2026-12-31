# 会员饮食画像与推荐商品接口（App 端）

> 前端对接文档。接口统一返回 `CommonResult`：`{ code, msg, data }`，`code = 0` 表示成功。
>
> 以下接口均需会员登录，请求头：`Authorization: Bearer <token>`。
>
> 源码：`backend/yshop-module-member/.../controller/app/recommendprofile/AppMemberRecommendProfileController.java`

| 方法 | 路径 | 说明 |
|------|------|------|
| GET | `/app-api/member/recommend-profile/me` | 获取当前登录用户的饮食偏好画像摘要 |
| GET | `/app-api/member/recommend-profile/recommendations` | 获取当前登录用户的推荐商品 |
| GET | `/app-api/member/recommend-profile/random` | 随机推荐商品（最多 10 个） |

## 1. 获取我的饮食画像摘要 `GET /app-api/member/recommend-profile/me`

无 Query 参数、无请求体。接口只返回当前登录用户的最小画像摘要，不包含昵称、头像或管理端画像原文。

**请求示例**

```http
GET /app-api/member/recommend-profile/me
Authorization: Bearer <token>
```

**响应示例**

```json
{
  "code": 0,
  "msg": "",
  "data": {
    "hasProfile": true,
    "preferredCategories": ["fast_food_simple_meal"],
    "preferredScenes": ["main_meal"],
    "positiveAttributes": ["light_original", "poultry"],
    "negativeAttributes": ["mala_numbing_spicy"],
    "confidence": 0.85,
    "updateTime": "2026-09-15T12:00:00"
  }
}
```

| 字段 | 类型 | 说明 |
|------|------|------|
| hasProfile | boolean | 是否已有有效画像 |
| preferredCategories | string[] | 偏好的标准商品类目；当前最多返回一个主要类目 |
| preferredScenes | string[] | 偏好的消费场景；当前最多返回一个主要场景 |
| positiveAttributes | string[] | 正向偏好属性，如食材或口味 |
| negativeAttributes | string[] | 负向偏好属性，如忌口或低频属性 |
| confidence | number \| null | 画像整体置信度，范围 0–1 |
| updateTime | string \| null | 画像计算时间；未记录计算时间时回退到更新时间 |

用户尚无画像时返回 `hasProfile: false`，各数组为空；`confidence`、`updateTime` 可为空。

## 2. 获取我的推荐商品 `GET /app-api/member/recommend-profile/recommendations`

**Query 参数**

| 参数 | 类型 | 必填 | 说明 |
|------|------|:---:|------|
| scene | string | 否 | 消费场景：`breakfast`、`main_meal`、`afternoon_tea`、`late_night`。省略或传入未识别值时按默认场景处理 |
| businessRegionCode | string | 否 | Global 冷启动商圈。无画像或个人推荐缓存没有可用商品时使用；未传或为空时回退到会员主商圈 |

**请求示例**

```http
GET /app-api/member/recommend-profile/recommendations?scene=main_meal&businessRegionCode=XTRJ001
Authorization: Bearer <token>
```

**响应示例**

```json
{
  "code": 0,
  "msg": "",
  "data": [
    {
      "productId": 501,
      "externalProductId": "EXT-501",
      "shopId": 20,
      "shopName": "示例餐厅",
      "productName": "湖滨店",
      "image": "https://example.com/product.jpg",
      "price": 28.00,
      "sales": 126,
      "similarity": 87.50,
      "recommendType": "SIMILAR",
      "matchedDimensions": ["standard_category", "consumption_scene"],
      "matchReasons": ["standard_category:fast_food_simple_meal", "consumption_scene:main_meal"]
    },
    {
      "productId": 502,
      "externalProductId": "EXT-502",
      "shopId": 21,
      "shopName": "示例餐厅二店",
      "productName": "城西店",
      "image": "https://example.com/product-2.jpg",
      "price": 32.00,
      "sales": 98,
      "similarity": 82.00,
      "recommendType": "SIMILAR",
      "matchedDimensions": ["standard_category", "consumption_scene"],
      "matchReasons": ["standard_category:fast_food_simple_meal", "consumption_scene:main_meal"]
    },
    {
      "productId": 503,
      "externalProductId": "EXT-503",
      "shopId": 22,
      "shopName": "示例餐厅三店",
      "productName": "城北店",
      "image": "https://example.com/product-3.jpg",
      "price": 25.00,
      "sales": 77,
      "similarity": 78.50,
      "recommendType": "COLD_START",
      "matchedDimensions": ["consumption_scene"],
      "matchReasons": ["consumption_scene:main_meal"]
    }
  ]
}
```

| 字段 | 类型 | 说明 |
|------|------|------|
| productId | long | 商品 ID |
| externalProductId | string \| null | 商品外部系统编号（`external_id`） |
| shopId | long | 店铺 ID |
| shopName | string | 店铺名称 |
| productName | string | 商品名称 |
| image | string | 商品图片 |
| price | number | 当前商品价格 |
| sales | int | 销量 |
| similarity | number | 推荐排序分值，不是概率或折扣 |
| recommendType | string | 推荐来源：`FREQUENT` 常购、`SIMILAR` 相似、`COLD_START` 冷启动 |
| matchedDimensions | string[] | 命中的画像维度，如标准类目、消费场景、口味 |
| matchReasons | string[] | 推荐原因标识，供展示或调试使用 |

### 推荐规则

- 有画像用户优先读取个人推荐缓存；最多返回 30 个商品，每个店铺最多 2 个。传入 `scene` 时按该消费场景筛选。
- 个人缓存不存在、为空或实时可售校验后没有可用商品时，回退到 Global 冷启动池；无画像用户直接读取该池。`businessRegionCode` 优先作为冷启动商圈，未传或为空时使用会员主商圈。最多返回 30 个商品，每个店铺最多 2 个。具体场景下仅返回命中该场景的商品。
- 两类缓存都没有候选商品，或候选商品全部未通过可售校验时，`data` 返回空数组。
- 冷启动结果基于用户、小时和场景进行加权抽样，同一用户的结果可能按小时变化。

**无结果示例**

```json
{ "code": 0, "msg": "", "data": [] }
```

## 3. 随机吃什么 `GET /app-api/member/recommend-profile/random`

从当前用户可用的推荐候选中随机返回商品。优先从个人推荐结果中随机选取；无画像或个人缓存没有可用商品时，从对应商圈的 Global 冷启动推荐结果中随机选取。候选结果会实时校验可售状态，返回列表中的商品不会重复。

Query 参数：

| 参数 | 类型 | 必填 | 说明 |
|------|------|:---:|------|
| scene | string | 否 | 消费场景：`breakfast`、`main_meal`、`afternoon_tea`、`late_night`。省略或传入未识别值时按默认场景处理 |
| businessRegionCode | string | 否 | Global 冷启动商圈；未传或为空时回退会员主商圈 |
| count | integer | 否 | 随机返回数量，范围 `1–10`，默认 `1`。候选不足时返回现有候选数量 |

**请求示例**

```http
GET /app-api/member/recommend-profile/random?scene=main_meal&count=3
Authorization: Bearer <token>
```

成功时 `data` 为商品数组，元素字段与 `/recommendations` 数组元素相同；没有可用候选时 `data` 为空数组。省略 `count` 时最多返回一个商品。

```json
{
  "code": 0,
  "msg": "",
  "data": [
    {
      "productId": 501,
      "externalProductId": "EXT-501",
      "shopId": 20,
      "shopName": "示例餐厅",
      "productName": "湖滨店",
      "image": "https://example.com/product.jpg",
      "price": 28.00,
      "sales": 126,
      "similarity": 87.50,
      "recommendType": "SIMILAR",
      "matchedDimensions": ["standard_category", "consumption_scene"],
      "matchReasons": ["standard_category:fast_food_simple_meal", "consumption_scene:main_meal"]
    }
  ]
}
```

**无结果示例**

```json
{ "code": 0, "msg": "", "data": [] }
```
