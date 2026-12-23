# 差点忘了

学习通作业与考试只读提醒工具（Android + HarmonyOS NEXT）。  
解决学习通各科作业/考试入口分散、收件箱消息杂乱、临近截止才提醒导致漏交的问题。无自建服务器，数据仅存本机。

- 官网：https://leteyu.github.io/cha-dian-wang-le/
- 发布页：[GitHub Releases](https://github.com/leteyu/cha-dian-wang-le-app/releases/latest)
- 隐私政策：https://leteyu.github.io/cha-dian-wang-le/privacy.html · 用户协议：https://leteyu.github.io/cha-dian-wang-le/agreement.html

## 下载与构建

| 平台 | 版本 | 包名 | 说明 |
| :--- | :--- | :--- | :--- |
| **Android** | `v5.0.4` (`504`) | `com.chadianwangle.app` | [加速下载（174 KB）](https://gh-proxy.com/https://github.com/leteyu/cha-dian-wang-le-app/releases/download/v5.0.4/chadianwangle-v5.0.4-signed.apk) · [GitHub 直链](https://github.com/leteyu/cha-dian-wang-le-app/releases/download/v5.0.4/chadianwangle-v5.0.4-signed.apk)（Android 8.0+，SHA-256 `1c869a3e…5566`） |
| **HarmonyOS NEXT** | `v3.4.4` (`3004004`) | `com.chadianwang.reminder` | 不分发预签名 HAP，拉取 [`harmonyos/`](./harmonyos) 用 DevEco Studio 自构（华为应用市场筹备上架中） |

## 技术方案与解决的问题

- **单 WebView 同内核同步（解决反复 9010 风控）**：
  - Android 通过 `MainActivity` / `NativeBridge` 新增 `webViewFetchAsync`，让登录后同步与 9010 验证页共用同一 Chromium `cxWebView` 和 `CookieManager`。
  - HarmonyOS 在主页面常驻 1×1 隐藏 `Web` 复用 `WebCookieManager`，不再在验证前后清空 Cookie。
  - 统一采用聚合接口优先、1.25–2.2s 随机串行间隔、遇 9010 即时熔断并由本人在应用内官方页完成验证；全程只读，不签到、不刷课、不绕过验证。
- **零闪烁 90° 详情展开（解决首帧跳动、闪白与误触）**：
  - Android 通过同步首帧定位、互补透明度交叉溶变、移除飞行中 `backdrop-filter` 解决点击展开闪烁；HarmonyOS 移除飞行中实时 `backdropBlur(24)` 仅在落地态开启模糊。
  - 编辑、进度调整、番茄专注等操作收进详情页防止浏览误触，「任务详情与来源」置顶展示。
- **系统级本机提醒与日历写入（解决后台漏提醒）**：
  - Android 使用原生 `AlarmManager` + `JobScheduler`，HarmonyOS 使用 `ReminderAgent` + `CalendarManager`，支持每日待办汇总、截止前提醒与考试日历去重写入。
- **轻量化与纯本机数据（解决隐私与换机迁移）**：
  - Android 为原生 Java 外壳 + 离线本地静态资源（整包 174 KB，无外部 CDN）；HarmonyOS 为纯 ArkTS / ArkUI 工程并支持 `AssetStoreKit` 加密保存会话。
  - 无服务端、无统计/广告 SDK，提供 JSON 导入导出用于换机备份。
- **原生线性马达触感**：
  - Android 调用 `VibrationEffect.Composition`，HarmonyOS 调用 `vibrator`，为切卡、底栏滑选、上滑完成提供 5 级触感反馈。

## 目录结构

```text
cha-dian-wang-le-app/
├── android/      # Android v5.0.4（原生 Java + 离线 WebView，Android 8.0+）
└── harmonyos/    # HarmonyOS NEXT v3.4.4（ArkTS / ArkUI，API 24+）
```

## 本地编译

- **HarmonyOS NEXT**：用 DevEco Studio 打开 `harmonyos/` → 在 `Project Structure → Signing Configs` 配置个人签名证书 → 连接设备运行或执行 `hvigorw assembleHap`。
- **Android**：需 JDK 17+ 与 Android SDK（API 35+），配置签名环境变量后在 `android/` 下执行 `.\build-apk.ps1`。
