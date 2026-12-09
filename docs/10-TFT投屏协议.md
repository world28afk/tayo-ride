# ShiRide 1.3.28 → 升仕 TFT 投屏协议（EasyConn）逆向规范

目标样本：`refer/ShiRide-1.3.28.apk`（SHA-256 见文末证据索引）
反编译基线：
- Java：`%TEMP%\shiride_src\sources`（jadx 1.5.1 默认模式）
- Java（可读方法体）：`%TEMP%\shiride_simple\sources`（`jadx -m simple`，本文件的行号默认引用这一份）
- 字节码：`%TEMP%\shiride_smali\*.smali`（baksmali 2.5.2，classes2.dex）
- Native：`lib/arm64-v8a/libc9x.so`（APK 内），IDA 反编译 + 常量表解密

> 说明：本文所有“协议行为”都以**手机端（ShiRide）实际执行的代码**为准；TFT 固件不可见，凡涉及 TFT 内部语义的推断均标注 `[推断]`。

---

## 0. 结论速览

| 项 | 结论 |
| :-- | :-- |
| 传输 | 纯 TCP，无 TLS，无 UDP |
| 角色 | **手机是服务端**：监听 10920/10921/10922；TFT 反向连入 |
| 发现 | mDNS/Bonjour 服务类型 `_EasyConn._tcp`；网关回退端口 **10930** |
| 探测 | 手机主动连 TFT 的候选端口，发 PXC `0x70000010`，收 `0x70000011 {"status":true}` |
| 控制通道 | TCP **10922**，PXC 帧（16B 头，小端） |
| 媒体控制通道 | TCP **10921**，Media 帧（8B 头，小端） |
| 视频通道 | TCP **10920**，拉模式：TFT 发 `0x0072`，手机回 `4B LE 长度 + Annex-B 访问单元` |
| 鉴权 | 手机自建 **RSA-1024** 密钥；`NONEwithRSA`（PKCS#1 v1.5，无摘要）签名 TFT 的 HUID；Base64 后放进 JSON 的 `encryptedHUID` |
| 二维码 | 任意绝对 URI + query，关键字段 `ssid/pwd/auth/sn/mac/machinetype/modelid/action/name` |
| 视频编码 | H.264 Baseline@3.1，Surface 输入，Annex-B，每帧前置 AUD，IDR 前带 SPS/PPS |
| 心跳/重连 | 无显式心跳、无自动重连；靠“每帧请求”和 5s/18s/24s 超时判死 |

---

## 1. 角色、端口与拓扑

### 1.1 端口表

| 端口 | 方向 | 用途 | 证据 |
| :-- | :-- | :-- | :-- |
| 10922 (`0x2AAA`) | TFT → 手机 | 控制通道（PXC） | `iq0.smali:1423,1533-1600`（`x(addr,0x2AAA)`，`"control"`） |
| 10921 (`0x2AA9`) | TFT → 手机 | 媒体控制通道（Media） | `iq0.smali:1435,1602-1620`（`"media-control"`） |
| 10920 (`0x2AA8`) | TFT → 手机 | 视频通道（拉帧） | `iq0.smali:1447,1622-1640`（`"video"`） |
| 10930 (`0x2AB2`) | 手机 → TFT | 网关回退探测端口 | `vhb.smali:3181-3200`（`0x2AB2`，`am2.b=DEFAULT_GATEWAY`） |
| 任意（NSD 通告） | 手机 → TFT | NSD 发现到的服务端口（探测用） | `vhb.smali:3050-3190`（`kl2.d` → `wl2(host,port,NSD)`） |

监听实现：`a49.x(InetAddress,int)` 绑定手机在 TFT 网络上的本地 IPv4，`backlog=8`、`SO_REUSEADDR`、`soTimeout=1000`（`defpackage/a49.java:2167-2183`）。
接受连接时只允许“探测成功的 IP 集合”内的对端：`set.contains(accept.getInetAddress())`，否则关闭（`defpackage/a49.java:779-819`）。

> 附注：`com/shiride/app/feature/tft/external/TftExternalDisplayUserService` 是 shell/root 下的“物理屏接管”Binder 服务（`am start --display`、屏幕开关、旋转恢复），**不参与** EasyConn 线上协议，本文不展开。

### 1.2 时序（端到端）

```
TFT                                  手机(ShiRide)
 |  (二维码: ssid/pwd/auth/sn/mac/...)  |
 |<--------- 用户扫码，手机加入 TFT AP ---|
 |                                      |
 |  ① mDNS: _EasyConn._tcp (或 网关:10930)
 |<========== 手机浏览/回退 ============|
 |                                      |
 |<-- ② TCP 连接 TFT:PORT -------------|
 |--- ③ PXC 0x70000010 {"phoneType","packageName"} -->|
 |<-- ④ PXC 0x70000011 {"status":true} --------------|
 |         (探测连接随后关闭)             |
 |                                      |
 |  ⑤ 手机开始监听 10922 / 10921 / 10920 |
 |--- ⑥ TCP → 手机:10922 (control) --->|
 |--- ⑦ PXC 0x10010 CLIENT_INFO(JSON) ->|
 |<-- ⑧ PXC 0x10011 CLIENT_INFO_REPLY --|
 |--- ⑨ PXC 0x10000 / 0x20000 --------->|
 |<-- ⑩ PXC 0x10001 / 0x20001 ----------|
 |                                      |
 |--- ⑪ TCP → 手机:10921 (media-control)>
 |--- ⑫ Media 0x0010 EasyConnVideoRequest ->
 |<-- ⑬ Media 0x0011 {ver=2,w,h,[ext]} -|
 |--- ⑭ Media 0x0070/0x0080 启动编码 ---->|
 |                                      |
 |--- ⑮ TCP → 手机:10920 (video) ------>|
 |--- ⑯ Media 0x0072 (每帧请求) -------->|
 |<-- ⑰ u32le len + Annex-B AU ---------|
 |         ... 循环 ⑯/⑰ ...             |
```

