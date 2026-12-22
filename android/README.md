# 差点忘了 · Android 版（v5.0.1）

> 学习任务与考试提醒工具的 Android 客户端：Apple Studio 冷画布 × 六色流光液态玻璃卡片 × 90° 丝滑卡片详情展开 × 四槽液态玻璃胶囊 Dock × 学习通（超星）只读同步。

- 包名：`com.chadianwangle.app`
- 版本：`5.0.1`（versionCode `501`）
- 系统要求：Android 8.0（API 26）及以上，targetSdk 35
- 界面：原生 WebView 壳 + 本地 `assets/www` 前端（HTML / CSS / JS，零外部 CDN、零网络字体），系统能力通过 `AndroidBridge` 桥接
- 安装包：前往 [GitHub Releases](https://github.com/leteyu/cha-dian-wang-le-app/releases/tag/v5.0.1) 下载 `chadianwangle-v5.0.1-signed.apk`

## 安装包信息

| 项目 | 值 |
| --- | --- |
| 文件 | `dist/chadianwangle-v5.0.1-signed.apk` |
| 大小 | 165,404 字节 |
| 签名方案 | APK Signature Scheme v2 / v3（`apksigner verify` 通过） |
| 签名证书 | `CN=ChaDianWangLe, OU=App, O=ChaDian, L=Beijing, ST=Beijing, C=CN`（RSA 2048） |
| 证书 SHA-256 | `38466ed67510aabf5ef6fc07c16a3ac06a66bbd810e35501822aa49ba7c55945` |
| APK SHA-256 | `93e1cbdccc56dd5e607806d87807efba3f7a0d0c1d038d3475fa5ba9718705ae` |

> 仓库不包含签名密钥 `chadian-release.keystore`；如需重新打包并保持升级覆盖安装，请使用你自己的密钥并替换 `build-apk.ps1` 中的签名参数。

## 功能特性

### 卡包（主视图）
- Apple Studio 冷画布（浅色 `#F4F6FA` / 深色 `#0A0C12`）+ 六套高饱和虹彩液态玻璃卡片皮肤（晨曦金 / 冰川蓝 / 青柠绿 / 樱桃粉 / 星云紫 / 琥珀桃）。
- 卡片堆与 90° 详情：左右滑动 3D 扇形浏览、上滑完成（支持撤销）、轻点 90° 平滑展开完整卡片详情页（四格快捷中心 / 皮肤自定义 / 进度滑块 / 同卡包快切 / 底部悬浮操作栏），日常浏览防误触。
- 卡包头部：本机标识、优先处理提示（「优先处理逾期任务」/「今日学习卡包」/「今日全部清零」）、已完成数与达成率、页码指示、7 日趋势入口、查看全部票卡。
- 卡片信息：类型标签（作业 / 考试 / 章节 / 练习 / 讨论 / 通知）、课程名、截止详情、倒计时与逾期天数、标记完成。

### 四槽胶囊 Dock 与弹性菜单（`ui/liquidDock.js`）
- 底部悬浮液态玻璃胶囊固定四槽：**卡包 / 清单 / 全部 / 工具**，选中态由滑动镜片跟随。
- 「全部」向上展开**切换卡片状态**菜单：已置顶 / 已逾期 / 考试日程 / 即将截止（48 小时内）/ 今日到期 / 全部状态，每项显示实时计数与说明。
- 「工具」向上展开**快捷操作**菜单：同步学习通 / 新建卡片 / 7 日趋势 / 25m 专注。
- 菜单自下而上依次弹入，选中后瞬时收回。

### 全部卡片（任务清单，`ui/listView.js`）
- 顶部标题「任务清单」，副标题显示同步状态；学习通触发安全验证时显示红色提示「学习通需安全验证 · 点此处理」。
- 搜索课程 / 任务 / 考试，右侧「多选」批量操作。
- 快速筛选：全部 / 今日到期 / 48h 临近 / 考试 / 已逾期 / 已置顶。
- 类型筛选：全部分类 / 作业 / 考试 / 章节 / 练习 / 讨论 / 签到 / 通知 / 其他（仅显示有数据的类型）。
- 计数行「N 条待办 · M 条已归档」，任务行显示课程头像、类型标签、状态标签、标题、课程、截止时间与勾选完成。

### 学习统计与专注（`ui/statsSheet.js`）
- 学习数据与 7 日趋势：总进度环、连续推进天数（90 天本地日志）、已完成 / 总数与完成率、4 项 KPI（待办 / 已完成 / 今日到期 / 已逾期）、近 7 天平均完成进度柱状图、分类进度分布、一键跳转全部卡片。
- 25 分钟专注倒计时（沉浸番茄钟）。

### 学习通（超星）只读同步（`services/chaoxing.js`）
- 支持官方网页登录、扫码登录、账号密码登录（AES-128-CBC 按官方参数在内存中加密直传）、短信验证码登录。
- 只读拉取作业、考试、章节任务点、课堂活动与收件箱通知；**绝不代签、代答、提交作业或绕过人机验证**。
- 遇到滑块 / 安全验证（9010）时在应用内 WebView 打开学习通官方页面，由本人完成验证后自动恢复同步。
- 设置与同步中心：智能同步（增量）、深度全量（重建索引）、同步间隔、断开会话（清除全部 Cookie）。
- 支持前台同步与 `JobScheduler` 后台定时同步（`AutoSyncJobService`）。

### 本地提醒
- `AlarmManager` 本地定时提醒 + 每日学习汇总提醒（可设时间，`ReminderScheduler`）。
- 设备重启 / 应用更新后由 `ReminderReceiver` 自动恢复全部提醒。
- 首次启动先展示隐私政策与用户协议，同意前不启用提醒与联网。

### 数据与隐私
- 全部数据保存在本机（WebView 本地存储 + `SharedPreferences`），无自建服务器、无账号体系、不上传任何数据。
- 支持导出 / 导入 JSON 备份，设置内可一键清空全部本地数据。
- 用户协议与隐私政策见应用内「隐私合规与关于」及官网 https://leteyu.github.io/cha-dian-wang-le/

## 目录结构

```text
cha-dian-wang-le-android/
├── app/
│   ├── build.gradle
│   └── src/main/
│       ├── AndroidManifest.xml
│       ├── java/com/chadianwangle/app/
│       │   ├── MainActivity.java          # WebView 宿主、系统栏/输入法适配、返回键处理
│       │   ├── NativeBridge.java          # JS ↔ 原生桥（状态存取、提醒、同步、触感、学习通会话）
│       │   ├── ChaoxingCookieJar.java     # 学习通 Cookie 持久化与鉴权判定
│       │   ├── ReminderScheduler.java     # AlarmManager 提醒与每日汇总
│       │   ├── ReminderReceiver.java      # 开机/更新后恢复提醒、通知展示
│       │   └── AutoSyncJobService.java    # JobScheduler 后台定时同步
│       ├── res/                           # 图标、主题、网络安全配置
│       └── assets/www/                    # 本地前端（零 CDN）
│           ├── index.html
│           ├── main.js                    # 应用装配、视图切换、返回键与手势协调
│           ├── core/                      # store / taskLogic / motion / privacyDocs
│           ├── styles/                    # tokens.css（设计令牌）/ components.css
│           ├── services/chaoxing.js       # 学习通登录与只读同步引擎
│           └── ui/                        # deckView / liquidDock / listView / modals / statsSheet
├── dist/                                  # 已签名安装包
├── build-apk.ps1                          # aapt2 + javac + d8 + zipalign + apksigner 一键构建
├── REVERSE_ENGINEERING_REPORT.md          # 学习通官网接口取证与同步/安全验证审计报告
├── CHANGELOG.md
└── README.md
```

## 重新构建

在 PowerShell 中运行（依赖 Android SDK build-tools 36.0.0、platforms/android-35、Android Studio 自带 JBR）：

```powershell
powershell -ExecutionPolicy Bypass -File .\build-apk.ps1
```

脚本会输出 `dist/chadianwangle-v5.0.1-signed.apk`，并校验 APK 内资源路径无反斜杠、执行 `apksigner verify`。
