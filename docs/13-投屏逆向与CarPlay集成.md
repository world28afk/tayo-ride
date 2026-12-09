# 投屏逆向、CarPlay 集成与自定义仪表

> 对应版本：0.6.13
> 样本：`升仕智能_1.67_decrypted.ipa`、`一方骑行_0.3.1_decrypted.ipa`、`ShiRide-1.3.30.apk`

---

## 1. 结论

| 功能 | 结论 |
| :-- | :-- |
| 旧「投屏导航」 | 删除。自绘 HUD + 自定义 TCP 帧和升仕投屏协议对不上，继续修只会堆补丁。 |
| 新「CarPlay 投屏」 | 接入 `一方骑行` 内嵌的 `ZontesProjectionKit.framework`，走仪表原生 CarPlay/iAP2/AirPlay 通道。 |
| 手机投屏 | 保留 EasyConn 链路，修复 `NONEwithRSA` 二次填充导致 HUID 验签必失败的根因。 |
| 历史轨迹 | 按 `RideTrack`（一次骑行）展示，不再按自然日合并。 |
| 自定义仪表 | 从 ShiRide 1.3.30 逆向出主题、相册背景、左右滑动切表盘、沉浸预览，已移植到 App。 |

---

## 2. ZontesProjectionKit 逆向

### 2.1 样本与结构

`一方骑行 0.3.1` 的 `Payload/MyZontes.app/Frameworks/ZontesProjectionKit.framework`：

- Mach-O arm64，约 1.5 MB，Swift + ObjC 混编；
- `Info.plist`：`com.qaqwq.yifangriding.projectionkit`，最低 iOS 16.0；
- 内置 `certificate.p7b`、`leaf.cer`、`private.x963`（MFi 身份链）；
- 字符串中出现：
  - `_carplay-ctrl._tcp`、`_airplay._tcp`、`_EasyConn._tcp`；
  - `CarPlay` / `AirPlay` / `RTSP` / `Pair-Setup` / `Pair-Verify` / `MFiSAP`；
  - `H264Encoder`、`H264VideoDecoder`、`CarPlayMediaSession`；
  - `ZCarDisplay.pref.*` 偏好键；
  - `NativeCarPlayReceiver`、`CarPlayControlBrowser`。

这说明它不是一个简单的文本 HUD，而是把 iPhone 伪装成 CarPlay 源，仪表作为车机头单元接收：
二维码 → Wi-Fi → iAP2 控制 → AirPlay/RTSP 协商 → H.264 视频 → 触控/旋钮回传。

### 2.2 公开入口

`__objc_classlist` 中的 `ZontesProjectionEntry` 只有三个方法：

```objc
+ (UIViewController *)makeViewController;
+ (void)stopViewController:(UIViewController *)controller;
- (instancetype)init;
```

`makeViewController` 的实现（IDA 反编译）等价于：

```objc
MainDashboardViewController *root = [[MainDashboardViewController alloc] init];
UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:root];
nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
// 配置导航栏外观 …
return nav;
```

框架内的中文文案直接说明了方向（`strings` 提取）：

| 文案 | 含义 |
| :-- | :-- |
| 升仕摩托无线 CarPlay 直连专版 | 这不是通用 CarPlay 壳，而是升仕专用直连 |
| 一键开始投屏 / 准备投屏到升仕仪表 | 手机把画面送到仪表 |
| 投屏成功！可直接锁屏放口袋骑行 | 锁屏后继续投屏 |
| 反向投屏服务已监听 | 手机侧开反向通道，等待仪表协商 |
| 仪表媒体通道全部就绪，开始实时传输 CarPlay 画面 | 仪表拉流，手机推 CarPlay 画面 |
| 已内置免配置直连认证证书 | 框架自带 MFi/AirPlay 身份文件 |
| 旧版仪表固件兼容模式 | 兼容老固件黑屏问题 |
| 车把按键 / 升仕车把模块 | 车把蓝牙按键回传给手机 |

根页面内部包含：

- `ZontesQRScannerViewController`：相机扫码、相册选图、双指变焦、点按对焦；
- `OnboardingWizardViewController`：Wi-Fi / 仪表 / OBD 引导；
- `FullscreenCarPlayViewController`：全屏 CarPlay；
- `SettingsViewController`：帧率、音频、日志；
- `DiagnosticConsoleViewController`：诊断日志导出。

### 2.3 集成方式

因为框架只有 arm64 设备切片，直接静态链接会让模拟器构建失败。本项目采用：

1. `project.yml` 以 `link: false, embed: true` 嵌入框架；
2. 模拟器构建时用 post-build 脚本把设备框架从 `.app/Frameworks` 移除；
3. 运行时 `dlopen("@executable_path/Frameworks/ZontesProjectionKit.framework/ZontesProjectionKit")`；
4. `NSClassFromString("ZontesProjectionEntry")` + `class_getClassMethod` 调 `makeViewController`；
5. 用 **UIKit 最顶层 VC 直接 `present` 框架返回的 `UINavigationController`**，
   不要塞进 SwiftUI 的 `fullScreenCover`：框架会在 `viewDidAppear` 里再
   `present` 自己的引导页，child + 已存在的 cover 会让 present 走错层级，
   表现就是 CarPlay 界面一闪就退出；
