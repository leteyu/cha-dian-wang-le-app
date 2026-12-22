# 学习通官网接口逆向取证与 Android v5.0.1 同步 / 安全验证审计报告

- **版本**：v5.0.1（`versionCode: 501`）
- **目标项目**：`cha-dian-wang-le-android`（包名 `com.chadianwangle.app`）
- **分析方法**：遵循 `reverse-skill`（`js-reverse` Observe-first + 协议直连取证），全程只读探测官网公开页面与前端脚本，不绕过任何验证码或风控。

---

## 1. 官网接口与前端脚本实测证据

### 1.1 登录与加密（`passport2.chaoxing.com` / `passport2.xuexitong.com`）
- 实测 `GET /mlogin?fid=-1&newversion=true&refer=https%3A%2F%2Fi.chaoxing.com%2F` 返回 `HTTP 200 OK`，隐藏字段包含：`fid=-1`、`refer`、`t=true`、`forbidotherlogin=0`、`doubleFactorLogin=0`、`independentId=0`、`independentNameId=0`、`uuid`（32 位 hex）、`enc`（32 位 hex）。
- 实测拉取 `https://passport2-static.chaoxing.com/js/fanya/mobile/login.js?v=20261029`：
  - `encryptByAES(message, "u2oh6Vu^HWe4_AES")`：AES-128-CBC / PKCS7（等价 Java `AES/CBC/PKCS5Padding`），`IV = UTF8(key)`，输出标准 Base64。
  - 密码登录 `POST /fanyalogin`：`fid`, `uname`(AES), `password`(AES), `refer`, `t=true`, `doubleFactorLogin=0`, `forbidotherlogin=0`, `independentId=0`, `independentNameId=0`；响应含 `containTwoFactorLogin`（二次验证）与 `weakpwd`（弱密码强制跳转 `/v11/updateweakpwd`）。
  - 短信登录 `POST /fanyaloginbycode`：`verCode` 为 `encodeURIComponent(encryptByAES(code, transferKey))` 后再表单编码；前置调用 `/num/booleanCode`、`/isPhoneExist`、`/num/phonecode`。
  - 扫码登录：`GET /createqr?uuid=...&fid=-1` + `POST /getauthstatus`。

### 1.2 核心业务数据接口（全量实测状态）
| 模块 | 官网接口 | 实测状态 | 应用对应实现 |
|---|---|---|---|
| 课程主列表 | `mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&rss=1` | `200`（未登录返回 `{"result":0,"msg":"请重新登录","status":false}`） | `chaoxing.js:fetchCourses()`（含镜像域 + 兜底 `courselistdata` + 脚本跳转跟随） |
| 课程元数据 | `mooc1.chaoxing.com/visit/stucoursemiddle` | `302` 存在 | `chaoxing.js:fetchCourseMeta()`（提取 302 落地 `stuenc`、`workEnc`、`openc`） |
| 课程作业 | `mooc1.chaoxing.com/mooc2/work/list` | `302` 存在 | `chaoxing.js:fetchHomework()`（支持单门最多 6 次详情补读截止时间与状态） |
| 课程考试 | `mooc1.chaoxing.com/exam-ans/mooc2/exam/exam-list` | `302` 存在 | `chaoxing.js:fetchCourseExams()`（解析起止区间与状态） |
| 账号总考试 | `mooc1-api.chaoxing.com/exam-ans/exam/test/examcode/examlist` | `302` 存在 | `chaoxing.js:fetchAccountExams()`（兼容 6~8 列 `dataTr` 表格） |
| 章节任务点 | `mooc2-ans.chaoxing.com/mooc2-ans/mycourse/studentcourse` | `302` 存在 | `chaoxing.js:fetchChapter()`（解析 `已完成任务点: X/Y` 与暂无任务点） |
| 课堂活动 | `mobilelearn.chaoxing.com/v2/apis/active/student/activelist` | 存在（缺有效参数/会话时 500 或 302 至 passport） | `chaoxing.js:fetchCourseActivities()`（覆盖签到/签退/讨论/练习/问卷/投票/互动练习 + `stuUrl` & 讨论 `uuid` 链接） |
| 收件箱通知 | `notice.chaoxing.com/pc/notice/getNoticeList`（POST） | `302` 存在 | `chaoxing.js:fetchNotices()` + `harvestNoticeTasks()` + `enrichLinkedTasks()`（最多 18 次补读） |
| 单次 9010 入口 | `mooc1.chaoxing.com/antispiderShowVerify.ac` | 无挑战态时 `404` | 确认不可硬编码调用；直接由官方 WebView 加载被拦截业务页渲染真实 9010 验证页 |

---

## 2. 本轮逆向发现并修复的问题（v5.0.1）

1. **弱密码登录分支补全（`chaoxing.js:loginByPassword`）**：对齐 `login.js` L194，检测到 `payload.weakpwd === true` 时不再报空泛错误，明确引导用户在官方网页登录页完成弱密码校验或改密。
2. **账号级考试表兼容 6~7 列（`chaoxing.js:fetchAccountExams`）**：由 `cells.length >= 8` 放宽至 `cells.length >= 6` 并空值保护 `cells[2]`/`cells[3]`，避免部分院校考试表无成绩列时整表丢失。
3. **课程考试开始时间区间解析（`chaoxing.js:fetchCourseExams`）**：除匹配 `开始时间 ...` 外，新增匹配 `YYYY-MM-DD HH:mm 至 ...` 区间起始时间，确保导出系统日历时起止时间完整。
4. **9010 验证页精准识别与过期挑战恢复（`MainActivity.java`）**：
   - `VERIFY_BLOCK_PATTERN` 移除裸 `9010`，改为 `9010` 必须伴随「验证码 / 验证 / 操作异常」才判仍在拦截中（对齐 `chaoxing.js` 与鸿蒙端，避免正常页面数字误判）。
   - 手动点「刷新」时若上一页为过期单次挑战（`HTTP 404/405`），自动切换至官方课程入口 `https://mooc1.chaoxing.com/visit/courses` 重新触发或恢复会话。
5. **底层安全验证体系（已 1:1 对齐鸿蒙架构）**：
   - `ChaoxingCookieJar.java` 独立结构化会话罐（主机级 `JSESSIONID`/`route`/`acw_tc` 与父域共享鉴权 Cookie 严格隔离，零重复、零串域）。
   - 严禁在 `onReceivedHttpError` 中劫持 HTTP 403（学习通 9010 验证码页常带 403 状态码）；面板内完成会话回验后再关闭并按 `6s → 20s → 45s` 自动续传。

---

## 3. 合规边界

- 全程严格只读同步，仅访问 `*.chaoxing.com` / `*.xuexitong.com` 官方 HTTPS 域名。
- 不代签、不代答、不提交作业，不识别/不代填/不绕过任何滑块、图片验证码或 9010 人机验证；所有安全验证均由用户本人在应用内官方 WebView 完成。