---

## 2. 二维码（TFT 仪表信息）

### 2.1 解析入口

`defpackage/km2.c(String)`（`defpackage/km2.java:28-147`），由 `TftQrScannerActivity.w()` 调用（`.../qr/TftQrScannerActivity.java:312-349`，`km2.c` 在 327 行），结果类型 `defpackage/wz8`。

### 2.2 格式

二维码内容 = **任意绝对 URI，必须带 query**，例如：

```
shiride://tft?ssid=SS_TFT_1234&pwd=12345678&auth=WPA2-PSK&sn=SN2024xxxx&mac=AA:BB:CC:DD:EE:FF&machinetype=SS_TFT&modelid=12&action=1&name=升仕仪表
```

> 注意：`machinetype` 以 `JD_` 开头会被业务层（`ns1.a`）拒绝，上面的示例特意用了 `SS_` 前缀。

解析规则（逐条对应 `km2.c`）：

| 规则 | 值 | 证据 |
| :-- | :-- | :-- |
| 先 `trim()` | 去首尾空白 | `km2.java:36` |
| 空串 | 抛 `EMPTY` | `km2.java:38-40` |
| 最大长度 | 16384 字符 | `km2.java:41-43` |
| 必须是绝对 URI | `URI.isAbsolute()` | `km2.java:45-48` |
| 必须有 query | `getRawQuery()!=null` | `km2.java:49-52` |
| query 参数上限 | 128 个 | `km2.java:56-59` |
| 分隔 | `&`；`k=v`；无 `=` 视为空值 | `km2.java:56-86` |
| 解码 | `URLDecoder.decode(..., UTF-8)`，非法百分号编码抛 `MALFORMED_ENCODING` | `km2.java:69-81` |
| 大小写 | 已知字段按 `Locale.ROOT` 小写匹配；未知字段保留原始大小写 | `km2.java:92-121` |
| 重复键 | 取**最后一个**值（`ob1.I(list)`） | `km2.java:21-22` |
| 必需字段 | `ssid` 非空 | `km2.java:102-105,143` |

### 2.3 字段表

`wz8` 构造顺序（`defpackage/wz8.java:17-28`，`km2.java:123-140`）：

| # | 字段（规范名） | 二维码 key（别名） | 类型 | 说明 |
| :-- | :-- | :-- | :-- | :-- |
| a | `modelId` | `modelid` / `model_id` / `model-id` | Int? | 仪表型号 ID；`zh8.r()` 解析，失败为 null |
| b | `sn` | `sn` | String? | 序列号 |
| c | `action` | `action` | Int? | 扫码动作码；语义未在客户端分支（见 §2.4） |
| d | `ssid` | `ssid` | String | **必填非空**，WiFi SSID |
| e | `password` | `pwd` / `password` / `pass` | String? | WiFi 密码（日志中脱敏） |
| f | `auth` | `auth` | String? | 安全模式字符串 |
| g | `name` | `name` | String? | 显示名 |
| h | `mac` | `mac` | String? | 仪表 MAC（日志中脱敏） |
| i | `machineType` | `machinetype` / `machine_type` / `machine-type` | String? | 机型串 |
| j | `unknown` | 其余所有 key | Map<String,String> | 透传，保留原始 key |

### 2.4 业务校验（扫码后、连 WiFi 前）

`defpackage/ns1.a(wz8)`（`defpackage/ns1.java:8-74`，`ns1.smali:40-330`）：

1. `machineType` 以 `"JD_"` 开头 → **拒绝**（`ns1.smali:47-52`）
2. `mac == null` → 拒绝
3. `ssid` 为空 → 拒绝
4. `password == null || password.isEmpty()` → 拒绝
5. `auth.trim().uppercase(Locale.ROOT)` 必须属于：
   `""`, `WPA-PSK`, `WPA2-PSK`, `WPA/WPA2-PSK`, `WPA_PSK`, `WPA2`, `WPA3-SAE`, `WPA3`, `SAE`
   （`ns1.java:6`，`ns1.smali:12-27`）

WiFi 连接侧接受的安全模式（`s69.smali:295-515`）：`WPA3-SAE`、`WPA2-PSK`、`WPA3`、`WPA2`、`WEP`、`SAE`、`""`、`WPA/WPA2-PSK`、`WPA_PSK`、`WPA-PSK`；WEP 走“手动连接”提示。

`action` / `modelId` 只被写入 Intent extras（`c39.smali:277,303`：`tft_model_id`、`tft_qr_action`），**客户端没有基于 action 的分支逻辑**，可安全透传。`[推断]` action 供 TFT/服务端区分“绑定/切换/维护”等场景。

> **本实现差异（真机适配）**：Zontes 仪表二维码实测可能只带 `ssid` + `machinetype`
> （AP 为开放网络，没有 `mac`/`pwd`），或者把密码放在 `OTA_WIFI_PWD` 一类键里。
> 因此 App 端放宽为：
> - `ssid` 必填；密码可空（走 `NEHotspotConfiguration(ssid:)` 开放网络）；
> - `mac` 可选（只用于日志）；
> - 兼容别名：`ssid`/`wifi`/`wifi_ssid`/`OTA_WIFI`，
>   `pwd`/`password`/`OTA_WIFI_PWD`/`wifi_pwd`，`mac`/`bssid`/`wifi_mac`。
>
> 这样 `ssid=A004DC0D308A6958&machinetype=AJ_MZB102_...` 这类二维码也能继续连。

---

## 3. 发现（Discovery）

### 3.1 mDNS

- 服务类型：`_EasyConn._tcp`（`sk2.smali:1152` 注册、`d1a.smali:6805` 浏览）
- 手机用 `NsdManager.discoverServices("_EasyConn._tcp", PROTOCOL_DNS_SD, listener)`
- 解析到 `host/port` 后构造候选 `wl2(host, port, am2.a=NSD)`（`vhb.smali:3120-3200`）
- **不使用 TXT 记录**（`ml2.smali`/`ll2.smali` 无 `getAttributes`）