6. 关闭按钮覆盖在框架 view 上（`UIButton`），避免被框架重建 `navigationItem` 覆盖；
   关闭时调 `stopViewController:` 再 dismiss。

模拟器下直接返回「请在真机使用」，不会崩。

### 2.4 升仕智能 1.67 的旁证

`升仕智能_1.67_decrypted.ipa` 的 `Info.plist`：

```xml
<key>NSBonjourServices</key>
<array>
    <string>_CarControl._tcp</string>
    <string>_EasyConn._tcp</string>
</array>
```

主二进制里可检索到：

- `ECSDK` / `EasyConnectClass` / `ECHeadUnit` / `ECCarToPhone`；
- `supportScreenMirroring`、`supportReplayKitReconnected`、`supportScreenTouch`；
- `CarControlBIEventJSExport`、`setCarControlAddress:`；
- Baidu Navi 的 `IsConnectCarPlay`、`GenerateCarPlayGpsDriftMessage`。

结论：官方 App 同时存在两条投屏链路：

1. **ECSDK / EasyConnect**：手机投屏（`_CarControl._tcp` / `_EasyConn._tcp`）；
2. **CarPlay / iAP2**：车机 CarPlay 投屏（百度导航 SDK 也读取 CarPlay 连接状态）。

这解释了为什么「手机投屏」和「CarPlay 投屏」要分开做，不能用一个自绘 HUD 同时糊过去。

### 2.5 需要的能力

- `NSBonjourServices`：`_airplay._tcp`、`_carplay-ctrl._tcp`、`_EasyConn._tcp`、`_easyconn._tcp`、`_CarControl._tcp`；
- `NSLocalNetworkUsageDescription`、相机、相册、麦克风、语音识别、蓝牙、定位；
- `UIBackgroundModes`：`bluetooth-central`、`bluetooth-peripheral`、`audio`、`location`；
- 横屏方向（CarPlay 全屏页需要）。

---

## 3. 手机投屏（EasyConn）修复

### 3.1 旧实现为什么必失败

`TFTClient.swift` 原来这样签名：

1. 手工拼 `EM = 00 01 FF..FF 00 M`；
2. 把 `EM` 传给 `SecKeyCreateSignature(..., .rsaSignatureRaw, ...)`。

问题：`.rsaSignatureRaw` **自己就会做 PKCS#1 v1.5 block type 1 填充**。
再传一个已经填充好的块，等于二次填充。签名长度仍是 128 字节，
但内容全错，仪表验签必然失败，表现为「通道能连上，但视频请求一直被拒 / 不推流」。

正确做法：

```swift
SecKeyCreateSignature(privateKey, .rsaSignatureRaw, message as CFData, &err)
SecKeyVerifySignature(publicKey, .rsaSignatureRaw, message as CFData, signature as CFData, &err)
```

`message` 就是 TFT 的 HUID 原始 UTF-8 字节，等价 Java `Signature("NONEwithRSA")`。

### 3.2 iOS 27 的录制入口

`RPSystemBroadcastPickerView` 在 iOS 27 上已被标记废弃（Apple 文档：
`Use ScreenCaptureKit SCContentSharingPicker instead`），系统不再拉起
Broadcast Upload Extension。这就是「手机投屏点录制没反应」的直接原因。

现在的采集入口按系统版本分流：

| 系统 | 入口 | 说明 |
| :-- | :-- | :-- |
| iOS 27+ | `SCContentSharingPicker.shared.present()` + `SCStream` | 系统内容共享面板，可选「整个屏幕」；帧经 `SCStreamOutput` 写出 |
| iOS 26 及更早 | ReplayKit Broadcast Upload Extension | 保留原「仕途投屏」广播 |
| 兜底 | `RPScreenRecorder.startCapture` | 系统面板不可用时做应用内录制 |

SCK 路径需要：

- `Info.plist`：`NSScreenCaptureUsageDescription`；
- `UIBackgroundModes`：`screen-capture`；
- **不需要** `com.apple.developer.screen-recording` 这个受限 entitlement
  （Apple 论坛确认从示例里删掉即可）。

### 3.3 链路

```
ReplayKit 广播扩展
   │  App Group 最新帧（JPEG）
   ▼
TFTProjectionController
   │  CVPixelBuffer（按仪表协商分辨率缩放）
   ▼
TFTVideoEncoder（VideoToolbox，H.264 Baseline 3.1）
   │  Annex-B AU（AUD + SPS/PPS + NAL）
   ▼
TFTProjectionSession
   ├── 10922 控制通道（PXC）
   ├── 10921 媒体控制（Media）
   └── 10920 视频通道（0x0072 拉帧 → u32le 长度 + AU）
   ▼
仪表
```

