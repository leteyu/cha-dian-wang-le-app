# 架构与数据流

## 1. 架构原则

1. **原生本机应用。** ArkUI/ArkTS 负责界面和业务；Preferences 保存本机数据，不部署项目自建服务器。
2. **账号级学习通同步。** 登录会话决定课程访问范围。应用读取当前账号课程列表，不请求单位清单、不接受用户输入 FID、不建立单位工作区。
3. **先读取、后合并。** 学习通结果通过课程列表及局部任务完整性检查，再进行账号级合并。部分失败只增量更新，完整成功才清理消失的导入任务。
4. **本机修改优先。** 手工任务和 `manualOverride` 导入任务不会被远端快照覆盖。
5. **后台邮箱隔离。** WorkScheduler Extension 只写入独立待合并邮箱，不直接写前台主状态；前台按 ID/来源合并并持久化后再清理邮箱。
6. **可解释失败。** HTTP 200 不代表数据成功；诊断记录状态码、Content-Type、响应长度、链接候选数、解析数和局部错误，不写 Cookie 或账号凭据。

## 2. 模块职责

| 模块 | 职责 |
|---|---|
| `pages/Index.ets` | 页面状态、导航、业务事件编排；无单位选择或 FID 输入 |
| `components/TaskEditor.ets` | 手工任务/导入任务编辑与校验 |
| `components/TaskRow.ets` | 任务状态、截止信息、日历快捷操作 |
| `common/TaskLogic.ets` | 任务去重、账号级合并、过滤、排序、统计、删除忽略键 |
| `model/AppModels.ets` | 当前任务/设置结构；不含机构实体及分区字段 |
| `common/ChaoxingParse.ets` | 学习通只读解析：状态分档、活动分类、收件箱、结课状态 |
| `services/ChaoxingService.ets` | 登录挑战、Cookie Jar、账号课程列表、作业/考试/章节/活动/收件箱只读读取 |
| `services/LocalStore.ets` | 主状态与独立后台待合并邮箱 |
| `services/AutoSyncScheduler.ets` | WorkScheduler 注册/取消和配置 |
| `extension/AutoSyncExtensionAbility.ets` | 独立进程恢复安全会话、账号级静默同步、发布新增提醒 |
| `services/SessionVault.ets` | 用户明确同意后将 Cookie 快照写入 AssetStoreKit |
| `services/ReminderService.ets` | 每日提醒、截止/开考提醒和新增任务通知 |
| `services/CalendarService.ets` | Calendar Kit 单项/批量考试事件写入 |
| `services/BackupService.ets` | JSON 导入导出与版本归一化 |

## 3. 数据边界

### 本机任务

任务保留标题、课程名、任务类型、学期、截止时间、考试开始时间、进度、完成状态、备注、来源、源 ID、链接和人工覆盖标志。**当前模型不包含 institutionId、学校实体、默认 FID 或单位工作区。**旧 JSON 中的这些字段在归一化时被忽略，其他有效任务信息保留。

### 课程身份

新课程身份由平台返回的 `courseId:classId` 组成。旧版本曾生成带 FID 前缀的 `fid:courseId:classId`，`normalizeCourseIdentity()` 只为兼容旧任务匹配而剥离前缀；不会再读取或存储 FID。忽略列表为已删除导入任务保存 ID、来源 URL 和稳定记录签名，降低平台任务 ID 变化后的重复导入风险。

## 4. 账号级同步流程

```text
学习通 App 扫码确认
        ↓
验证当前登录门户与 Cookie
        ↓
请求账号级课程列表（不添加单位/FID筛选）
        ↓
解析课程 ID / 班级 ID / CPI / 课程名 / 学期
        ↓
逐课程只读读取作业、课程考试、课堂活动与章节进度
        ↓
读取账号考试列表与收件箱
        ↓
检查课程列表与每类任务读取完整性
        ↓
mergeChaoxingTasks(本机任务, 账号导入快照, 忽略键, complete)
        ↓
本机保存 + 新任务/新考试通知 + 最近同步摘要
```

主接口和兼容课程页都以当前登录会话为依据。兼容 HTML 解析不依赖单一 `stucoursemiddle` 路径名，而是根据课程 ID、班级 ID 和 CPI 参数识别链接，并兼容常见 HTML 实体、URL 编码和脚本内链接。

## 5. 自动同步跨进程数据流

```text
WorkScheduler
   ↓
AutoSyncExtensionAbility（独立进程）
   ↓
AssetStoreKit 恢复用户明确保存的 Cookie
   ↓
ChaoxingService.syncTasks(75 秒业务预算)
   ↓
mergeChaoxingTasks(本机快照, 账号级同步结果, 忽略键, complete)
   ↓
pending_background_sync_json（独立 Preferences 文件）
   ↓
前台每 30 秒/重新打开时读取邮箱
   ↓
按任务来源/ID 合并到当前主状态
   ↓
主状态持久化成功后清理邮箱
```

Extension 不写主 `state_json`。待合并邮箱只包含本次学习通导入任务和完整性标志，不包含手工任务、旧 AppState 或单位快照。失败邮箱仅记录失败摘要，不把旧任务假装成新结果。

## 6. 合并规则

1. 以学习通来源和任务 ID 优先匹配；旧版本记录再按来源类型、课程身份、源链接/标题回退匹配。
2. 已匹配任务保留本机 ID、完成状态和进度，更新平台标题、截止/开始时间、状态和链接。
3. 手工任务与 `manualOverride=true` 的学习通任务保持本机内容。
4. `complete=false` 只新增/更新，不清理旧导入任务。
5. `complete=true` 可清理账号课程范围中已不再返回的普通学习通导入项；不会触及手工任务及本机覆盖记录。
6. 忽略键命中的任务不重新导入；用户可显式清空忽略列表恢复导入。

## 7. 筛选和提醒

列表、统计、每日进度和 ReminderAgent 统一使用同一套日期/类型/学期过滤逻辑。学期是任务元数据，不是账号或单位隔离条件。学习通作业/考试/章节类型开关不隐藏手工任务。考试提醒按开考时间；普通任务按截止时间。