### 3.2 网关回退

`vhb.smali:3160-3200`：若存在 IPv4 网关，追加候选 `wl2(gateway, 10930, am2.b=DEFAULT_GATEWAY)`。

### 3.3 手机热点模式（Android 专有）

`am2.c = PHONE_HOTSPOT`：手机开热点时，遍历本机 `/24~ /30` 子网内的地址逐个探测（`vz8.b(String)` 校验同子网且非本机/非网关/非网络号，`defpackage/vz8.java:41-90`）。iOS 无法程序化开热点，移植时可忽略此分支。

### 3.4 探测预算

`a49.C(...)`（`defpackage/a49.java:190-372`）：
- 总预算 **4500 ms**（`:366`）
- 每个候选连接超时 = `min(剩余时间, 1500ms)`，下限 1ms（`:338-345`，`Const.L_MIN_WIFI_RESULT=1500`）
- NSD 浏览窗口：有网关 1500ms，无网关 6000ms（`defpackage/m29.java:104-136`）

---

## 4. 探测握手（Probe）

手机主动连候选 `host:port`，发一个 PXC 包，读一个 PXC 包，然后关闭连接。

### 4.1 请求

- 命令：`0x70000010`（1879048208）
- body：UTF-8 JSON

```json
{"phoneType":"Android","packageName":"com.shiride.app"}
```

证据：`defpackage/ax0.java:286-298`（`m(socket,addr,timeout,Integer)`），包体 55 字节。

### 4.2 响应

- 期望命令：`0x70000011`（1879048209）
- body：JSON，`status` 为布尔或字符串 `"true"`（大小写不敏感）
- 判定：`a.a == 0x70000011 && body.length > 0 && status == true`
- 其它情况 → 候选被拒（`cm2.e = REJECTED_RESPONSE`）

证据：`defpackage/ax0.java:300-322`。

### 4.3 Hex 示例

请求（71 字节 = 16 头 + 55 体）：

```
10 00 00 70 47 00 00 00 57 00 00 70 00 00 00 00
7B 22 70 68 6F 6E 65 54 79 70 65 22 3A 22 41 6E
64 72 6F 69 64 22 2C 22 70 61 63 6B 61 67 65 4E
61 6D 65 22 3A 22 63 6F 6D 2E 73 68 69 72 69 64
65 2E 61 70 70 22 7D
```

响应（31 字节）：

```
11 00 00 70 1F 00 00 00 0E 00 00 70 00 00 00 00
7B 22 73 74 61 74 75 73 22 3A 74 72 75 65 7D
```

---

## 5. PXC 帧（控制通道 + 探测）

### 5.1 帧格式（小端）

| 偏移 | 长度 | 类型 | 字段 |
| :-- | :-- | :-- | :-- |
| 0 | 4 | u32 | `cmd` |
| 4 | 4 | u32 | `totalLen` = 16 + bodyLen |
| 8 | 4 | u32 | `totalLen XOR cmd`（校验） |
| 12 | 4 | u32 | 保留，恒 0 |
| 16 | N | bytes | body（≤ 1 MiB） |

写：`defpackage/a49.java:119-156`（`H()`）。
读：`defpackage/wza.java:10-36`（`wza.a()`），校验 `totalLen>=16`、`(cmd^totalLen)==magic`、body≤上限（控制通道上限 `1 MiB`，见 `j39.smali:713`）。

### 5.2 控制通道命令表（手机视角）

TFT → 手机；`ack` 表示手机回包。

| cmd | 手机行为 | 回包 | 证据 |
| :-- | :-- | :-- | :-- |
| `0x10000` | 记录并确认 | `0x10001` 空体 | `j39.smali:2137,1753-1830` |
| `0x10010` | **CLIENT_INFO 握手** | `0x10011` JSON | `j39.smali:2138,1751-1770` → `a49.j()` |
| `0x103E0` | CHECK_SN 校验流程 | `0x103E1` 空体 → 之后 `0x201C0` 结果 | `j39.smali:2139` → `a49.i()` |
| `0x10450` | 校时请求 | `0x10451` 时间 JSON | `j39.smali:2140,1566-1610` |
| `0x10690` | 保留请求 | `0x10691` 空体 | `j39.smali:2141,1519-1549` |
| `0x20000` | 记录为 CAR_DATA 连接 + 确认 | `0x20001` 空体 | `j39.smali:2142,1753-1830` |
| `0x201C1` | CHECK_SN 结果确认 | 无 | `j39.smali:2143,1401-1517` |
| `0x70000000` | 保留请求 | `0x70000001` 空体 | `j39.smali:2144,1354-1400` |
| `0x70000001` | 仅记录（不回复） | 无 | `j39.smali:2145,1346-1353` |
| `0x10020` `0x10040` `0x103A0` `0x10430` `0x10460` `0x10600` `0x10750` `0x10780` | 兼容 ACK | `cmd+1` 空体 | `jl2.smali:10-60`，`j39.smali:905-1100` |
| 其它 | 仅记录/忽略 | 无 | `j39.smali:1120-1200` |

> 控制端口可承载**多条**连接：`kv1` 循环 accept，每条命名 `control#N`（`kv1.smali:1228-1273`）。`0x20000` 所在的连接被登记为 `CAR_DATA`，`0x201C0` 结果就发到该连接（`j39.smali:1861-1880`，`a49.i()`）。

### 5.3 CLIENT_INFO（TFT → 手机，`0x10010`）

body = JSON（`defpackage/a49.java:1068-1151`）。手机读取：

