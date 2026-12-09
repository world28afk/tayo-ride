# 仕途（TayoRide）

仕途——升仕的旅途。升仕摩托车 App 的重制版，包名 `com.world28.zontesapp`。

原版 `com.tayo.msbox 1.67` 界面老旧、交互混乱；本项目参考九号出行（`cn.ninebot.segway 6.10.14`）的信息层级与视觉语言，在保留全部原有功能的前提下重写，并补齐油耗、固件、CarPlay 投屏、手机投屏、自定义仪表、无感钥匙等能力。

- 目标平台：iOS 16+（兼容 iOS 17 新 Map / 触感 API，低版本自动回落）
- 技术栈：SwiftUI + CoreBluetooth + MapKit + Swift Package
- 视觉：九号式浅色留白、红色主强调、品牌字背板车辆 Hero、轻量卡片
- 状态：0.6.13，云端接口 / BLE / 固件 / 轨迹 / 4G 远控（上锁、解锁、寻车、刷新）/ CarPlay 投屏 / 手机投屏 / 自定义仪表全部打通

---

## 1. 交付内容

```
.
├── README.md
├── docs/                       逆向报告、协议、架构、构建、维护
├── TayoRide/
│   ├── project.yml             XcodeGen 工程定义
│   ├── App/                    入口、依赖容器、Tab、全局 Toast
│   ├── DesignSystem/           Theme、组件、轻量卡片
│   ├── Features/               登录/首页/车辆/骑行/油耗/固件/导航/服务/我的
│   ├── Services/               API、BLE、4G Socket、存储、OTA、通知
│   ├── Packages/TayoCore/      纯逻辑包（协议/加密/模型/API + 单测）
│   └── Resources/              Assets、AppIcon、车况 schema
├── tools/                      逆向与协议验证脚本（可复跑）
├── analysis/                   解包产物与中间结果（本地）
└── refer/                      原始 IPA / APK / HAR（本地，不上传）
```

---

## 2. 0.4.0 重点

### 首页：九号式浅色 Hero

- 顶部车辆名 + 车型，右上角车辆网络在线状态与消息入口。
- 大号油量百分比、续航、进度条；背景是超大的 `zontes` 品牌字。
- 车辆图片按云端 `indexImg` / `smallImg` 动态获取，不再固定在胶囊里。
- 下方白色玻璃操作卡：座桶 / 电源键 / 更多功能 + 感应解锁 / 用车人 / 闪灯鸣笛。
- 保留实时前/后胎压；电瓶电压统一在 Hero 下方展示，避免重复。
- 常用功能改为六宫格彩色图标。

### 性能与材质

- 0.4.0 曾尝试 LiquidGlassKit 的 Metal 液态玻璃，但在多个 Card/按钮上同时做背景采样会明显掉帧；现已移除该依赖。
- 统一使用系统 `.ultraThinMaterial` / 纯色 `surface`，只保留少量静态渐变与细描边，滚动优先保证流畅。
- 首页 Hero、操作卡、状态胶囊、导航/轨迹卡都保持轻量，不再叠加多层模糊或阴影。

### 其他

- 更名「仕途」，包名 `com.world28.zontesapp`，App Group / 广播扩展 / Keychain 同步。
- AppIcon 使用 `refer/图标.png` 生成的 1024×1024 单尺寸图标。
- Toast 2.5 秒自动消失；我的页新增「重新登录」。
- 设置页删除「云端令牌」「登录通道」。
- 历史轨迹按「次」展示：一条 `RideTrack` 一次骑行，`MKMapView` 全量折线 + 回放 annotation + `LazyVStack`。
- 骑行数据只读官方 `getHomeData` / `getDataService`，不再本地推算。
- 投屏页 / 小组件页居中重排；服务页删除关于模块；我的页关于标题「仕途」。
- 导航不再默认 Apple 地图：枚举已安装高德/百度/腾讯/Google/Waze/Apple，用户选择后打开。
- 仪表初始版本：`LCM固件.currentVersionCode`（默认出厂版本）合成只读记录，显示在历史仪表固件。

---

## 3. 新增功能

