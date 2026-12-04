# BLE 协议规范（车机 ↔ 手机）

> 来源：`com.tayo.msbox 1.67` 逆向，`BLEViewModel` 全量反汇编
> 参考实现：`TayoRide/Packages/TayoCore/Sources/TayoCore/BLEProtocol.swift`、`BLEPayloadCipher.swift`
> 交叉验证脚本：`tools/proto_ref.py`（含固定测试向量）

---

## 1. GATT 结构

| 角色 | UUID |
| --- | --- |
| Service | `6E400001-B5A3-F393-E0A9-E50E24DCCA9E` |
| 写特征（手机 → 车） | `6E400002-B5A3-F393-E0A9-E50E24DCCA9E` |
| 通知特征（车 → 手机） | `6E400003-B5A3-F393-E0A9-E50E24DCCA9E` |

这是 Nordic UART Service（NUS）的标准布局，车机侧把串口数据原样透传。

### 1.1 扫描与识别

- 原版过滤条件：`peripheral.name contains "PKE"`（`-[BLEViewModel centralManager:didDiscoverPeripheral:...]`）
- `mcuid` 来自广播包 `kCBAdvDataManufacturerData` 的十六进制串
- 原版对该十六进制串做固定区间截取；不同批次车机长度可能不同，新版把截取规则做成可配置（`BLEProtocol.mcuid(fromManufacturerData:range:)`，默认整串）

### 1.2 连接后的动作

1. `discoverServices([6E400001...])`
2. 找到 `6E400002` → 记为写特征
3. 找到 `6E400003` → `setNotifyValue(true)`
4. 立刻发送握手帧，等待随机码

---

## 2. 帧语法

### 2.1 手机 → 车（请求）

```
*BT,<pkeCode>,10,<channel>,<mark>[,<payload>]#
```

| 字段 | 说明 |
| --- | --- |
| `*BT` | 请求前缀（固定） |
| `<pkeCode>` | 车辆 PKE 码，来自云端车辆档案 |
| `10` | 固定常量（原版硬编码，语义未确认，可能是协议版本） |
| `<channel>` | 通道号，3 位数字，见下表 |
| `<mark>` | 指令标记或序号 |
| `<payload>` | 可选载荷 |
| `#` | 结束符（固定） |

### 2.2 车 → 手机（响应）

```
*AT,<pkeCode>,10,<channel>,<a>[,<b>...]#
```

解析规则（对应 `-[BLEViewModel datawithStr:]`）：

1. 取第一个 `*AT` 到其后第一个 `#` 之间的内容
2. 去掉 `*AT` 与 `#`
3. 按 `,` 分割，得到 `["", pke, "10", channel, args...]`
4. `parts[3]` 为通道，`parts[4...]` 为参数

> 实现注意：分割后第一个元素是空串，所以通道下标是 **3** 而不是 2。这是原版分支逻辑里 `count == 5 / 6 / 11` 的来源。

---

## 3. 通道表

| channel | 方向 | 语义 | 参数 |
| --- | --- | --- | --- |
| `001` | 双向 | 控制指令（加密签名） | 请求：`mark, signature`；响应：`mark, "1"/"0"` |
| `007` | 双向 | 记录/参数指令（明文） | 请求：`mark, param`；响应：`subCmd, ack` |
| `008` | 车 → 手机 | 握手随机码 | `randomCode`（十六进制串） |
| `011` | 双向 | 固件起始 / 分片大小 | 请求：`文件名, 字节数, crc32`；响应：`packSize` |
| `012` | 双向 | 固件分片 / 分片数量 | 请求：`序号, 长度, hex数据`；响应：`序号, 状态` |

---

## 4. 指令标记（mark）

从 `sendMarkWithPkeCode:mcuid:mark:WithBlock:fail:` 的全部 10 个调用点提取：

| mark | 语义 | 调用点 |
| --- | --- | --- |
| `1` | 上锁 | `-[DYMotoBLEHomeController lockAction]`、`-[ZTBLEAutoUnlockManager sendLockAction]` |
| `2` | 解锁 | `-[DYMotoBLEHomeController unlockAction]`、`-[ZTBLEAutoUnlockManager sendUnlockAction]` |
| `5` | 开启油箱盖 | `-[DYMotoBLEHomeController tankAction]` |
| `6` | 开启座垫 | `-[DYMotoBLEHomeController cushionAction]` |
| `7` | 握手 / 刷新随机码 | `-[BLEViewModel refreshWithPkeCode:WithLockBlock:unlockBlock:]` |

### 4.1 握手

```
手机: *BT,<pke>,10,001,7#
车机: *AT,<pke>,10,008,<randomCode>#
```

`randomCode` 是后续所有控制指令签名所需的二次密钥。

### 4.2 控制指令

```
手机: *BT,<pke>,10,001,<mark>,<signature>#
车机: *AT,<pke>,10,001,<mark>,1#   // 成功
      *AT,<pke>,10,001,<mark>,0#   // 失败
```

---

## 5. 载荷签名算法

原实现：`-[BLEViewModel sendMarkWithPkeCode:mcuid:mark:WithBlock:fail:]`
底层：`+[AESManager AES128Encrypt:key:]`、`+[AESManager AES128Encrypt2:key:]`

### 5.1 算法步骤

