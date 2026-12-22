# 差点忘了 · HarmonyOS NEXT 版（v3.4.2）

> **Apple Studio 冷画布 × 六色流光液态玻璃卡片 × 90° 丝滑交叉溶变详情 × 四槽液态玻璃胶囊 Dock × 超星学习通只读同步**

- **包名**：`com.chadianwang.reminder`
- **版本**：`v3.4.2`（`versionCode 3004002`）
- **技术栈**：100% ArkTS / ArkUI 原生，兼容 HarmonyOS NEXT API 24+
- **获取方式**：不分发预签名 HAP 安装包，请使用 **DevEco Studio** 拉取本目录源码配置签名自行构建，或等待后续正式上架 **华为应用市场（AppGallery）**，敬请期待！

## v3.4.2 旗舰重构亮点

- **1:1 对齐安卓端 3D 流光卡包（`WalletCarouselView.ets`）**
  - Apple Studio 冷调画布（浅色 `#F4F6FA` / 深色 `#0A0C12`）+ 6 套高饱和虹彩液态玻璃卡片皮肤（多层透明边缘径向光晕 + 顶部 28vp 微镜面反光边）。
  - C² 连续余弦钟聚焦曲线、`±11°` 立体圆柱扇形景深与 `springMotion(0.29, 0.89)` 120fps 跟手回弹（通过 `AttributeUpdater` 直驱渲染层，滑动零状态重绘）。
- **90° 丝滑交叉溶变卡片详情 & 防误操作**
  - 竖卡旋转过渡与原位正置横卡交叉淡入（`springMotion(0.26, 0.92)`，零裁切、零空卡闪烁），支持顶部下拉 1:1 弹性返回。
  - 完整详情套件：四格快捷操作中心（专注 25m / 卡片信息 / 写入日历 / 置顶）、常驻 6 色皮肤自定义与恢复自动、学习推进进度 `Slider` + 5 档胶囊、任务元信息与学习通直达、同卡包横向快切胶囊、底部悬浮毛玻璃操作栏（删除二次确认 / 编辑 / 标记完成）。
- **四槽液态玻璃胶囊 Dock（`LiquidGlassDock.ets`）**
  - 卡包 / 清单 / 全部 / 工具严格单液滴机制，支持 Live Scrub-Peek（手指横向滑入实时弹出状态/工具菜单，滑过即收回）。
- **超星学习通只读同步重构（`ChaoxingService.ets` + `ChaoxingParse.ets`）**
  - 覆盖作业、课程考试、账号考试、章节进度、签到、讨论、测验与收件箱通知；局部失败保留旧任务，绝不代签、不刷课、不绕过安全验证。

## 自行构建

1. 使用 **DevEco Studio** 打开本目录（`harmonyos/`）。
2. 在 `File → Project Structure → Signing Configs` 配置你的 HarmonyOS 签名证书。
3. 连接 HarmonyOS NEXT 真机或模拟器，点击运行或执行：

```powershell
hvigorw assembleHap --no-daemon
```
