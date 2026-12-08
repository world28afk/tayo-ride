# 云端 API 规范

> 来源：`ZTAPIServiceManager` 反汇编 + 二进制常量
> 实现：`TayoRide/Packages/TayoCore/Sources/TayoCore/APIClient.swift`、`Services/API/APIService.swift`

---

## 1. 环境

| 环境 | 基址 |
| --- | --- |
| 生产 | `https://tbox.zontesmotor.com/zontespkeapp/api` |
| 测试 | `https://www.ifino.com:8081/zontespkeapp/api` |

> 旧域名 `https://m.zontes.com/BoxApp/ashx/...` 仍出现在二进制里，属于历史接口（H5 与旧版 App），新接口已迁移到 `tbox` 域。

---

## 2. 鉴权

### 2.1 登录

```
POST /auth/oauth2/token
Content-Type: application/x-www-form-urlencoded
Authorization: Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u
X-Request-DeviceId: <设备 UUID>
X-Request-DeviceModel: iPhone
X-Request-AppVersion: 1.67
```

Basic 值解码为：`tayo-cloud-drp-gateway:2024@Tayo.`

**关键**：网关会校验设备头，缺少 `X-Request-DeviceId` 直接返回 `HTTP 400 {"code":4000,"msg":"非法请求"}`；版本号过低会返回「您的 APP 版本过低」。实测：

| 请求 | 结果 |
| --- | --- |
| 只有 6 个表单参数 | 400 非法请求 |
| + `X-Request-AppVersion` | 400 非法请求 |
| + `X-Request-DeviceId` | **401**（进入账号校验，密码错即 401） |

因此 `deviceId` 是必须的，且 `appVersion` 要上报官方版本号（`1.67`），不能用自己的版本号。

表单字段：

| 字段 | 值 |
| --- | --- |
| `grant_type` | `password` |
| `usercode` | 账号（手机号） |
| `credential` | App 通道：MD5(密码)；Web 通道：明文密码 |
| `brand` | `升仕`（两字中文，UTF-8） |
| `lang` | `CH` |
| `sys` | `209` = App 通道，`212` = Web 通道 |
| `deviceSign` | 仅 App 通道：`01:` + MD5(设备号 + 机型 + 版本) |

**两个通道的区别（实测）**：

| 通道 | 结果 | 令牌 scope |
| --- | --- | --- |
| `sys=209`（App） | 401「非法请求」 | 需要 mPaaS RPC 签名，纯 HTTP 拿不到 |
| `sys=212`（Web） | **200 成功** | `message.read` / `message.write` |

Web 通道能登录、能拿 `accessToken` / `refreshToken` / 用户信息，但 `/pkeapp/**` 车辆接口会返回
`401 当前资源无权限`（scope 不足）。App 通道的令牌才有车辆权限。

App 通道的 401 与 mPaaS RPC 有关，尚未打通。官方 App 的实际登录走：

```
POST https://mgw.mpaas.cn-hangzhou.aliyuncs.com/mgw.htm
operation-type: com.tayo.msbox.login
x-mgs-encryption: 1
```

请求体信封（已还原）：

```
01 | u24be(512) | RSA-4096 PKCS#1 密文(16B AES key) | 0x0b | u24be(ctLen) | AES-128-CBC 密文
```

- AES：128-CBC，IV=0，PKCS#7，可选 gzip；RSA 公钥在 `Info.plist:mPaaSCrypt/PubKey`。
- 响应是纯 AES-CBC 密文，用同一把 AES key 解。
- 业务参数：`usercode`、`password`、`grant_type=password`、`lang=CH`、`sys=209`、`brand`、`deviceSign="01:"+MD5(deviceId+deviceModel+CFBundleShortVersionString)`。

**唯一阻塞点**：`sign` 头由 SecurityGuard 的 native `signRequest`（requestType=4）生成，
覆盖 `ts`（毫秒时间戳），服务端校验新鲜度（≥56 分钟返回 7003）。
`sign` 不是 MD5/HMAC，100+ 种拼接均返回 7002。
拿到一次新鲜合法 `sign` 后，本地可复现整条登录：
`python tools/mgw_login_try.py forge --sign <32hex> --ts now`。
详见 `analysis/out/mgw_login_report.md`。