| 字段 | 类型 | 必需 | 说明 |
| :-- | :-- | :-- | :-- |
| `HUID` 或 `huid` | String | **是** | TFT 身份串；≤117 字节（RSA-1024 PKCS#1 上限） |
| `enableSockServerAuth` | Bool | 否（默认 false） | 是否强制视频请求携带签名 |
| `supportSyncCorrectTime` | Bool | 否（默认 false） | 是否要求 `0x10451` 带 `dateTime` |
| `channel` | String | 否 | 渠道号；`"21312"`/`"21313"` 决定时间格式 |

缺失 `HUID` → 错误 `The TFT CLIENT_INFO did not include an HUID.`；同一会话内 HUID/开关不一致 → `Conflicting TFT CLIENT_INFO in one session`（`a49.java:1086-1096,1141-1147`）。

### 5.4 CLIENT_INFO_REPLY（手机 → TFT，`0x10011`）

手机先让 native 生成 3 个键，再追加固定字段（`a49.java:1112-1130`）：

```json
{
  "phoneUUID": "<UUID>",
  "publicKey": "<X.509 DER 的 Base64>",
  "encryptedHUID": "<Base64(NONEwithRSA_Sign(HUID_bytes))>",
  "pxcVersion": "1.0.2",
  "phoneBrand": "<Build.BRAND>",
  "phoneModel": "<Build.MODEL>",
  "phoneOsVersion": "<SDK_INT 字符串>",
  "phoneOs": "Android",
  "package": "com.shiride.app",
  "versionCode": 0,
  "token": 0,
  "bluetoothName": "ShiRide",
  "supportH264IFrame": true,
  "supportFunction": 0,
  "appVersionFingerPrint": "<versionName>"
}
```

- 前 3 个键由 `libc9x.so` 的 `a0` 生成，键名已从 native 常量表解出（见 §8.4）。
- 其余键由 Java 追加（`a49.java:1119`）。
- `versionCode` 是 `PackageInfo.getLongVersionCode()`，取不到时 0。

### 5.5 CHECK_SN（`0x103E0` / `0x103E1` / `0x201C0` / `0x201C1`）

`a49.i()`（`a49.java:972-1066`）：

1. TFT 发 `0x103E0`，body = JSON：`{"sn":"...","client_set":"..."}`（两者都可缺省，`defpackage/b0b.java:11-33`）
2. 手机回 `0x103E1` 空体
3. 手机等待 `CAR_DATA` 就绪（`0x20000` 已到达）最多 **5 s**
4. 手机在 CAR_DATA 连接上发 `0x201C0`：

```json
{"isOk":true,"errCode":0,"errMsg":"","id":"<sn>","client_set":"<client_set 或 easy_conn>"}
```

5. TFT 回 `0x201C1` 空体；手机记录 `CHECK_SN result acknowledged on CAR_DATA connection #N`

注意：**手机并不真正校验 SN**，只是回显 `isOk=true`（`a49.java:1015-1027`）。

### 5.6 校时（`0x10450` → `0x10451`）

`defpackage/mm2.java:10-35`：

```json
{
  "time": <epochMillis>,
  "currentTime": <epochMillis + tzOffsetMillis>,
  "currentTimeZone": "<TimeZone.getID()>",
  "dateTime": "<dd.MM.yyyy HH:mm:ss:SSS 或 dd:MM:yyyy HH:mm:ss:SSS>"
}
```

`dateTime` 仅在 TFT 声明 `supportSyncCorrectTime=true` 时附带；格式由 `channel` 决定（`"21312"`/`"21313"` → `dd:MM:yyyy ...`）。

---

## 6. 媒体控制通道（端口 10921）

### 6.1 帧格式（小端）

| 偏移 | 长度 | 类型 | 字段 |
| :-- | :-- | :-- | :-- |
| 0 | 2 | u16 | `cmd` |
| 2 | 2 | u16 | `bodyLen`（≤ 65535） |
| 4 | 4 | u32 | 保留 0 |
| 8 | N | bytes | body |

写：`a49.l0()`（`a49.java:1324-1343`）；读：`a49.u()`（`a49.java:1764-1779`）。

### 6.2 命令表

| cmd | 方向 | body | 手机回包 | 证据 |
| :-- | :-- | :-- | :-- | :-- |
| `0x0010` | TFT→手机 | `EasyConnVideoRequest`（§6.3） | `0x0011` | `a49.java:1796-1810` |
| `0x0011` | 手机→TFT | 见 §6.4 | — | `a49.java:1836-1842` |
| `0x0020` | TFT→手机 | 任意 | **不回包**（仅静默，高频） | `a49.java:1782-1794,1880-1888` |
| `0x0030` | TFT→手机 | 任意 | `0x0031`：`int32 5002, int32 1` | `a49.java:1890-1898` |
| `0x0040` | TFT→手机 | 任意 | `0x0041` 空体 | `a49.java:1900-1906` |
| `0x0060` | TFT→手机 | 任意 | `0x0061`：`{"state":0}` | `a49.java:1908-1918` |
| `0x0070` | TFT→手机 | 任意 | 启动编码器（无直接回包） | `a49.java:1920-1941` |
| `0x0080` | TFT→手机 | 任意 | 同上（别名） | `a49.java:1944-1945` |
| 其它 | — | — | `0x7F02` 空体，然后抛错断链 | `a49.java:1946-1949` |

> `0x0020` / `0x0040` / `0x0060` / `0x0030` 的 TFT 侧语义固件不可见；手机侧只做上述机械响应。`[推断]` `0x0020` 可能是“请求关键帧/保活”，`0x0040` 可能是“取一帧”的旧路径。

### 6.3 EasyConnVideoRequest（`0x0010` body，小端）

解析：`defpackage/jy7.java:26-60`；字段：`defpackage/nm2.java:5-32`。

