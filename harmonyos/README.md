# 差点忘了 · HarmonyOS NEXT 版（v3.4.4）

> **Apple Studio 冷画布 × 六色流光液态玻璃卡片 × 90° 零闪烁详情展开 × 四槽液态玻璃胶囊 Dock × 单 ArkWeb 同内核学习通只读同步**

- **包名**：`com.chadianwang.reminder`
- **版本**：`v3.4.4`（`versionCode 3004004`）
- **技术栈**：100% ArkTS / ArkUI 原生，兼容 HarmonyOS NEXT API 24+
- **获取方式**：不分发预签名 HAP 安装包，请使用 **DevEco Studio** 拉取本目录源码配置签名自行构建，或等待后续正式上架 **华为应用市场（AppGallery）**，敬请期待！

## v3.4.4 更新亮点

- **单 ArkWeb 同内核学习通同步加固（`Index.ets` + `ChaoxingService.ets`）**
  - **按 host 隔离路由/反爬 Cookie**：修复 `seedWebViewCookies()` 将 `JSESSIONID` / `route` / `acw_tc` / `acw_sc__v2` 涂抹到全部子域的问题，避免跨子域会话冲突。
  - **全登录方式非破坏性补种**：新增 `ensureWebViewAuthCookies()`，扫码、密码、短信登录后在后台同步前自动补种缺失的认证 Cookie，绝不清空现有 WAF Cookie。
  - **防子资源状态码污染**：`onHttpErrorReceive` 仅统计 `isMainFrame()` 主文档错误，`onPageBegin` 重置状态码，防止子资源 404/403 误判为主接口失败。
  - **`POST_PREP` 跨域防呆与状态提示**：检测到准备页跳转到非同源地址（如登录页）时直接返回落点页避免 CORS 失败；被安全验证拦截且 0 门课程时明确提示原因。

## 核心能力（v3.4.x）

- **1:1 对齐安卓端 3D 流光卡包（`WalletCarouselView.ets`）**
  - Apple Studio 冷调画布（浅色 `#F4F6FA` / 深色 `#0A0C12`）+ 6 套高通透虹彩液态玻璃卡片皮肤与 5 级 `@ohos.vibrator` 原生线性马达震动。
  - 90° 零闪烁详情展开（移除飞行中实时 `backdropBlur(24)`，落地态按需启用模糊并互补交叉溶变），「任务详情与来源」首屏置顶，编辑/进度/专注/日历等操作收进详情页防误触。
- **四槽液态玻璃胶囊 Dock（`LiquidGlassDock.ets`）**
  - 卡包 / 清单 / 全部 / 工具单液滴机制，支持 Live Scrub-Peek 单手滑选与深浅色自适应。
- **系统级提醒、日历与纯本机隐私**
  - `ReminderAgent` 本地代理提醒、`CalendarManager` 考试日程去重写入、`AssetStoreKit` 可选加密会话存储与纯本机 JSON 备份迁移。
  - 全程只读，绝不自动签到、不刷课、不代交作业、不绕过 9010 安全验证。

## 自行构建

1. 使用 **DevEco Studio** 打开本目录（`harmonyos/`）。
2. 在 `File → Project Structure → Signing Configs` 配置你的 HarmonyOS 签名证书。
3. 连接 HarmonyOS NEXT 真机或模拟器，点击运行或执行：

```powershell
hvigorw assembleHap --no-daemon
```