`APIClient.login` 目前枚举 `sys` 通道，优先车辆权限；拿不到时保留已有 seed 会话，不覆盖。

> **2026-12-08 补充（msbox / com.tayo.msbox）**：
> - 新版网关的登录字段是 **`password`**（明文），不是 `credential`；用 `credential` 会直接返回
>   `{"code":4000,"msg":"您的 APP 版本过低…"}`。
> - `ifino:8081` 与 `m.zontes.com/zontesapp` 的 `sys=209 + password` 仍被版本网关拦；
>   `sys=212` 可登录，但 token 只有 `message.read/write`，调 `/pkeapp/**` 返回 401。
> - 解密后的 msbox（`msbox_0.3.1_decrypted.ipa`）确认：登录走 **mPaaS mgw**，
>   信封是 `01 | u24(512) | RSA-4096 PKCS#1 | 0x0F | u24(ctLen) | AES-128-CBC`，
>   明文是 **JSON**（不是 form），先 gzip；
>   `sign` 用的是固定 secret `94bd...&` 的 **MD5**，不是 SecurityGuard。
> - 用 `proxypin_export_2026-12-08.har` 做已知明文比对后，已实测 **`result-status: 1000`**，
>   拿到 `sys=209` 的 accessToken（scope 仍写 message，但网关按 sys 放行车辆接口）。
>   关键修正：body 是 JSON、`deviceSign = "01:"+MD5(deviceId+deviceModel+appVersion)`、信封 flag `0x0F`。
> - 实现见 `TayoCore/MPaaSLogin.swift`，默认启用；失败回退明文通道。
> - `APIClient.login` 顺序：mgw（默认）→ ifino 209 → H5 209/212 → 生产枚举；支持 refreshToken 续期。
> - 完整证据与协议见 [11-msbox登录协议逆向](11-msbox登录协议逆向.md)。

### 2.2 业务请求

```
POST /pkeapp/...
Content-Type: application/x-www-form-urlencoded
X-Token: <access_token>
X-Request-DeviceId: <设备 UUID>
X-Request-DeviceModel: iPhone
X-Request-AppVersion: 1.67
```

> 令牌头字段就是 `X-Token`，不是标准的 `Authorization: Bearer`。
> 设备头与登录一致，统一由 `APIClient.applyCommonHeaders` 注入。

---

## 3. 接口清单

> 路径均为相对基址。参数列为反汇编中可确认的字段，未确认的标注「待抓包」。

### 3.0 请求方法与鉴权（来自官方 App 抓包）

官方 1.67 的业务接口全部是 **GET**，只带 `X-Token`：

```
GET /zontespkeapp/api/pkeapp/motor/getMyMotorList?source=myList
X-Token: <accessToken>
```

- 用 POST 调同一路径会返回 `Request method 'POST' is not supported`
- 业务请求**不要**带 `Authorization: Basic`，带了会被判成无效令牌
- `X-Token` 来自 mPaaS 加密网关 `https://mgw.mpaas.cn-hangzhou.aliyuncs.com/mgw.htm`
  （`operation-type: com.tayo.msbox.login`，body 为 `x-mgs-encryption: 1` 密文，纯 HTTP 无法复现）

因此 App 侧用「令牌种子」过渡：CI 从仓库 Secret `TAYO_SEED_TOKEN` 注入
`Resources/seed_token.txt`，首次启动直接使用；过期后在「设置 → 云端令牌」粘贴新令牌。


### 3.1 车辆

