# msbox（com.tayo.msbox）登录协议逆向记录

> 样本：`refer/com.tayo.msbox_0.3.1_decrypted.ipa`（msbox 0.3.1 / build 117，**已解密**）
> 旧样本：`refer/com.tayo.msbox_0.3.1_encrypted.ipa`（FairPlay 加密，`cryptid=1`，只能看符号与 `__DATA` 常量）
> 目标：把它的登录协议抄到 TayoRide，并补齐功能差距。

---

## 1. 解密后的结论

解密包里 `LC_ENCRYPTION_INFO_64.cryptid = 0`，`__TEXT` 熵约 6.68，代码/字符串可读。
主二进制里能直接定位到：

| 项 | 值 |
| --- | --- |
| 登录入口 | `sub_10014B518`（`msbox.AuthenticationError` 所在模块） |
| 登录方式 | **mPaaS `mgw.htm`**，不是自建代理 |
| mgw 地址 | `https://mgw.mpaas.cn-hangzhou.aliyuncs.com/mgw.htm` |
| 业务基址 | `https://tbox.zontesmotor.com/zontespkeapp/api` |
| AppId | `ALIPUBF8E25C4190939` |
| ProductId | `ALIPUBF8E25C4190939_ANDROID`（抓包发的是 ANDROID） |
| Operation | `com.tayo.msbox.login` |
| RSA 公钥 | RSA-4096，PEM 与官方 `Info.plist:mPaaSCrypt/PubKey` **完全相同** |
| 签名 | **MD5**，secret `94bd6c898efe5876923c5d0daf6c6ee6` |

> 旧结论「自建 RSA+AES+MD5 代理」只对了一半：确实是 RSA+AES+MD5，但传输层就是
> 官方 mPaaS mgw 的信封，只是把 SecurityGuard 的 `sign` 换成了固定 secret 的 MD5。

---

## 2. 登录链路（从解密代码还原）

### 2.1 JSON 与 deviceSign

`sub_10014F804` 组装：

```json
[{"_requestBody":{
  "lang":"CH",
  "deviceSign":"01:<md5>",
  "password":"<明文密码>",
  "grant_type":"password",
  "usercode":"<账号>",
  "brand":"升仕",
  "sys":209
}}]
```

`deviceSign` 由 `sub_10014F69C` 生成（反汇编字面量容易误读，已用成功抓包校准）：

```
deviceId  = NSUserDefaults["com.tayo.msbox.device-id"]
            （不存在则随机 24 位，前缀 TEMP-；请求头用去掉前缀的值）
deviceSign = "01:" + MD5(去掉 TEMP- 的 deviceId + "Xiaomi 25067PYE3C;17" + "v1.60")
```

### 2.2 ts

`sub_10014FB68` 把毫秒时间戳按 64 进制编码：

```
alphabet = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/"
ts = 从高位到低位，每 6 bit 取一个字符
例：1796393965972 -> "Q91R9cK"
```

### 2.3 sign（该通道的 MD5）

`sub_10014B518` 的拼接顺序（反汇编已逐条核对）：

```
content = "Operation-Type=com.tayo.msbox.login&Request-Data="
        + base64(上面的 JSON)
        + "&Ts=" + ts
sign    = MD5("94bd6c898efe5876923c5d0daf6c6ee6&" + content)
```

### 2.4 明文 body

加密前就是 **JSON**（不是 form）：

```json
[{"_requestBody":{
  "lang":"CH",
  "deviceSign":"01:...",
  "password":"<明文>",
  "grant_type":"password",
  "usercode":"<账号>",
  "brand":"升仕",
  "sys":209
}}]
```

> 之前误判成 form，是因为 `operationType/requestData` 是官方 `com.tayo.msbox.login`
> 的 RPC 参数名；msbox 直接把这层 JSON 作为 `requestData` 的等价物发出去，
> 服务端按 `operation-type` 头识别，**接受 JSON**。

### 2.5 信封（`sub_100150410` / `sub_100150150`）

```
01 | u24be(rsaLen) | RSA-4096 PKCS#1 v1.5(16B AES key) | 0x0F | u24be(aesLen) | AES-128-CBC
```

- 明文先 **gzip**（`0x0F` 表示 gzip；`0x0B` 也能过，但必须 gzip）；
- AES-128-CBC，**IV=0**，**PKCS#7**；
- 16 字节 AES key 从 `0123456789...+/` 里随机取 16 个字符；
- RSA 公钥就是官方那把（RSA-4096）。

### 2.6 请求头

```
Content-Type: application/json
did: TEMP-<24位>                  # 完整设备 ID
x-request-deviceid: <24位>        # 去掉 TEMP-
x-request-devicemodel: Xiaomi 25067PYE3C;17
x-request-appversion: v1.60
appid: ALIPUBF8E25C4190939
platform: ANDROID
workspaceid: dev
productid: ALIPUBF8E25C4190939_ANDROID
productversion: 10.2.3.1
version: 2
operation-type: com.tayo.msbox.login
ts / sign / signtype: 0
x-app-sys-id: com.tayo.msbox
x-mgs-encryption: 1
x-content-encoding: mgss
```

`deviceSign` 的正确公式（从成功抓包反推）：

```
deviceSign = "01:" + MD5(去掉 TEMP- 的 deviceId + deviceModel + appVersion)
           = "01:" + MD5("eyO6VlzmiRdAJBOnEy175tiK" + "Xiaomi 25067PYE3C;17" + "v1.60")
```

> 反汇编里 `sub_10014F69C` 引用了 `x-request-deviceid` 字面量，容易误读；
> 用成功抓包做已知明文比对后确认，实际拼的是 **deviceModel**。

---

## 3. 服务端实测（2026-12-08）