| 偏移 | 类型 | 字段 | 说明 |
| :-- | :-- | :-- | :-- |
| 0 | u16 | `width` | 请求宽（≥16） |
| 2 | u16 | `height` | 请求高（≥16） |
| 4 | i32 | `fps` | 帧率（≥0） |
| 8 | i32 | `wantedEncoder` | 必须 **2**，否则拒绝 |
| 12 | i32 | `supportedCodecs` | 编解码位掩码（透传） |
| 16 | u16 | `minQuality` | 质量下限枚举 |
| 18 | u16 | `maxQuality` | 质量上限枚举 |
| 20 | i32 | `bitrate` | 请求码率（≤0 → 默认 3,000,000） |
| 24 | u8 | `captureMode` | 透传 |
| 25 | u8 | `touchMode` | 透传 |
| 26 | u8 | `orientation` | 透传 |
| 27 | u8 | `displayId` | 透传 |
| 28 | u8 | `videoType` | 透传 |
| 29 | u8 | `supportExtendedProtocol` | 非 0 时回包多 1 字节 |
| 30 | u16 | 保留 | 解析时跳过 |
| 32 | … | `encryptedHuid` | UTF-8 字符串，去掉尾部 `\0`；≤ body 末尾 |

最小长度 24 字节（无扩展字段）；`<24` → `Video configuration body is too short.`

### 6.4 视频协商回包（`0x0011`）

`a49.java:1836-1842`：

```
i32  version = 2
u16  alignedWidth  = width  & ~15
u16  alignedHeight = height & ~15
u8   supportExtendedProtocol   // 仅当请求的 supportExtendedProtocol != 0
```

Hex（1920×1080，扩展位=1）：

```
11 00 09 00 00 00 00 00  02 00 00 00  80 07  38 04  01
```

### 6.5 手机侧校验与协商

`a49.v()`（`a49.java:2013-2165`）：

1. **签名校验**：`TftNativeAuth.a(publicKey, request.encryptedHuid, tftHuid, enableSockServerAuth)`
   失败 → `The TFT video request failed HUID verification.`
2. `wantedEncoder != 2` → 拒绝
3. 对齐后 `width/height ≤ 4096` 且 `w*h ≤ 8,388,608`
4. `fps ≤ 60`，`bitrate ≤ 20,000,000`
5. 协商：
   - `fps = min(request.fps > 0 ? request.fps : 30, 配置帧率)`
   - `bitrate = min(request.bitrate > 0 ? request.bitrate : 3_000_000, 质量档上限)`
6. 生成 `TftVideoProfile(width,height,fps,bitrate,mime="video/avc",iFrameIntervalSec=5)`（`defpackage/h69.java:5-36`）

---

## 7. 视频通道（端口 10920）

### 7.1 拉模式

TFT 每要一帧就发一个 Media 帧 `cmd=0x0072`（`a49.E()`，`a49.java:496-545`）：

- 只接受 `0x0072`；其它命令 → `Unsupported command 0x.... on the TFT video channel.`
- 首次请求 5 s 超时 → `The TFT did not request its first H.264 frame within 5s.`
- 已有过帧后 5 s 无请求 → `The TFT stopped requesting H.264 frames.`

### 7.2 帧封装

手机对每个 `0x0072` 回**恰好一个**帧包（`a49.m0()`，`a49.java:1345-1707`；写包 `bu8` case 8，`bu8.smali`）：

```
u32le  auLength
byte[] auLength 字节的 Annex-B 访问单元
```

- 有帧：`auLength > 0`
- 无帧（编码器暂时没产出）：写 **4 个 0 字节**（`auLength=0`）作为占位/保活（`pq8` case 10，`pq8.smali:2064-2110`，常量数组 `00 00 00 00`）
- 单帧上限 8 MiB；空帧直接报错（`bu8.smali` case 8）
- 整包写入超时 **5000 ms** → `TFT video write exceeded 5000ms`（`defpackage/m59.java:16-40`）

### 7.3 H.264 码流格式：Annex-B

证据链：

1. `defpackage/ye3.java:6-11`：`START_CODE = {00 00 00 01}`，`AUD = {00 00 00 01 09 F0}`（NAL type 9 + primary_pic_type 0xF0）。
2. 编码输出规范化（`bk5.smali:1040-1100`）：
   - 若 AU 内没有 NAL type 9（AUD）→ 前置 `00 00 00 01 09 F0`
   - 关键帧：若缺少 SPS(7) 或 PPS(8) → 前置缓存的 SPS/PPS
   - 因此 **每帧都是 Annex-B，且以 AUD 开头；IDR 帧必带 SPS+PPS**
3. `ye3.c(byte[])` 还兼容 AVCC 输入（4 字节大端长度前缀）并转 Annex-B（`ye3.java:60-140`），说明手机端可能拿到 AVCC 或 Annex-B，但**上线前统一成 Annex-B**。

### 7.4 帧 Hex 示例

`0x0072` 请求（8 字节）：

```
72 00 00 00 00 00 00 00
```

回一帧 1000 字节 AU：

```
E8 03 00 00 00 00 00 01 09 F0 ... (994 字节 NAL 数据)
```

---

## 8. 鉴权层（TftNativeAuth + libc9x.so）

### 8.1 Java 侧入口

`com/shiride/app/feature/tft/service/TftNativeAuth.java`：

```java
static { System.loadLibrary("c9x"); }                                  // :8-10
private native String  a0(Context, PrivateKey, String, String, byte[]); // :18  签名
private native boolean a1(Context, PublicKey, byte[], byte[], boolean); // :20  验签
public  String  b(PrivateKey k, ky8 id, String huid) { ... a0(ctx,k,id.a,id.b,huid.getBytes()) } // :87-95
public  boolean a(PublicKey k, String sigB64, String huid, boolean requireAuth) { ... a1(...) } // :30-85
```

- 身份对象 `ky8(phoneUuid, publicKeyBase64)`（`defpackage/ky8.java:5-29`）
- 密钥库：`my8`，SharedPreferences `tft_easyconn_identity`，键 `phone_uuid` / `rsa_public_x509` / `rsa_private_gcm_v1`（`defpackage/my8.java:11-17,52-57`）
- **RSA-1024**：`KeyPairGenerator.initialize(1024)`（`my8.java:174-176`），自检强制 `modulus.bitLength()==1024`（`my8.java:27-31`）
- 公钥编码：`publicKey.getEncoded()`（X.509 SubjectPublicKeyInfo DER），`Base64.encodeToString(..., NO_WRAP)`（`my8.java:178`）
- 私钥：Android Keystore 包裹 + AES-GCM 二次保护（`my8.java:188-260`），iOS 侧等价用 Keychain