设：

- `K0 = "TAYOBTa1YCWc2gTS"`（16 字节 ASCII，硬编码）
- `M = mcuid`（十六进制串，来自广播包）
- `R = randomCode`（十六进制串，来自通道 008）
- `P = pkeCode`（UTF-8 字符串）

则：

```
enc1 = AES128-ECB( bytes(M), key = bytes(K0) )   # 无填充，长度须为 16 的倍数
        // 返回十六进制串

enc2 = enc1 的字节数组，把 [12..16) 与 bytes(R)[0..4) 逐字节异或
        // 返回十六进制串

pkeHex = hex( bytes(P) )
if len(pkeHex) <= 15:
    pkeHex 右补 "00" 直到 16 个字符

enc3 = AES128-ECB( bytes(pkeHex), key = bytes(enc2) )
        // 返回十六进制串

signature = enc3
```

> 关键点：**被加密的明文是 pkeCode 本身**，不是业务参数。业务动作由明文 `mark` 表达，`signature` 只承担鉴权作用。

### 5.2 固定测试向量

```
pkeCode    = "PKE1234567890AB"          # 必须 16 字符
mcuid      = "a1b2c3d4e5f60718293a4b5c6d7e8f90"
randomCode = "1a2b3c4d"

signature  = "05ecb06d2ba643ba6231f70c6553ceff"
```

该向量同时存在于：

- `tools/proto_ref.py`（Python 参考实现）
- `TayoCoreTests.testSignatureVector`（Swift 单测）

两端必须一致，否则说明 AES 模式（ECB / PKCS7）或异或位置写错了。

### 5.3 容易踩的坑

| 坑 | 说明 |
| --- | --- |
| 用了 CBC 或 PKCS7 | 原版是 `kCCOptionECBMode`，无 IV、**无填充**；明文长度须为 16 的倍数，否则 CCCrypt 返回 -4303 |
| 密钥补零方向 | 密钥不足 16 字节时**右侧**补 0 |
| 异或位置 | 是密文的第 12..16 字节，不是明文 |
| 补零长度 | `pkeHex` 补到 **16 个十六进制字符**（8 字节），不是 16 字节 |
| 大小写 | 全链路小写十六进制 |

---

## 6. 固件刷写通道

### 6.1 仪表固件（BLE）

```
1) 手机: *BT,<pke>,10,011,<文件名>,<字节数>,<crc32>#
2) 车机: *AT,<pke>,10,011,<packSize>#
3) 手机: *BT,<pke>,10,012,<序号>,<长度>,<hex数据>#     (序号从 1 开始)
4) 车机: *AT,<pke>,10,012,<序号>,<状态>#
```

- `packSize` 由车机决定，手机不得写死
- 分片序号 1-based，与 `setPackCNT:` 一致
- 原版每片之间 `sleep 0.05s`，过快会丢片

实现：`TayoCore/FirmwareFrames.swift` + `Services/OTA/DashboardFlasher.swift`

### 6.2 ECU / PKE 固件（WiFi）

独立通道，不走 BLE：车辆开热点 `192.168.3.1:8081`，TCP 推送。见 [05-固件与升级流程.md](05-固件与升级流程.md)。

---

## 7. 车况推送（11 段帧）

原版对 `count == 11` 的帧做车辆状态解析，字段随车型/固件版本变化。

新版不硬编码字段，改为 **schema 驱动**：

```json
{
  "model": "zt703-f",
  "fields": { "battery": 3, "range": 4, "speed": 5, "odometer": 6, "locked": 7 },
  "units": { "battery": "%", "range": "km" }
}
```

文件：`Resources/telemetry_schema.json`（默认空，未校准）、`telemetry_schema.sample.json`（示例）

未校准前，App 只展示原始字段串，不猜测含义。

### 7.1 校准步骤（需实车）

1. App 内连接车辆，打开「车辆 → 通信日志」
2. 记录多帧 `*AT,...,10,...` 的原始字段
3. 逐项改变车辆状态（开锁、加速、耗电），观察哪一位变化
4. 填入 `telemetry_schema.json`
5. 重启 App 验证「最近一帧」解析结果

---

## 8. 实现映射

| 协议元素 | 代码位置 |
| --- | --- |
| UUID / 通道 / 帧构造 / 解析 | `TayoCore/BLEProtocol.swift` |
| 签名算法 | `TayoCore/BLEPayloadCipher.swift` |
| AES-128-ECB | `TayoCore/AESECB.swift` |
| 固件帧 | `TayoCore/FirmwareFrames.swift` |
| 连接 / 扫描 / 收发 | `Services/BLE/BLEManager.swift` |
| 车况 schema | `TayoCore/TelemetrySchema.swift` |

---

## 9. 尚未确认的部分

| 项 | 现状 | 建议 |
| --- | --- | --- |
| `10` 字段语义 | 硬编码常量 | 不影响互通，保持原值 |
| mark 3 / 4 / 8 / 9 | 未出现于 1.67 版调用点 | 疑似保留给氛围灯/参数，需抓包确认 |
| `011` 请求参数顺序 | 反汇编可读为 名称 → 大小 → crc32 | 首次实刷前先用日志比对 |
| 11 段帧字段 | 未校准 | 按 7.1 步骤处理 |
