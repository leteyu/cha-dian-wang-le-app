# 差点忘了 3.0.5 · 华为应用市场（AppGallery）上架清单

> 对应包名：`com.chadianwang.reminder`　版本：`3.0.5`（versionCode `3000005`）
> 构建命令：`hvigorw assembleHap --no-daemon -p product=default -p buildMode=release`

## 1. 在 AppGallery Connect 创建应用（对应你截图里的表单）

| 字段 | 填写值 | 说明 |
| --- | --- | --- |
| 应用类型 | **HarmonyOS 应用** | 已选，正确 |
| 应用名称 | **差点忘了** | 与 `AppScope/app.json5` 的 `label` 一致 |
| 应用包名 | **com.chadianwang.reminder** | 必须与 `app.json5` 的 `bundleName` 完全一致；截图里为空所以报"应为7-128字符" |
| 应用分类 | **应用** | 不是游戏 |
| 支持设备 | **手机 + 平板** | `module.json5` 的 `deviceTypes` 为 `["phone","tablet"]`，两个都勾 |
| 默认语言 | **简体中文** | 与资源目录一致 |
| 应用所属项目 | 输入一个新项目名（如 `chadianwang`）创建 | 首次创建会自动建项目 |

创建完成后进入"应用信息"页，再补：应用图标（1024×1024，已有 `AppScope/resources/base/media/foreground.png` + `background.png` 分层图标）、应用简介（见第 4 节）、分类（工具 > 效率）。

## 2. 版本与签名（上架硬门槛）

- **版本号**：已从 `3.0.4 / 3000004` 递增到 `3.0.5 / 3000005`，`APP_VERSION` 同步为 `3.0.5`。
- **构建模式**：`buildMode=release` 已真实构建通过（见第 5 节日志与字节数）。
- **签名（必须处理）**：当前 `.sign/sign-config.json5` 是 **调试证书 + debug profile**（`hap-sign-tool verify-app` 输出 `profile type is: debug`），**不能直接上传应用市场**。需要：
  1. 在 AppGallery Connect → 用户与访问 → 证书管理，申请 **发布证书（.cer）**；
  2. 在 AppGallery Connect → 应用信息 → 签名，创建 **发布 Profile（.p7b）**，绑定上面的发布证书；
  3. 用发布证书/Profile 生成 `.p12` 密钥库，替换 `.sign/sign-config.json5` 的 `certpath / profile / storeFile / keyAlias / 密码`（`type` 保持 `HarmonyOS`）；
  4. 重新执行 `buildMode=release` 构建，得到带 **release 签名** 的 `entry-default-signed.hap`，再上传 AGC。
  - 注意：`.sign/sign-config.json5` 含密钥库密码，**不要提交到代码仓库或发给他人**。

## 3. 权限与能力清单（审核时需逐项说明）

| 权限 / 能力 | 用途说明（可直接填审核备注） |
| --- | --- |
| `ohos.permission.INTERNET` | 仅在用户主动连接学习通官方 HTTPS 服务同步任务时使用；不登录不联网 |
| `ohos.permission.PUBLISH_AGENT_REMINDER` | 发布本机代理提醒（每日学习提醒、截止前提醒） |
| `ohos.permission.WRITE_CALENDAR` | 仅在用户主动"导出考试日历"时申请，写入独立考试日历 |
| `ohos.permission.READ_CALENDAR` | 仅在导出考试日历时申请，用于识别已创建事件避免重复 |
| 通知（`notificationManager.requestEnableNotification`） | 新任务/新考试通知，运行时由用户确认 |
| WorkScheduler（`AutoSyncExtensionAbility`，workScheduler 类型） | 仅在用户开启"自动静默同步 + 记住登录"后由系统调度；不做常驻后台 |
| AssetStoreKit（SessionVault） | 仅保存用户主动开启"记住登录"后的学习通会话 Cookie，不进普通备份 |

- 首次启动已实现 **隐私政策同意弹窗**：未同意前不申请权限、不联网、不恢复会话、不启动定时器（见 `PrivacyCompliance.ets` 与 `Index.aboutToAppear`）。
- 应用内"设置 → 隐私与协议"可随时查看完整《隐私政策》《用户协议》。

## 4. 商店文案素材（可直接复制）

- **应用名称**：差点忘了
- **一句话简介**：本机学习任务与考试提醒，学习通作业考试一键同步。
- **应用介绍**：
  > 差点忘了是一款本机运行的学习任务与考试提醒工具，帮你把学习通上的作业、考试和章节任务收进一张张"票卡"里，按截止时间排好队，到点提醒，不再遗漏。
  > · 卡包 / 票卡双视图，左滑切换、上滑完成
  > · 学习通官方页面登录后直连同步作业、考试、章节任务，点击直达任务点
  > · 每日学习提醒 + 截止前提醒 + 新考试通知
  > · 考试一键写入系统日历并自动去重
  > · 数据全部保存在本机，支持导出 / 导入备份
  > 本应用非学习通官方应用，登录与验证均由你本人在学习通官方页面完成。
- **分类**：应用 > 工具 > 效率（或"实用工具"）
- **隐私政策链接**：把 `docs/PRIVACY-POLICY.md` 发布到可公开访问的网页后填入（或使用 AGC 提供的隐私政策托管）；应用内也有全文。
- **联系邮箱**：把 `PrivacyDocs.ets` 与两份文档里的 `chadianwang@example.com` 替换为真实邮箱后再上架。

## 5. 本次真实构建与实测记录

- 构建：`BUILD SUCCESSFUL in 46 s 852 ms`，`ERROR=0`，`WARN=9`（其中 7 条为既有 AES API 容量提示，2 条为 release 未开混淆的提示）。
- 产物：`entry/build/default/outputs/default/entry-default-signed.hap` = **861,931 字节**（release 模式，2026-12-19 02:00:27，当前为调试签名）。
- 安装：`hdc -t 127.0.0.1:5555 install` 成功；卸载重装后 pid 10756 → 首次启动弹出隐私同意弹窗（"同意并继续"按钮初始 disabled，勾选后 enabled）；点"不同意并退出"后进程退出；重新启动仍停留在同意弹窗；勾选并"同意并继续"后进入卡包首页并 Toast"已同意隐私政策，开始使用"；`aa force-stop` 后重启直接进入首页（同意记录已持久化）；设置页"隐私与协议"区出现"查看《隐私政策》""查看《用户协议》"，点击可打开全文页并可用返回键关闭。

## 6. 上架前仍需你准备的材料（非代码项）

1. **发布证书 + 发布 Profile**（第 2 节）并重新签名构建；
2. **App 备案号**：国内应用市场要求提供工信部 App 备案号（在华为云/接入商备案系统提交，需主体证件、应用信息）；
3. **软件著作权证书**（可选但建议，审核时提升通过率）；
4. **应用图标 1024×1024** 与 **至少 3 张真机截图**（可用 `C:\Users\test\Documents\grok\3.4.1\priv*.jpeg` / 现有 `p8.jpeg`、`p9.jpeg`、`nav4.jpeg` 等实机截图）；
5. **真实联系邮箱**替换占位邮箱；
6. 审核说明里写清：学习通登录在官方 WebView 完成、不采集第三方账号密码、不绕过验证码/风控、无自建服务器、无第三方 SDK。
