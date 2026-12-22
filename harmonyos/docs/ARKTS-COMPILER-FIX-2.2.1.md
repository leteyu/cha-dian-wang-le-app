# ArkTS 编译修复说明 · 2.2.1

## 对应用户构建环境

- DevEco Studio：用户本机实际构建环境
- compatible SDK：6.1.1(24)
- 构建任务：`entry:default@CompileArkTS`

## 根因

2.2.0 的 `CalendarService.ets` 将权限请求返回值误写为 `abilityAccessCtrl.PermissionRequestResult`。在当前 SDK Kit 类型声明中，`PermissionRequestResult` 是 `@kit.AbilityKit` 的顶层导出类型，不是 `abilityAccessCtrl` 命名空间成员，因此编译器报错：

`Namespace 'abilityAccessCtrl' has no exported member 'PermissionRequestResult'`。

## 修复

将导入改为：

```ts
import { abilityAccessCtrl, common, PermissionRequestResult } from '@kit.AbilityKit';
```

并将变量声明改为：

```ts
let result: PermissionRequestResult;
```

官方 HarmonyOS Kit 文档的导入示例也采用从 `@kit.AbilityKit` 导入 `PermissionRequestResult` 的方式。

## 异常处理警告

针对构建日志指出的 6 个“Function may throw exceptions”位置：

- `SessionVault.ets`：为 `asset.query` 和 `asset.add` 增加 try/catch，转成带上下文的 `Error`；不存在的会话仍按未登录处理。
- `CalendarService.ets`：为 `requestPermissionsFromUser`、`createCalendar`、`setConfig` 和 `addEvents` 增加 try/catch。
- 日历写入失败时不会返回导出成功标记，避免本地去重状态与系统日历实际状态不一致。

## 验证边界

本次修复已通过源码结构、配置文件和模拟 Kit 类型声明检查。交付容器没有 DevEco Studio 及 HarmonyOS ArkTS SDK，不能在此声称真实 `CompileArkTS` 已通过。请在本机 compatible SDK 6.1.1(24) 上重新执行 `assembleHap`；如仍有错误，以新日志为准继续修复。
