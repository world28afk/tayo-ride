# 仕途（TayoRide）

仕途——升仕的旅途。升仕摩托车 App 的重制版，包名 `com.world28.zontesapp`。原版 `com.tayo.msbox 1.67` 界面老旧、交互混乱；本项目参考九号出行（`cn.ninebot.segway 6.10.14`）的信息层级与视觉语言，在**保留全部原有功能**的前提下重写，并补齐 6 项新能力。

- 目标平台：iOS 17+
- 技术栈：SwiftUI + CoreBluetooth + MapKit + Swift Package
- 状态：**0.1.0 可运行骨架**，协议与接口已打通，车况字段与 WiFi OTA 帧需实车校准

---

## 交付内容

```
.
├── README.md                  本文件
├── docs/                      逆向报告、协议规范、架构、构建、维护（9 篇）
├── TayoRide/                  新版 iOS 工程
│   ├── project.yml            XcodeGen 工程定义
│   ├── App/                   入口、依赖容器、Tab 结构
│   ├── DesignSystem/          主题与通用组件
│   ├── Features/              登录/首页/车辆/骑行/油耗/固件/导航/服务/我的
│   ├── Services/              BLE、API、存储、OTA
│   ├── Packages/TayoCore/     纯逻辑包（协议/加密/模型/计算/API 客户端 + 单测）
│   └── Resources/             资源与车况 schema
├── tools/                     逆向与协议验证脚本（可复跑）
├── analysis/                  解包产物与中间结果
├── artifacts/                 保留目录
├── com.tayo.msbox_1.67_decrypted.ipa
└── cn.ninebot.segway_6.10.14_decrypted.ipa
```

---

## 六项新增功能

| # | 需求 | 实现 | 入口 |
| --- | --- | --- | --- |
| 1 | 手动油耗记录，两次以上算平均油耗 | `FuelStore` + `FuelCalculator` | 骑行 → 加油记录 / 首页卡片 |
| 2 | 仪表固件刷写（自定义 / 官方） | `DashboardFlasher` + 文件导入 | 固件中心 → 自定义固件 |
| 3 | 官方固件升级（仪表/ECU/PKE） | `FirmwareCenterView` + `WiFiOTAClient` | 固件中心 |
| 4 | 当前车型历史仪表固件下载 | `FirmwareHistoryView(.dashboardOnly)` | 固件中心 → 仪表历史固件 |
| 5 | 当前车型全部历史固件下载 | `FirmwareHistoryView(.all)` | 固件中心 → 全部历史固件 |
| 6 | 息屏可用的投屏导航 | `NavigationSession` + 自绘帧 + 后台保活 | 车辆 / 骑行 → 息屏投屏导航 |

### 第 6 项的关键差异

原版用 ReplayKit 截屏投屏，锁屏后系统不再产生画面，投屏必然中断。

新版**不截屏**：自己用 CoreGraphics 画导航 HUD，再用静音音频 + 后台定位保持 App 运行。只要 App 活着，就永远有画面。

详见 [docs/06-投屏与息屏导航.md](docs/06-投屏与息屏导航.md)。

---

## 快速开始

### 方式一：没有 Mac，直接用 GitHub 编译（推荐）

仓库已配置 GitHub Actions，在 macOS 机器上自动构建并产出**未签名 IPA**：