用 `proxypin_export_2026-12-08.har` 里 msbox 的成功登录做已知明文比对：

| 请求 | 结果 | 说明 |
| --- | --- | --- |
| 加密 JSON + `0x0F` + gzip + 正确 sign | **`1000`** | 返回 `{"code":200,"msg":"认证成功","data":{"accessToken":"..."}}` |
| 加密 JSON + `0x0B` + gzip + 正确 sign | **`1000`** | 服务端两个 flag 都接受，前提是 gzip |
| 加密 JSON + `0x0F` + 不 gzip | `3003 数据解密失败` | `0x0F` 要求 gzip |
| 加密 form + 正确 sign | `7002` | 服务端不按 form 解析，sign 也对不上 |
| 加密 JSON + 错误 deviceSign/JSON | `7002 验签失败` | 签名覆盖 base64(JSON)，deviceSign 在 JSON 里 |

抓包里的成功请求：

```text
did = TEMP-eyO6VlzmiRdAJBOnEy175tiK
x-request-deviceid = eyO6VlzmiRdAJBOnEy175tiK
ts = Q9J8L55
sign = 25133819ac872365bdb0f18935b7bcbc
result-status = 1000
响应 accessToken 的 JWT: sys=209, sub=Z***
```

已用同一套代码**本地重新登录**验证：`result-status: 1000` →
`GET /pkeapp/motor/getMyMotorList` 200、`GET /pkeapp/gx/pke/carData/getHomeData` 200。

**结论**：msbox **确实用自建/自定义的 MD5 签名**，但它能通过官方 mgw；
之前 7002 的原因是我们把 body 做成了 form，并且 deviceSign 用了
`x-request-deviceid` 而不是 `deviceModel`。修正后 209 登录完全可用。

---

## 4. 代码落地

`TayoRide/Packages/TayoCore/Sources/TayoCore/MPaaSLogin.swift`：

- 内置 RSA-4096 公钥（PKCS#1 DER，base64）；
- `MPaaSLoginClient.login(account:password:)` 完整实现：
  - `deviceSign = "01:" + MD5(deviceId + deviceModel + appVersion)`
  - JSON（固定 key 顺序）→ gzip → AES-128-CBC(IV=0, PKCS#7)
  - 16B key → RSA-4096 PKCS#1
  - 信封 `01 | u24(512) | RSA | 0x0F | u24(ctLen) | AES`
  - `sign = MD5(secret& + "Operation-Type=...&Request-Data=" + base64(JSON) + "&Ts=" + ts)`
  - 请求头 `did`（完整）、`x-request-deviceid`（去掉 TEMP-）、`x-content-encoding: mgss`
- 响应解密（同一把 AES key，自动 gunzip）→ 解析 `accessToken` / `refreshToken`。

开关：

- `APIClient.Configuration.useMPaaSLogin`（默认 **`true`**）；
- 设置 → 登录通道 → **msbox mgw 登录（209）**；
- 失败自动回退到 `ifino` / H5 明文通道。

> 默认值：`appVersion = "v1.60"`、`deviceModel = "Xiaomi 25067PYE3C;17"`、
> `platform = "ANDROID"`、`productId = ..._ANDROID`，与成功抓包一致。

---

## 5. 功能对照（msbox vs TayoRide）

| 功能 | msbox | TayoRide 现状 | 本次处理 |
| --- | --- | --- | --- |
| 登录 | mgw + RSA/AES/MD5 | 通道枚举，缺 209 | 新增 `MPaaSLoginClient`，默认启用，实测拿到 `sys=209` token |
| 控车页 8 项车况 | 总里程/小计/前后胎压/最快速度/保养/电压/GPS | 部分有，展示分散 | 首页新增前后胎压（正常/偏高/偏低）+ 最快速度/保养/电压/GPS |
| 滑动解锁 | 有 | 按钮 | 新增 `SlideToUnlock` |
| 打开坐垫/油箱 | 双卡片 | 网格按钮 | 控车区改为双大卡 |
| 蓝牙钥匙 / 无感控车 | 有（近/中/远 + 校准 + 总开关 + 后台权限） | 只有云端数字钥匙 | 新增 `ProximityKeyManager` + `BluetoothKeyView` |
| 车辆定位 | 顶部定位条 | 有地图页 | 首页新增定位条 |
| 行程页 | 累计里程/时长/最快速度 + 轨迹回放 | 有统计与轨迹，无回放 | `TrackHistoryView` 新增轨迹回放动画 |
| 加油记录 | 金额/单价自动算升数、累计油费、95#、单条百公里 | 手动升数、累计油量、每公里 | 新增金额/油品/累计油费/单条百公里 |
| 我的 | 切换车辆/主题/导出日志 | 有设置/退出 | 新增切换车辆、主题（跟随系统/浅/深）、导出日志 |
| 小组件 | 小/中/大/圆形/行内 | 无 | 新增应用内预览 `WidgetGalleryView` |
| Apple Watch | 同步 + 手表解锁 | 无 | 应用内 Watch 预览 |
| 通知 | 车辆状态 + 控车结果 | 仅云端消息 | 新增 `NotificationManager` |
| 打赏 | 有 | — | **按需求不做** |

---

## 6. 待办

1. 官方 209 已经通过 msbox 的 mgw MD5 通道拿到（`result-status:1000`，`getMyMotorList` / `getHomeData` 均 200），**不再依赖 SecurityGuard**。
2. 如果以后官方换 workspace / appId，改 `MPaaSLoginClient.Configuration` 的 `appId/productId/workspaceId/signSecret` 即可。
3. 真实 WidgetKit / watchOS target 需要 App Group 与独立签名，当前是应用内预览。
4. `tools/msbox_capture.js` 仍保留：用于在设备上抓任意 App 的 RSA/AES/NSURLSession 细节。