| # | 需求 | 实现 | 入口 |
| --- | --- | --- | --- |
| 1 | 手动油耗记录，两次以上算平均油耗 | `FuelStore` + `FuelCalculator` | 骑行 → 加油记录 |
| 2 | 仪表固件刷写（自定义 / 官方） | `DashboardFlasher` + 文件导入 | 固件中心 → 本地固件 |
| 3 | 官方固件升级（仪表/ECU/PKE） | `FirmwareCenterView` + `WiFiOTAClient` | 固件中心 |
| 4 | 当前车型历史仪表固件下载 | `FirmwareHistoryView(.dashboardOnly)` | 固件中心 → 仪表历史固件 |
| 5 | 当前车型全部历史固件下载 | `FirmwareHistoryView(.all)` | 固件中心 → 全部历史固件 |
| 6 | CarPlay 投屏 | `ZontesProjectionKit.framework` + `CarPlayProjection` | 骑行 → 投屏 → CarPlay 投屏 |
| 7 | 手机投屏（EasyConn） | `TFTClient` + `TFTProjectionController` + ReplayKit | 骑行 → 投屏 → 手机投屏 |
| 8 | 自定义仪表 | `DashboardStyleStore` + `CustomDashboardView` | 骑行 / 我的 → 自定义仪表 |

旧的「自绘 HUD 投屏导航」已删除。CarPlay 投屏复用仪表原生 CarPlay 通道，
手机投屏走 EasyConn（H.264）；逆向与修复细节见 [docs/13](docs/13-投屏逆向与CarPlay集成.md)。

---

## 4. 快速开始

### GitHub Actions（推荐）

1. 打开 <https://github.com/world28afk/tayo-ride/actions>
2. 选择最新 `iOS Build` → **Artifacts** → 下载 `TayoRide-build`
3. 用 Sideloadly / AltStore 签名安装

```bash
gh run download --repo world28afk/tayo-ride -n TayoRide-build -D dist
```

### 本地构建

```bash
cd TayoRide
brew install xcodegen
xcodegen generate
open TayoRide.xcodeproj
```

需要 **Xcode 15+**。部署目标 iOS 16。

```bash
cd TayoRide/Packages/TayoCore
swift test
```

详见 [docs/08](docs/08-开发与构建指南.md)。

---

## 5. 协议与接口（已验证）

| 项 | 结论 |
| --- | --- |
| BLE 服务 | Nordic UART `6E400001/2/3` |
| BLE 帧 | `*BT,<pke>,10,<channel>,<mark>[,<payload>]#` |
| BLE 控制 | `1` 上锁 / `2` 解锁 / `5` 油箱盖 / `6` 座垫 / `7` 握手 |
| BLE 加密 | AES-128-ECB（无填充），密钥 `TAYOBTa1YCWc2gTS` + 随机码异或 |
| 云端 | `https://tbox.zontesmotor.com/zontespkeapp/api` |
| 登录 | msbox mgw（RSA/AES/MD5，`sys=209`），失败回退 ifino/H5 明文通道；refreshToken 续期 |
| 车况 | `getHomeData` 的 `myCarData`；网络在线在 `data.istate` 顶层 |
| 固件 | `getFirmWareList/redis/{pke}` / `getFirmWareHistory/{pke}` / `getInstrumentList` |
| 轨迹 | `selectByCarCodeHbase/{pke}` |
| ECU/PKE OTA | `192.168.3.1:8081` TCP |
| 4G 远控 | `www.sharpon.com:4510` TCP |

固定测试向量（Swift 单测与 Python 参考实现共用）：

```
pke=PKE1234567890AB  mcuid=a1b2c3d4e5f60718293a4b5c6d7e8f90  random=1a2b3c4d
signature=05ecb06d2ba643ba6231f70c6553ceff
```

### 4G 远控帧（1.67 二进制还原 + 真车实测）

```
登录   *UL,<userCode>,<uuid>,113.114227,22.561628,<random>,<enc3>,<1.67>#
确认   服务端回显登录帧 + ,OK#，随后 *BR,1#（收到才允许发指令）
指令   <mark><userCode>,<pkeCode>,<random>,<enc3>#      ← 没有 *AH 前缀
加密   整帧 RSA/PKCS#1 v1.5 → 256 字节原始数据写 socket
回包   *AM,1,1# 上锁 / *AM,2,1# 解锁 / *AM,3,1# 寻车 / *AM,7,1# 刷新
mark   *ULoc, 上锁 / *UClear, 解锁 / *UF, 寻车 / *RE, 刷新
```

