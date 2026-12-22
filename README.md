# 差点忘了

> 作业和考试，再也不会差点忘了。  
> 给大学生的极简学习通只读提醒工具——打开就能看清还剩什么没交、什么时候截止，数据只留在你自己的手机里。

- **官方网站**：https://leteyu.github.io/cha-dian-wang-le/
- **最新版本下载**：[GitHub Releases](https://github.com/leteyu/cha-dian-wang-le-app/releases/latest)
- **隐私政策**：https://leteyu.github.io/cha-dian-wang-le/privacy.html · **用户协议**：https://leteyu.github.io/cha-dian-wang-le/agreement.html

---

## 获取与安装

| 平台 | 最新版本 | 包名 | 获取方式 |
| :--- | :--- | :--- | :--- |
| **Android** | `v5.0.3` (`503`) | `com.chadianwangle.app` | ⚡ [一键加速下载（174 KB）](https://gh-proxy.com/https://github.com/leteyu/cha-dian-wang-le-app/releases/download/v5.0.3/chadianwangle-v5.0.3-signed.apk) · [GitHub 直链](https://github.com/leteyu/cha-dian-wang-le-app/releases/download/v5.0.3/chadianwangle-v5.0.3-signed.apk)（Android 8.0+，SHA-256 `5ea8bff8…c5b5`） |
| **HarmonyOS NEXT** | `v3.4.3` (`3004003`) | `com.chadianwang.reminder` | 🔧 不分发预签名包 · 拉取 [`harmonyos/`](./harmonyos) 源码自行签名构建，华为应用市场筹备上架中，敬请期待 |

---

## 核心特性

- **学习通只读同步**：支持官方网页、扫码、密码和短信登录，自动整理作业、考试、章节进度、讨论与通知。采用同内核低频同步策略，遇安全验证在应用内打开官方页面由本人完成，绝不代签、不刷课、不绕过验证。
- **通透卡包与 90° 详情防误触**：重要待办以卡片居中呈现，左右切卡、上滑即完成并支持撤销；轻点 90° 平滑展开详情页，置顶展示任务来源、截止时间与官方直达入口，日常浏览不怕误删误改。
- **本机提醒与考试日历**：每日定时汇总未完成待办、截止前准点提醒；考试安排一键写入系统日历并自动去重。
- **7 日复盘与 25 分钟专注**：本机记录近 90 天学习趋势，从任务卡片直接启动 25 分钟番茄专注并推进进度。
- **零追踪 · 离线可用**：无自建服务器、无账号体系、无广告与统计 SDK，支持 JSON 备份导入导出。

---

## 仓库目录

```text
cha-dian-wang-le-app/
├── android/      # Android v5.0.3（原生 Java 外壳 + 离线本地资源，Android 8.0+）
└── harmonyos/    # HarmonyOS NEXT v3.4.3（ArkTS / ArkUI 原生工程，API 24+）
```

## 自行构建

### HarmonyOS NEXT（`harmonyos/`）
1. 使用 **DevEco Studio** 打开 `harmonyos/` 目录。
2. 在 `File → Project Structure → Signing Configs` 配置个人签名证书（公开仓库不含私钥）。
3. 连接 HarmonyOS NEXT 设备或模拟器，点击运行或执行 `hvigorw assembleHap`。

### Android（`android/`）
1. 直接在 [Releases](https://github.com/leteyu/cha-dian-wang-le-app/releases/latest) 下载已签名的 `chadianwangle-v5.0.3-signed.apk`。
2. 如需自编译：准备 JDK 17+ 与 Android SDK（API 35+），配置签名环境变量后在 `android/` 目录执行 `.\build-apk.ps1`。
