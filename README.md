# 差点忘了（双端旗舰重构版）

> 重要截止，再也不会差点忘了。  
> 一款完全运行在本机的学习任务与考试提醒工具：**Apple Studio 冷画布 × 六色流光液态玻璃卡片 × 90° 丝滑详情展开 × 四槽液态玻璃胶囊 Dock × 超星学习通只读同步**。

🌐 **官方网站**：[https://leteyu.github.io/cha-dian-wang-le/](https://leteyu.github.io/cha-dian-wang-le/)  
📦 **安装包发布**：[GitHub Releases](https://github.com/leteyu/cha-dian-wang-le-app/releases)

---

## 获取与下载

| 平台 | 最新版本 | 包名 | 获取方式 |
| :--- | :--- | :--- | :--- |
| **Android** | `v5.0.2` (`502`) | `com.chadianwangle.app` | 👉 [下载签名 APK（165 KB）](https://github.com/leteyu/cha-dian-wang-le-app/releases/download/v5.0.2/chadianwangle-v5.0.2-signed.apk)（Android 8.0+，SHA-256 `883ef777…2c35`） |
| **HarmonyOS NEXT** | `v3.4.2` (`3004002`) | `com.chadianwang.reminder` | 🔧 **不分发预签名 HAP** · 拉取 [`harmonyos/`](./harmonyos) 源码使用 DevEco Studio 自行签名构建，或等待后续正式上架 **华为应用市场（AppGallery）**，敬请期待！ |

---

## 仓库结构

```text
cha-dian-wang-le-app/
├── harmonyos/          # HarmonyOS NEXT v3.4.2（100% ArkTS / ArkUI 原生工程，API 24+）
└── android/            # Android v5.0.2（原生 Java 外壳 + 离线本地资源，Android 8.0+）
```

## 核心设计 & 功能亮点

- **Apple Studio 冷画布与六色流光卡片**：冷调哑光画布（`#F4F6FA` / `#0A0C12`）搭配 6 套高饱和虹彩液态玻璃卡片皮肤，双端 1:1 统一 C² 连续余弦钟聚焦曲线与 `±11°` 3D 圆柱扇形景深。
- **90° 丝滑交叉溶变卡片详情 & 防误操作**：轻点卡片以临界阻尼弹簧平滑旋转 `-90°` 并与原位正置横卡交叉淡入（零裁切、零空卡闪烁），内置四格快捷中心（专注 25m / 卡片信息 / 写入日历 / 置顶）、常驻 6 色皮肤自定义、学习进度滑块、同卡包快速切换与底部悬浮操作栏；日常浏览防误触，所有修改收归详情页。
- **四槽液态玻璃胶囊 Dock（Live Scrub-Peek）**：卡包 / 清单 / 全部 / 工具四槽单液滴架构，手指横向滑入即实时弹性展开状态或工具菜单，滑过即收回。
- **上滑即完成 + 撤销**：严格方向锁定的上滑完成手势，带弹性回弹与即时撤销条。
- **超星学习通只读同步**：支持网页 / 扫码 / 密码 / 短信登录，只读拉取作业、考试、章节、讨论、签到与收件箱通知；遇到安全验证（9010）在应用内打开官方页面由本人验证后自动恢复，绝不绕过、绝不代签代交。
- **隐私优先 · 零追踪**：无自建服务器、无账号体系、无统计/广告 SDK，数据完全保存在本机，支持 JSON 备份导入导出。

## 构建说明

### HarmonyOS NEXT（[`harmonyos/`](./harmonyos)）
> 本仓库与 Release **不上传预签名 HAP 安装包**。请自行使用 DevEco Studio 配置签名构建，或等待后续上架华为应用市场，敬请期待。

1. 使用 **DevEco Studio** 打开 `harmonyos/` 目录。
2. 在 `File → Project Structure → Signing Configs` 配置你自己的签名证书（公开发布仓库不包含私钥）。
3. 连接 HarmonyOS NEXT 真机或模拟器，点击运行或执行 `hvigorw assembleHap`。

### Android（[`android/`](./android)）
1. 直接前往 [Releases](https://github.com/leteyu/cha-dian-wang-le-app/releases/tag/v5.0.2) 下载已签名的 `chadianwangle-v5.0.2-signed.apk`。
2. 如需自行编译，确保已安装 JDK 17+ 与 Android SDK（API 35+），配置签名密钥后在 `android/` 目录执行 `.\build-apk.ps1`。

## 相关链接

- 官方网站：[https://leteyu.github.io/cha-dian-wang-le/](https://leteyu.github.io/cha-dian-wang-le/)
- 官网仓库：[https://github.com/leteyu/cha-dian-wang-le](https://github.com/leteyu/cha-dian-wang-le)
- 用户协议：[https://leteyu.github.io/cha-dian-wang-le/agreement.html](https://leteyu.github.io/cha-dian-wang-le/agreement.html)
- 隐私政策：[https://leteyu.github.io/cha-dian-wang-le/privacy.html](https://leteyu.github.io/cha-dian-wang-le/privacy.html)