| 方法 | 路径 | 主要参数 | 说明 |
| --- | --- | --- | --- |
| POST | `/pkeapp/motor/getMyMotorList` | — | 我的车辆列表 |
| POST | `/pkeapp/motor/changeMotor` | `pkeCode` | 切换当前车辆 |
| POST | `/pkeapp/gx/pke/carData/getHomeData` | — | 首页聚合数据 |
| POST | `/pkeapp/gx/pke/carData/getUserCenterData` | — | 我的页面数据 |
| POST | `/pkeapp/gx/pke/carData/getMenu` | — | 菜单 |
| POST | `/pkeapp/gx/pke/carData/getAuthMenuList` | — | 授权菜单 |
| POST | `/pkeapp/gx/pke/carData/getDataService` | — | 数据服务开关 |
| POST | `/pkeapp/gx/pke/carData/motorRemarkName` | `pkeCode`, `remarkName` | 车辆备注 |
| POST | `/pkeapp/gx/pke/carData/pkeFaultJson` | `pkeCode` | PKE 故障码 |
| POST | `/pkeapp/gx/pke/carData/getAppVersion` | `sys` | App 版本 |

### 3.2 固件

| 方法 | 路径 | 主要参数 | 说明 |
| --- | --- | --- | --- |
| GET | `/pkeapp/gx/pke/version/getFirmWareList/redis/{pkeCode}` | `pkeCode` | 当前车型全部固件分组（`LCM固件` 即仪表固件） |
| GET | `/pkeapp/gx/pke/version/getFirmWareHistory/{pkeCode}` | `pkeCode` | 当前车型历史固件分组（同样含 `LCM固件`） |
| GET | `/pkeapp/gx/pke/version/getInstrumentList` | `firmware=<machinetype>`, `itemCode` | **按仪表机型**查版本；`machinetype` 来自仪表二维码（如 `ZT150X_1.62`） |
| GET | `/pkeapp/file/baseUrl` | — | 文件基址（图片 / 固件 / PDF） |
| GET | `/pkeapp/gx/pke/version/pushtime/...` | — | 升级预约 |

> **当前车型的仪表固件不需要扫码**：`getFirmWareList/redis/{pkeCode}` /
> `getFirmWareHistory/{pkeCode}` 的 `LCM固件` 分组就是当前车型的仪表固件与历史版本。
> `getInstrumentList` 只用于“按仪表机型查询”（二维码里的 `machinetype`），
> 且 `firmware` 是必填参数，只传 `itemCode` 会返回 400。

### 3.3 授权 / 钥匙

| 方法 | 路径 | 主要参数 |
| --- | --- | --- |
| POST | `/pkeapp/gx/pke/authorization/getList` | — |
| POST | `/pkeapp/gx/pke/authorization/addAuthorization` | `carId`, `phoneCode`, `startTime`, `endTime`, `password` |
| POST | `/pkeapp/gx/pke/authorization/cancelAuthorization` | `authId` |
| POST | `/pkeapp/gx/pke/authorization/getAuthHistoryList` | `pageNum`, `pageSize` |
| POST | `/pkeapp/gx/pke/authorization/getAuthorizedHistoryList` | `pageNum`, `pageSize` |
| POST | `/pkeapp/gx/pke/replacePart/applyClearKey` | `reason`, `pkeCode` |
| POST | `/pkeapp/gx/pke/loginInfo/isDifferentDevice` | — |

### 3.4 消息

| 方法 | 路径 | 主要参数 |
| --- | --- | --- |
| GET | `/pkeapp/message/getAlertMessage` | — |
| GET | `/pkeapp/message/getNotice` | —（旧公告，当前返回空数组） |
| GET | `/pkeapp/message/getNotificationList/{page}/{size}` | 路径参数 |
| GET | `/pkeapp/message/getAlarmRecordList/{page}/{size}` | 路径参数 |
| POST | `/pkeapp/message/hideNotification` | `messageId` |

> 官方通知与异常记录**必须用路径参数**，`?pageNum=&pageSize=` 会返回 `No static resource`。
> 通知条目字段：`id` / `title` / `iContent`（HTML，可能含 base64 图片）/ `createTime` / `isRead`。

### 3.4.1 服务网点（商城域名）

| 方法 | 路径 | 主要参数 |
| --- | --- | --- |
| POST | `https://m.zontes.com/zontespkeapp/api/ma/sh/DRPShopComments/nearestShops/{page}/{size}` | JSON：`longitude`, `latitude` |
| POST | `.../DRPShopComments/pageByCityCode/{page}/{size}` | JSON：`cityCode`, `brand` |

