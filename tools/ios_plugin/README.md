# SignCapture — 注入版 IPA（Windows 全流程）

目标：在不越狱的设备上，从运行中的升仕智行里把 **SecurityGuard 的 sign 输入/输出** 和
**运行时的 LVM 模块表 + 内嵌 LVM 数据** 抓出来，用于离线复现 `sys=209` 的 sign。

产物：`dist/com.tayo.msbox_1.67_signcapture.ipa`（269 MB，未签名）

---

## 1. IPA 里改了什么

| 改动 | 说明 |
| :-- | :-- |
| 主二进制新增 `LC_LOAD_DYLIB` | `@executable_path/Frameworks/SignCapture.dylib`（写进 Mach-O 头部 padding，不改文件大小） |
| 新增 `Frameworks/SignCapture.dylib` | arm64 iOS dylib，51 KB，只依赖 `/usr/lib/libSystem.B.dylib` |
| `Info.plist` | `UIFileSharingEnabled=true`、`LSSupportsOpeningDocumentsInPlace=true`，让 `Documents/` 能在「文件」App 里直接打开 |

dylib 做的事（`tools/ios_plugin/SignCapture.c`）：

1. swizzle `-[MPSignatureService signByAlgorithmType:signKey:autoCode:content:]`
   —— mgw 的 `sign` 就是它算的，能拿到 **type / signKey / autoCode / content / sign** 全量输入输出；
2. swizzle `signBySignKey:autoCode:content:`、`signBySecurityGuardWithType:...`、
   `-[SecurityGuardOpenSecureSignature signRequest:authCode:]` 作为兜底；
3. 第一次真实签名之后，用**同样的 key/autoCode** 对固定探针串再签一遍：
   `ts=Q91R9cK`、空串、`A`、`AA`、`AAA`、`abc`、32 字节 hex、
   `Operation-Type=...&Request-Data=&Ts=Q91R9cK`；
4. dump 运行时 SG 数据：`__DATA_CONST` + `__DATA` 整段，加上 LVM 模块表全局
   `0x10e7a6a48` 及其指向的向量。

## 2. 输出文件（都在 app 的 Documents 里）

| 文件 | 内容 |
| :-- | :-- |
| `sign_capture.log` | 每条：`[algo] type=.. key=.. autoCode=..` / `content=..` / `sign=..`，以及 `[probe]` 固定探针对 |
| `sg_dump.bin` | `BLOCK addr=.. len=..` + 原始内存；约 21 MB |

## 3. 安装

用你现有的签名方式（Sideloadly / 爱思助手 / zsign + p12）直接签这个 IPA 即可。
**注意要签嵌套二进制**：`Frameworks/SignCapture.dylib` 必须一起被签，否则启动会崩。
Sideloadly、爱思助手、zsign 默认都会遍历签名所有 Mach-O，正常没问题。

## 4. 取文件

装好后打开 App 并**登录一次**（触发签名），然后：

- **文件 App** → 「我的 iPhone」→「升仕智行」→ 里面就是 `Documents/`，直接拷 `sign_capture.log` 和 `sg_dump.bin` 出来；
- 或者 iMazing / 爱思助手 → 应用 → 文件 → 该 App → Documents。

## 5. 拿到之后我这边怎么用

```
python tools/sign_log_analyze.py sign_capture.log     # 判定 sign 是不是 content 的简单 keyed hash
python tools/sg_dump_parse.py sg_dump.bin             # 解出运行时 LVM 模块表 + (8801,4,1) 位置
```

- 如果 `sign_log_analyze.py` 命中某个公式 → **sys=209 的 sign 可以纯离线算，整条链收口**；
- 如果没命中，`sg_dump.bin` 里的运行时表能直接给出 `(8801,4,1)` 的字节码地址，
  配合 `tools/sg_unicorn.py` 就能在 PC 上跑出 sign。

## 6. 构建（复现）

```
python tools/ios_plugin/build_all.py
```

内部步骤：

1. `zig cc -target aarch64-macos.11.0 -dynamiclib` 编译（zig 的 iOS target 链接手写 `.tbd` 会崩，
   macOS target 正常，arm64 ABI 一致）；
2. `patch_platform.py` 把 `LC_BUILD_VERSION` 的 platform 从 macOS(1) 改成 iOS(2)，minos 设成 15.0；
3. `inject_ipa.py` 注入 `LC_LOAD_DYLIB`、改 Info.plist、塞 dylib、流式重新打包 IPA；
4. `verify_ipa.py` 校验。