### 8.2 签名方案（native 反编译证据）

`libc9x.so` 的 `JNI_OnLoad` 注册 8 个 native（`q0..q5,a0,a1`），`a0` 位于 `0x203318`、`a1` 位于 `0x203F6C`（ELF `.rela.dyn`：`0x227D48..0x227D70`）。

`a0` 反编译（IDA，`sub_203318`）关键路径：

1. 参数校验：`data` 1..117 字节、`phoneUuid` 1..128、`publicKeyB64` 1..512（`0x2033xx`）
2. `sub_208120(env, privateKey, 1, data)`：
   - `FindClass("java/security/Signature")`
   - `Signature.getInstance("NONEwithRSA")`
   - `initSign(PrivateKey)` → `update(data)`
3. 调 `Signature.sign()`，断言结果长度 **== 128**
4. `Base64.getEncoder().encodeToString(sig)`
5. `new JSONObject()`，`put` 三次：`phoneUUID`、`publicKey`、`encryptedHUID`
6. `toString()` 返回

`a1` 反编译（`sub_203F6C`）：

1. `sig` 长度：128 → 验签；0 → 返回 `!requireAuth`；其它 → false
2. `Signature.getInstance("NONEwithRSA")` → `initVerify(PublicKey)` → `update(data)` → `verify(sig)`

解密出的 native 常量（XOR 常量表 + LCG，见 §8.4）：

| 用途 | 字符串 |
| :-- | :-- |
| 签名类 | `java/security/Signature` |
| 工厂 | `getInstance` / `(Ljava/lang/String;)Ljava/security/Signature;` |
| 算法 | **`NONEwithRSA`** |
| 初始化 | `initSign` / `(Ljava/security/PrivateKey;)V`；`initVerify` / `(Ljava/security/PublicKey;)V` |
| 更新/输出 | `update` / `([B)V`；`sign` / `()[B`；`verify` / `([B)Z` |
| Base64 | `java/util/Base64` / `getEncoder` / `()Ljava/util/Base64$Encoder;` / `encodeToString` / `([B)Ljava/lang/String;` |
| JSON | `org/json/JSONObject` / `<init>` / `put` / `(Ljava/lang/String;Ljava/lang/Object;)Lorg/json/JSONObject;` / `toString` / `()Ljava/lang/String;` |
| JSON 键 | `phoneUUID`、`publicKey`、`encryptedHUID` |
| 错误 | `java/lang/IllegalArgumentException` / `Invalid TFT authentication input` |

> 注：`.so` 里还存在字符串 `SR_NATIVE_RSA_2048_PKCS1_V15`、`SR_NATIVE_SHA256`、`SR_NATIVE_OBFUSCATION_V1`，但**实际签名路径是 `NONEwithRSA` + 128 字节输出 + 117 字节输入上限**，与 RSA-1024 完全一致；`SR_NATIVE_*` 是自检/KAT 的标签，不是本次调用的算法。

### 8.3 安全语义

- 被签名内容 = **TFT 的 HUID 原始 UTF-8 字节**（不是哈希）
- 签名 = RSA 私钥对 PKCS#1 v1.5（block type 1）编码块的原始运算（`NONEwithRSA`）
- 输出 = 128 字节，Base64（标准字母表、带 `=` 填充、无换行）
- TFT 在视频请求里回显该 Base64 串（`encryptedHuid`）；手机用自己的公钥验签 → 证明“对端确实拿到了本会话的签名”
- `enableSockServerAuth=false` 时允许空签名（兼容老固件）

### 8.4 native 常量表解密算法（可复现）

每个字符串 = 一段字节表 `T[n]`，逐字节：

```
n0 = 608135816
for i in 0..len-1:
    a   = n ^ KEY
    v16 = a ^ (a >>> 16)
    t   = (2146121005 * v16) mod 2^32
    v17 = (-2073254261 * (t ^ (t >>> 15))) mod 2^32
    x   = (v17 ^ (v17 >>> 16)) >>> ((i*8) & 0x18)
    out[i] = ((T[i] - 29*i - 7) & 0xFF) ^ (x & 0xFF)
    n   = (n - 1640531527) mod 2^32
```

参考实现（已用它解出上表全部字符串）：

```java
static String dec(byte[] b, int off, int len, int seed, int k) {
    int n = seed; StringBuilder sb = new StringBuilder();
    for (int i = 0; i < len; i++) {
        int a = n ^ k; int v16 = a ^ (a >>> 16);
        int t = 2146121005 * v16; int v17 = -2073254261 * (t ^ (t >>> 15));
        int x = (v17 ^ (v17 >>> 16)) >>> ((i * 8) & 0x18);
        int raw = (b[off + i] - 29 * i - 7) & 0xFF;
        sb.append((char) ((raw ^ x) & 0xFF));
        n = n - 1640531527;
    }
    return sb.toString();
}
// 例：dec(so, 0xD5ED, 21, 608135816, 0x23629364) == "()Ljava/lang/String;"
```

---

## 9. 视频编码参数

`uz8`（`defpackage/uz8.java`）+ `bk5.smali`：

