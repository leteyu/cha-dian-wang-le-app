# 自动同步、提醒与考试日历

## 1. 同步策略

默认设置：
- 自动同步：开启。
- 同步间隔：60 分钟。
- 允许自定义：30–1440 分钟。
- 新任务通知：开启。
- 新考试通知：开启。
- 后台记住登录：默认关闭，必须用户主动开启。

### 前台

当应用页面运行、学习通 Service 已连接且自动同步开启时，Index 使用可取消的前台间隔计时器按用户设置执行静默同步。静默同步不弹“同步成功”提示；只有出现真正新增的任务/考试，且对应通知开关打开时，才发布通知。

页面退出时会清理前台 Timer，避免页面销毁后仍有重复定时器。重新进入页面时读取本机状态和安全会话，并立即补偿同步一次。

### 后台

`AutoSyncScheduler` 为 `AutoSyncExtensionAbility` 注册持久 WorkScheduler 任务。WorkScheduler 使用系统延迟任务，不等同于精确闹钟。

HarmonyOS 官方 WorkScheduler 说明当前给出的限制包括：活跃应用组最小执行间隔 2 小时；更低活跃分组可能是 4/24/48 小时，受限组可能禁止；系统根据内存、电量、温度和使用习惯延迟调度；单次 Extension 回调最长约 2 分钟。见 [华为 WorkScheduler 指南](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/work-scheduler/)。

因此：
- 30 分钟/60 分钟是前台精确间隔，不是后台保证。
- 后台调度设为至少 120 分钟并由系统决定何时运行。
- 如果系统很久不调度、用户强行停止应用、系统处于受限状态或网络不可用，后台同步可能不会及时执行。
- 应用重新进入前台时会读取待合并结果并补偿同步。

## 2. 为什么需要“记住登录”选项

WorkScheduler Extension 由系统在独立进程中启动。前台 `ChaoxingService` 内存里的 Cookie 不会自动存在于 Extension 进程。

用户开启“记住登录，用于后台同步”后：
1. 当前学习通会话快照写入 AssetStoreKit。
2. 仅 Extension 读取这个安全资产恢复会话。
3. 关闭选项或断开连接时清除 AssetStore 条目。
4. JSON 备份、Preferences 普通设置和日志均不包含 Cookie。

这是一项敏感授权，默认关闭。平台安全校验或登录过期时需要用户重新扫码；应用恢复前台时会关闭失效的记住登录开关并清理失效安全会话。若目标 SDK/设备不支持安全资产读写，后台同步应视为不可用，不得退回明文 Preferences。

## 3. 后台同步结果合并

后台 Extension 不能直接保存完整 AppState，否则有机会用后台旧快照覆盖 UIAbility 新修改的任务或设置。当前做法：
- Extension 只向独立 Preferences 文件 `chadianwang_sync_mailbox_v1` 写入当前登录账号的课程同步结果，不与前台 AppState 文件共用同一持久化文件。
- 失败只写入同步失败摘要和空任务数组。
- UIAbility 每 30 秒和页面出现时检查邮箱。
- `LocalStore.consumePendingSync` 把该批任务与最新本机状态合并；主状态 flush 确认完成后才清空邮箱，崩溃时允许幂等重放。
- 完整读取才允许清理账号课程范围内已失效的自动导入任务。

## 4. 提醒规则

- 每日提醒时间可修改，默认 20:00。
- 普通任务按截止时间提醒，考试按开考时间提醒；提前量可修改，默认 60 分钟。
- 新任务和新考试通知各自有独立开关。
- 定期同步没有新增项目时保持静默。
- 通知权限由系统管理；用户拒绝通知时，同步仍可运行，但不会显示新项目通知。
- 任务截止提醒由 ReminderAgent 代理，不依赖 Index 计时器在后台运行。

## 5. 考试日历

CalendarService 使用 Calendar Kit 建立独立本机日历“差点忘了 · 考试安排”。每个考试事件含标题、开始时间、结束时间、课程、学期、备注、来源 ID 和链接（若有）。

支持：
- 单条考试卡片的“日历”快捷入口。
- 任务选择模式下批量选中考试后统一写入。
- 设置页一键写入所有未导出的考试。
- 每次导出前请求 `ohos.permission.WRITE_CALENDAR`。
- 自定义事件提醒提前量，范围 0–10080 分钟；0 表示不设置提醒。
- 导出去重键由任务 ID、开始时间和截止时间组成，防止重复批量导出。

Calendar Kit 的 `addEvents` 支持批量创建事件；事件提醒通过 `reminderTime`（开始前分钟数）配置。详见 [华为 Calendar Kit 日程管理](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/calendarmanager-event-developer/)。

注意：已导出状态由本应用本机记录。用户在系统日历中手动删除事件后，本应用不会自动读取日历核对并恢复；修改考试时间后任务键变化，会按新事件重新导出。