1. 打开 <https://github.com/world28afk/tayo-ride/actions>
2. 选最新一次 `iOS Build` → 底部 **Artifacts** → 下载 `TayoRide-build`
3. 用 [Sideloadly](https://sideloadly.io/)（Windows 可用）配合自己的 Apple ID 签名安装

命令行：

```bash
gh run download --repo world28afk/tayo-ride -n TayoRide-build -D dist
```

### 方式二：有 Mac，本地构建

```bash
cd TayoRide
brew install xcodegen          # 只需一次
xcodegen generate
open TayoRide.xcodeproj
```

在 Xcode 里选择自己的 Team 与唯一 Bundle ID，真机运行。

跑核心单测：

```bash
cd TayoRide/Packages/TayoCore
swift test
```

完整说明见 [docs/08-开发与构建指南.md](docs/08-开发与构建指南.md)。

---

## 协议与接口（已验证部分）

| 项 | 结论 |
| --- | --- |
| BLE 服务 | Nordic UART `6E400001/2/3` |
| 帧格式 | `*BT,<pke>,10,<channel>,<mark>[,<payload>]#` |
| 控制指令 | mark `1` 上锁 / `2` 解锁 / `5` 油箱盖 / `6` 座垫 / `7` 握手 |
| 签名 | AES-128-ECB（无填充），密钥 `TAYOBTa1YCWc2gTS` + 随机码异或 |
| 云端 | `https://tbox.zontesmotor.com/zontespkeapp/api` |
| 登录 | `POST /auth/oauth2/token`：优先 `ifino`/H5 网关 `sys=209 + password`，回退 `sys=212`；默认先走 msbox 的 mgw RSA/AES/MD5 通道（实测 `result-status:1000`，拿 `sys=209`）；支持 refreshToken 续期 |
| 固件 | `getFirmWareHistory` / `getFirmWareList/redis` / `getInstrumentList` |
| ECU/PKE OTA | `192.168.3.1:8081` TCP |

固定测试向量（Swift 单测与 Python 参考实现共用）：

```
pke=PKE1234567890AB  mcuid=a1b2c3d4e5f60718293a4b5c6d7e8f90  random=1a2b3c4d
signature=05ecb06d2ba643ba6231f70c6553ceff
```

细节：[03-BLE协议规范](docs/03-BLE协议规范.md) · [04-云端API规范](docs/04-云端API规范.md)

---

## 当前状态

| 模块 | 状态 |
| --- | --- |
| 登录 / 车辆 / 首页 | ✅ 接口打通（mgw 209 通道已实测登录成功） |
| BLE 连接 / 握手 / 上锁解锁 / 油箱盖 / 座垫 | ✅ 协议已实现 |
| 蓝牙无感钥匙（近/中/远 + 校准 + 自动解锁/锁车） | ✅ |
| 控车页核心车况 / 滑动解锁 / 定位条 | ✅ |
| 油耗记录（金额自动算升数 / 累计油费 / 百公里） | ✅ |
| 轨迹历史 + 回放 | ✅ |
| 小组件 / Apple Watch | 🟡 应用内预览（真实 target 需 App Group / watchOS 签名） |
| 本地通知（控车结果 / 车辆提醒） | ✅ |
| 固件中心 / 历史固件 / 下载校验 | ✅ |
| 仪表 BLE 刷写 | ✅ 代码完成，待实车验证 |
| ECU/PKE WiFi OTA | 🟡 默认演练模式（帧头待抓包确认） |
| 息屏导航（渲染 + 保活 + 语音） | ✅ |
| 投屏到实车仪表 | 🟡 需接入厂商 SDK（预留适配点） |
| 车况 11 段帧解析 | 🟡 schema 已就绪，字段待校准 |

完整缺口与优先级见 [docs/09-维护记录与路线图.md](docs/09-维护记录与路线图.md)。

---

## 安全与风险

- 车辆控制与固件刷写具有不可逆风险，刷写前请确认车辆电量与网络稳定
- ECU/PKE OTA 在未完成抓包验证前保持演练模式，不会向车辆下发数据
- 本项目为第三方重制，与升仕官方无隶属关系；协议结论来自对公开分发 App 的静态分析，仅用于互操作性研究

---

## 文档导航

[docs/README.md](docs/README.md) 是文档总索引。建议顺序：

1. [功能对照表](docs/02-功能对照表.md)
2. [架构设计](docs/07-架构设计.md)
3. [开发与构建指南](docs/08-开发与构建指南.md)