`enc3 = AES128ECB("yyyyMMddHHmmssSS"@+8, key = AES128ECB(mcuid, "TAYOBTa1YCWc2gTS") 的 12..16 字节与 random 异或)`。

已用真实账号 + 在线车辆对服务端逐帧验证：上锁、解锁、寻车、刷新全部返回 `*AM`，
同一连接可连续下发。RSA 公钥（RSA-2048，SPKI 294 字节，模数 `a36cccda8f76fa79…`）
已从污染过的 `__DATA` 字符串中去噪恢复。三处历史错误：登录帧缺 UUID/random/enc3/版本、
指令多包一层 `*AH,`、寻车误用 BLE 的 `*UChase,`。

细节：[12-4G远控协议](docs/12-4G远控协议.md) · [03-BLE协议规范](docs/03-BLE协议规范.md) · [04-云端API规范](docs/04-云端API规范.md)

---

## 6. 当前状态

| 模块 | 状态 |
| --- | --- |
| 登录 / 车辆 / 首页 | ✅ mgw 209 实测登录成功 |
| 首页九号式 Hero / 动态车辆图 / 网络状态 | ✅ |
| Liquid Glass（轻量材质） | ✅ 系统材质 / 纯色轻卡 |
| BLE 连接 / 握手 / 上锁解锁 / 油箱盖 / 座垫 | ✅ |
| 蓝牙无感钥匙 | ✅ |
| 油耗记录 | ✅ |
| 轨迹历史 + 回放 | ✅ |
| 骑行数据（官方接口） | ✅ |
| 导航 App 选择 | ✅ |
| iOS 小组件（桌面/锁屏） | ✅ 真实 WidgetKit target |
| Apple Watch | 🟡 应用内预览 |
| 固件中心 / 历史固件 / 下载校验 | ✅ |
| 仪表初始版本 | ✅ 只读展示 |
| 仪表 BLE 刷写 | ✅ 代码完成，待实车验证 |
| ECU/PKE WiFi OTA | 🟡 默认演练模式 |
| 历史轨迹按次 | ✅ |
| CarPlay 投屏 | ✅ 真机组件（内嵌 `ZontesProjectionKit`） |
| 手机投屏（EasyConn） | ✅ 修复 RSA 验签；iOS 27 走 ScreenCaptureKit，旧系统走 ReplayKit |
| 桌面 / 锁屏小组件 | ✅ WidgetKit target |
| 自定义仪表 | ✅ 主题 / 相册背景 / 沉浸预览 |
| 4G 指令 | ✅ 上锁 / 解锁 / 寻车 / 刷新，真车实测 |

完整缺口见 [docs/09](docs/09-维护记录与路线图.md)。

---

## 7. 逆向资料

| 文件 | 用途 |
| --- | --- |
| `refer/com.tayo.msbox_1.67_decrypted.ipa` | 官方 iOS 原版，登录/4G/固件协议 |
| `refer/ShiRide-1.3.28.apk` | Android 重制版，4G 命令与 native 包构建参考 |
| `refer/com.qaqwq.yifangriding.ipa` | 一方骑行，网络状态与交互参考 |
| `refer/cn.ninebot.segway_6.10.14_decrypted.ipa` | 九号出行，布局与视觉参考 |
| `refer/proxypin_export_*.har` | 登录/固件/车况抓包 |

`refer/`、`analysis/`、`tools/` 中的真实账号脚本均在 `.gitignore`，不会上传。

---

## 8. 安全与风险

- 车辆控制与固件刷写具有不可逆风险，刷写前确认电量与网络稳定。
- ECU/PKE OTA 未完成抓包验证前保持演练模式，不向车辆下发数据。
- 本项目为第三方重制，与升仕官方无隶属关系；协议结论来自对公开分发 App 的静态分析，仅用于互操作性研究。

---

## 9. 文档导航

[docs/README.md](docs/README.md) 是总索引。建议顺序：

1. [功能对照表](docs/02-功能对照表.md)
2. [架构设计](docs/07-架构设计.md)
3. [开发与构建指南](docs/08-开发与构建指南.md)
4. [维护记录与路线图](docs/09-维护记录与路线图.md)