### 3.4 本次一并修的点

- 删除旧「直连 TCP 192.168.3.1:8082」调试开关，它和真实协议无关；
- 手机投屏页只保留 EasyConn，扫码后由 `TFTProjectionController` 统一处理 Wi-Fi 与通道；
- 状态文案改为「正在发现仪表 / 等待仪表回连 / 视频参数已协商 / 正在投屏」；
- 采集帧未更新时不重复编码同一张图；
- 投屏期间启动静音音频保活，切到其他 App 后主进程仍能继续喂帧；
- 扫码兼容 `ssid` / `wifi` / `OTA_WIFI` 与 `pwd` / `password` / `OTA_WIFI_PWD` 等别名；
- 部分签名方式拿不到 `HotspotConfiguration` 权限时，可先到系统设置手动加入仪表 Wi-Fi，
  再点「我已手动连接仪表 WiFi」直接启动通道；
- RSA 生成/加载后会做一次 `NONEwithRSA` 自检，失败会打印
  `RSA NONEwithRSA 自检失败：投屏会因 HUID 验签失败而卡住`，便于现场定位。

---

## 4. 自定义仪表（ShiRide 1.3.30）

### 4.1 逆向证据

`resources.arsc` 中与自定义仪表直接相关的字符串：

| 资源 ID 末尾 | 文案 |
| :-- | :-- |
| 1888888 | 自定义仪表背景 |
| 1888887 | 从相册选图，全套骑仕仪表实时生效 |
| 1888885 | 仪表背景已应用 |
| 1888874 | 已恢复默认仪表背景 |
| 1888880 | 当前场景主题使用原生画面，不支持自定义背景 |
| 1888974 | 运动仪表 |
| 1888960 | 潮流主题 |
| 1888971 | 仪表预览 |
| 1888900 | 骑仕仪表 |
| 1889062 | 左右滑动切换表盘 · 轻点隐藏 |
| 1889055 | 无需连接仪表。时钟使用当前时间，罗盘读取手机方向；运动数据为模拟演示 |

代码侧：

- `hp6.java` 创建 `VirtualDisplay("ShiRide-TFT-Dashboard")`，把仪表 UI 渲染到独立 Display；
- `VehicleDashboardUiState` / `VehicleDashboard` 管理仪表快照；
- 主题资源与 `vehicle_dashboard_refresh_failed` 等资源绑定；
- 投屏服务 `TftProjectionService` 与 `TftMirrorSetupActivity` 负责把画面送进 EasyConn。

### 4.2 移植结果

新增 `CustomDashboardView` + `DashboardStyleStore`：

- 四套主题：骑仕经典 / 运动仪表 / 潮流主题 / 极简夜色；
- 相册自定义背景，JPEG 存 App Group，实时预览；
- 背景透明度、模糊滑杆；
- 左右滑动切换表盘；
- 沉浸预览（轻点隐藏顶部/底部信息，内置系统录屏按钮，可直接把仪表画面投到手机投屏）；
- 速度、续航、小计、总里程、电量、时间、指南针；
- 未连接车辆时用演示数据，连接后自动切实时数据。

入口：`骑行 → 自定义仪表`，以及 `我的 → 自定义仪表`。

---

## 5. 历史轨迹按次

`TrackHistoryView` 之前把 `loadTracks` 返回的 `RideTrack` 再拍平、按自然日分组，
所以一天骑三次只显示一条。现在直接消费 `RideTrack`：

- 按 `startTime` 倒序；
- 每条卡片显示「日期 + 开始时间」「第 N 次」「里程」「起止时间」「分钟」「点数」；
- 过滤单点心跳与 0 里程段；
- 地图与回放仍然只加载当前选中的那一次骑行。

切段规则在 `RideTrackBuilder`：相邻点间隔超过 15 分钟视为新的一次骑行。

---

## 6. 小组件

原页面只是视觉预览，没有 WidgetKit target，所以「小组件」实际上不可用。
现在补齐：

- 新 target `TayoWidgets`（`com.apple.widgetkit-extension`，iOS 17+）；
- `TayoWidgets/TayoWidgets.swift`：小号 / 中号 / 大号 + 锁屏圆形 / 矩形 / 行内；
- `TayoCore/WidgetSharedStore.swift`：主 App 写 `widget-snapshot.json` 到
  App Group `group.com.world28.zontesapp`，Widget 读取；
- `HomeViewModel` 在拉取首页数据后写快照并 `WidgetCenter.shared.reloadAllTimelines()`；
- `WidgetGalleryView` 增加「添加小组件」说明和「刷新小组件数据」按钮。

注意：Widget 扩展与主 App 都需要 App Group entitlement；签名时不要漏掉。
