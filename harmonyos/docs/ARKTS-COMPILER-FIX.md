# ArkTS 编译错误修复说明（2.0.3）

本次修复依据开发者在 DevEco Studio / `compatibleSdkVersion: 6.1.1(24)` 下提供的 `CompileArkTS` 日志。没有禁用严格检查，也没有提高最低兼容 SDK。

## 诊断与处理

| 编译诊断 | 原因 | 修复 |
|---|---|---|
| `10605008 arkts-no-any-unknown` | `isSecurityBlockError` 显式使用 `unknown` | 参数收窄为 `Error`，调用方先进行 `instanceof Error` 判断 |
| `10605087 arkts-limited-throw` | catch 捕获值被直接 `throw` | 创建新的 `Error` 并保留错误消息后抛出 |
| `10605038 arkts-no-untyped-obj-literals` | 查询/表单参数以内联对象传入泛型 Record | 新增 `QueryPair` 接口，所有参数以 `QueryPair[]` 传递 |
| `enableAutoCookie` SDK 警告 | API 起始版本为 26.0.0，项目最低兼容 SDK 为 6.1.1(24) | 移除调用；继续使用应用自己的 Cookie Jar 和手动 Cookie 请求头 |
| NetworkKit 请求异常警告 | Promise 请求可能拒绝 | 增加 `catch` 并规范化为 `Error`，`finally` 中始终销毁 HttpRequest |

## 需要在本机复测

请在 DevEco Studio 中打开解压后的 `cha-dian-wang-le-harmonyos-2.0.3` 根目录，使用原来的产品配置重新执行：

```powershell
& "C:\Program Files\Huawei\DevEco Studio\tools\node\node.exe" `
  "C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.js" `
  --mode module -p product=default assembleHap --analyze=normal --parallel --incremental --daemon
```

如果仍失败，请把新的完整 `CompileArkTS` 错误列表（从第一条 `ArkTS Compiler Error` 开始）发回。新错误可能来自后续检查阶段，不能仅凭旧日志预判全部已清零。