| 参数 | 值 | 证据 |
| :-- | :-- | :-- |
| MIME | `video/avc` | `h69.java:6` |
| profile | 1（Baseline） | `uz8.smali:4640-4648` |
| level | `0x200`（Level 3.1） | `uz8.smali:4650-4658` |
| color-format | `0x7F000789`（COLOR_FormatSurface） | `uz8.smali:4509-4520` |
| bitrate | 协商值 | `uz8.smali:4523-4535` |
| frame-rate | 协商值 | `uz8.smali:4536-4548` |
| i-frame-interval | **5 秒** | `uz8.smali:4549-4560` |
| bitrate-mode | 设备支持时设置（VBR） | `uz8.smali:4591-4600` |
| latency | 0 | `uz8.smali:4660-4670` |
| prepend-sps-pps-to-idr-frames | 1（SDK≥29） | `uz8.smali:4672-4685` |

码率自适应（`wu8` + `a49.m0()`）：1 s 统计窗口；拥塞时降到 70%（下限 `max(800kbps, 40% ceiling)`）；恢复时每窗口 +5%（上限 ceiling）；30 s 冷却；通过 `MediaCodec.setParameters({"video-bitrate": n})` 下发（`a49.java:1497-1516`）。

---

## 10. 超时、错误与生命周期

| 场景 | 超时/行为 | 证据 |
| :-- | :-- | :-- |
| 探测总预算 | 4500 ms | `a49.java:366` |
| 单候选探测 | `min(剩余,1500ms)` | `a49.java:338-345` |
| 控制/媒体/视频通道 accept | 18000 ms | `a49.java:851-857` |
| 已 accept 的 socket `soTimeout` | 12000 ms | `a49.java:796` |
| 首帧请求 | 5000 ms | `a49.java:559-564` |
| 帧间无请求 | 5000 ms | `a49.java:563-564` |
| 编码器出帧等待 | 首次 5000 ms / 后续 200 ms | `a49.java:1670-1693` |
| 单帧写 socket | 5000 ms | `m59.java:16-40` |
| 会话到首帧总预算 | 24000 ms | `defpackage/wr.java:187-211` |
| CHECK_SN 等待 CAR_DATA | 5000 ms | `a49.java:1032` |
| 自动重连 | **无** | 无相关代码/字符串 |
| 显式心跳 | **无** | 无相关代码/字符串 |

会话结束原因（`TftProjectionService`）：用户停止、Wi-Fi 切换、MediaProjection 撤销、编码器错误、通道断开。UI 侧提示文案见 `a49.d0()/j0()`（`a49.java:158-166`）。

---

## 11. 移植到 iOS 的关键差异与决策

| 点 | Android | iOS 方案 |
| :-- | :-- | :-- |
| 加入 TFT WiFi | `WifiNetworkSpecifier` / `WifiManager` | `NEHotspotConfigurationManager`（需 Hotspot Configuration 权限）；WEP 不支持 |
| mDNS | `NsdManager` `_EasyConn._tcp` | `NWBrowser` `.bonjour(type:"_EasyConn", domain:"local.")` |
| 网关回退 | `LinkProperties` 取网关 → `:10930` | 无公开 API；用 `getifaddrs()` 取本机 IPv4，按 `/24` 推测 `.1`，并配合 mDNS |
| 监听绑定 | 绑定到 TFT 网络的本地 IPv4 | `NWListener` + `NWParameters.requiredInterfaceType = .wifi` |
| 屏幕采集 | `MediaProjection` | **必须** ReplayKit Broadcast Upload Extension（普通 App 不能全屏采集） |
| 编码 | MediaCodec Surface | VideoToolbox（`VTCompressionSession`，Baseline，5s GOP） |
| 码流 | 已是 Annex-B | VideoToolbox 输出 AVCC → 需转 Annex-B（`TFTClient.swift` 的 `H264AnnexB`） |
| 签名 | `NONEwithRSA`（PKCS#1 v1.5，无摘要） | `SecKeyCreateSignature(key, .rsaSignatureRaw, HUID原始字节)`。**不要手工拼 `EM`**：`.rsaSignatureRaw` 自己会做 PKCS#1 v1.5 填充，手工再填一次会二次填充，签名长度对但内容全错。 |
| 公钥编码 | X.509 SPKI Base64 | `SecKeyCopyExternalRepresentation` 给的是 PKCS#1 `RSAPublicKey`，**必须手工包 SPKI** 再 Base64 |
| 密钥规格 | RSA-1024 | `SecKeyCreateRandomKey(sizeInBits: 1024)`；若系统拒绝则用 OpenSSL 生成后导入 |

**iOS 权限/配置（必须）**

- `Info.plist` → `NSLocalNetworkUsageDescription`（本地网络权限）
- `Info.plist` → `NSBonjourServices` 包含 `_EasyConn._tcp`
- Hotspot Configuration entitlement（`com.apple.developer.networking.HotspotConfiguration`）
- 若用 ReplayKit 采集：Broadcast Upload Extension + App Group（主 App 与扩展共享帧/会话）

### 未确定 / 需实测

1. `phoneOs` 是否必须为 `"Android"`：TFT 固件可能按该字段分支。建议首版沿用 `"Android"`，联调后再试 `"iOS"`。
2. `package` / `versionCode` / `bluetoothName` 是否被 TFT 使用：客户端只写不读，`[推断]` 仅展示/日志。
3. 媒体命令 `0x0020` / `0x0030` / `0x0040` / `0x0060` 的 TFT 语义（手机侧行为已确定）。
4. `action` / `modelId` 的业务含义。
5. TFT 是否要求 `control#0` 上先完成 `0x10000` 再发 `0x10010`（客户端两种顺序都能处理）。
6. 多控制连接（`control#N`）的触发条件：`[推断]` TFT 在需要 CAR_DATA 时另开一条。
7. 探测包与 CLIENT_INFO 的 `packageName/package` 是否被 TFT 白名单校验：首版建议沿用 `com.shiride.app`（Swift 骨架的 `TFTCompat.packageName`）。

### 11.1 iOS 侧 NONEwithRSA 的落地校验（必做）

`NONEwithRSA` 等价于“对 PKCS#1 v1.5 block type 1 的编码块做原始私钥运算”。iOS 落地时：