> 门店字段：`shopName` / `shopAddress` / `linkManMobile` / `hours` / `starValue` / `gdCoordinateX` / `gdCoordinateY`。

### 3.5 轨迹

| 方法 | 路径 | 主要参数 |
| --- | --- | --- |
| GET | `/pkeapp/hbaseLocation/selectByCarCodeHbase/{pkeCode}` | `carCode`, `startTime`, `endTime` |
| GET | `/pkeapp/hbaseLocation/deleteByCarCodeHbase` | `carCode`, `startDateTime`, `endDateTime` |

> 查询路径**带 pkeCode**，`carCode` 还要再放一次 query；返回点位数组（`latitude` / `longitude` / `speed` / `time`）。

> 历史版本还有 `getHistoryPathNew`（`m.zontes.com/BoxApp/ashx/Common/common.ashx`），返回结构与 HBase 接口不同，新版只保留 HBase 接口。

---

## 4. 响应结构

云端返回并非统一包装，实际见过三种：

```json
{ "code": 0, "msg": "ok", "data": { ... } }
{ "resultCode": 200, "message": "ok", "result": [ ... ] }
[ { ... }, { ... } ]
```

因此 `APIClient` 只做「HTTP 200 + 能解析成 JSON」的校验，业务错误码交给 `JSONObject` 容错读取：

- 业务码：`code` / `status` / `resultCode`，非 0/200 抛错
- 错误文案：`msg` / `message` / `error`
- 列表：依次尝试 `data` / `list` / `rows` / `result`

### 4.1 字段命名容错

同一字段在不同接口里出现过 `pkeCode` / `PKECode` / `pkecode` 三种写法，因此 `JSONObject.string("pkeCode", "PKECode", "pkecode", "PkeCode")` 采用候选键名读取。

新增字段时**只加候选键名，不要改调用方**，这是长期维护的关键约定。

---

## 5. 固件字段映射

`getFirmWareHistory` / `getFirmWareList` 的条目字段与 `FirmwareItem` 的对应：

| 云端字段（候选） | 模型字段 | 说明 |
| --- | --- | --- |
| `firmwareID` / `id` | `id` | 唯一键 |
| `versionName` / `version` | `versionName` | 展示版本 |
| `versionCode` | `versionCode` | 排序用 |
| `iType` / `type` | `type` | 见下 |
| `itemCode` | `modelCode` | 车型过滤 |
| `firmware` / `firmwarePath` / `url` | `downloadURL` | 下载地址 |
| `crc32` / `crcCode` | `crc32` | 校验 |
| `fileSize` / `size` | `fileSize` | 校验 |
| `versionDescr` / `descr` | `releaseNotes` | 更新说明 |
| `createTime` | `createdAt` | 发布时间 |

`iType` 到 `FirmwareType` 的映射（`FirmwareType.from(rawType:)`）：

- 含 `meter` / `dash` / `instrument`，或值为 `1` → 仪表
- 含 `ecu`，或值为 `2` → ECU
- 含 `pke`，或值为 `3` → PKE
- 其余 → 其他

> 若实车返回的 `iType` 不是上述约定，只需改这一个函数。

---

## 6. 错误处理约定

| 场景 | 处理 |
| --- | --- |
| 401 / 403 | 清空登录态，回到登录页 |
| 超时 | 提示「网络超时」，保留本地数据 |
| 业务码非 0 | 直接展示服务端 `msg` |
| JSON 结构变化 | 不崩溃，字段为空时展示 `--` |

---

## 7. 抓包补充建议

下列参数未能从二进制确认，建议用 mitmproxy 抓一次真实请求补齐：

| 接口 | 待确认 |
| --- | --- |
| `getMyMotorList` | 是否需要 `userId` |
| `getHomeData` | 返回字段全貌（决定首页展示项） |
| `getFirmWareHistory` | 分页参数是否存在 |
| `selectByCarCodeHbase` | 轨迹点编码格式（压缩串 / 数组） |