1. **直接传 HUID 原始 UTF-8 字节**：`SecKeyCreateSignature(key, .rsaSignatureRaw, M)`；
2. `.rsaSignatureRaw` 内部会做 PKCS#1 v1.5（block type 1）填充，不要再手工拼 `EM`；
3. 用 Java 端 `Signature("NONEwithRSA")` 对同一 HUID 生成的签名做逐字节对比
   （同一密钥下 PKCS#1 v1.5 是确定性的，应完全一致）；
4. 验签同样传原始字节：`SecKeyVerifySignature(pub, .rsaSignatureRaw, M, sig)`。

> 0.6.13 之前的实现先拼 `00 01 FF..FF 00 M` 再交给 `.rsaSignatureRaw`，
> 造成二次填充。TFT 会判定 HUID 验证失败，表现是「通道能连、视频请求一直被拒」。

如果第 2 步在某些系统版本被拒绝，改用 OpenSSL：
`RSA_private_encrypt(EM.len, EM, out, rsa, RSA_PKCS1_PADDING)`。
不要用 `.rsaSignatureMessagePKCS1v15SHA256`——那会先做 SHA-256 并加 DigestInfo，与固件不兼容。

---

## 12. 证据索引

| ID | 证据 | 位置 |
| :-- | :-- | :-- |
| E1 | 二维码解析、字段、校验 | `defpackage/km2.java:28-147`；`defpackage/wz8.java:5-28` |
| E2 | 扫码结果校验（JD_/mac/pwd/auth） | `defpackage/ns1.java:6-74`；`ns1.smali:40-330` |
| E3 | 端口 10922/10921/10920 与三通道 | `iq0.smali:1423,1435,1447,1533-1640`；`u39.smali:600-780` |
| E4 | 网关回退 10930、NSD 候选 | `vhb.smali:3120-3200` |
| E5 | 探测请求/响应 JSON | `defpackage/ax0.java:273-323` |
| E6 | PXC 帧写入 | `defpackage/a49.java:119-156` |
| E7 | PXC 帧读取/校验 | `defpackage/wza.java:10-36` |
| E8 | 控制通道命令分发表 | `j39.smali:2135-2146` |
| E9 | CLIENT_INFO 解析与回包 | `defpackage/a49.java:1068-1151` |
| E10 | CHECK_SN 流程 | `defpackage/a49.java:972-1066`；`defpackage/b0b.java:11-33` |
| E11 | 校时 JSON | `defpackage/mm2.java:10-35` |
| E12 | Media 帧读写 | `defpackage/a49.java:1324-1343,1764-1779` |
| E13 | 媒体命令分发 | `defpackage/a49.java:1782-1949` |
| E14 | 视频请求字段布局 | `defpackage/jy7.java:26-60`；`defpackage/nm2.java:5-32` |
| E15 | 协商回包 0x0011 | `defpackage/a49.java:1836-1842` |
| E16 | 视频请求校验/协商 | `defpackage/a49.java:2013-2165` |
| E17 | 拉帧与 5s 超时 | `defpackage/a49.java:496-581`；`defpackage/m59.java:16-40` |
| E18 | 帧前缀 u32le + Annex-B | `bu8.smali` case 8；`pq8.smali:2064-2110` |
| E19 | Annex-B/AUD/SPS/PPS 规则 | `defpackage/ye3.java:6-140`；`bk5.smali:1040-1100` |
| E20 | MediaCodec 参数 | `uz8.smali:4500-4690` |
| E21 | 码率自适应 | `defpackage/wu8.java`；`a49.java:1497-1600` |
| E22 | native 声明与调用 | `TftNativeAuth.java:8-95` |
| E23 | 密钥生成/存储/编码 | `defpackage/my8.java:19-260` |
| E24 | native JNI 注册表与函数地址 | `libc9x.so` `.rela.dyn` `0x227D48..0x227D70`；IDA `sub_203318`/`sub_203F6C` |
| E25 | native 算法/键名常量 | `libc9x.so` 解密结果（§8.4 片段） |
| E26 | 会话状态机/超时 | `defpackage/k29.java`；`TftProjectionService.java:2040-2126`；`wr.java:187-211` |

样本 SHA-256：

```
APK       : 02FA2671A78D02E22A5A666FCF86B6A56ECF629D4611004574AEE4F9E86EF583
libc9x.so : 4896c05e7b566244acaf919aa034ac7b49a78372f05abcc54ddeaf2957c5138e
```

---

## 13. 复现步骤（从 APK 到本文结论）

```powershell
# 1) Java 源码（默认模式，行号引用 %TEMP%\shiride_src）
%TEMP%\jadx\bin\jadx.bat -r -d %TEMP%\shiride_src refer\ShiRide-1.3.28.apk

# 2) 可读方法体（simple 模式，行号引用 %TEMP%\shiride_simple）
%TEMP%\jadx\bin\jadx.bat -m simple -r -d %TEMP%\shiride_simple refer\ShiRide-1.3.28.apk

# 3) 字节码（baksmali 2.5.2）
#    先解出 classes.dex / classes2.dex，再：
java -jar baksmali-2.5.2.jar d classes2.dex -o %TEMP%\shiride_smali

# 4) native
#    解出 lib/arm64-v8a/libc9x.so，IDA 载入；
#    JNI 注册表在 .rela.dyn：0x227D48..0x227D70 → a0=0x203318, a1=0x203F6C
#    （IDA 可能把 a0 吞进 0x2028D0，需 set_func_end(0x2028D0,0x203318) 后 add_func(0x203318)）

# 5) 常量表解密：见 §8.4 的 Java 片段
```

复现要点：
- `jadx` 默认模式对 `a49` 的大方法会输出 `Method dump skipped`，必须用 `-m simple`（或 smali）才能看到方法体。
- `libc9x.so` 的字符串全部是“字节表 + LCG/XOR”加密，`strings` 只能看到 `SR_NATIVE_*` 这类标签；JSON 键名必须解密常量表或反编译 `a0` 才能得到。

