import { WorkSchedulerExtensionAbility, workScheduler } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppState, AppSettings, TaskItem, cloneSettings } from '../model/AppModels';
import { LocalStore, PendingSyncBatch } from '../services/LocalStore';
import { SessionVault } from '../services/SessionVault';
import { ChaoxingService, ChaoxingSyncResult, ChaoxingSessionSnapshot } from '../services/ChaoxingService';
import { mergeChaoxingTasks } from '../common/TaskLogic';

const DOMAIN: number = 0x0000;
const TAG: string = 'ChadianAutoSync';

export default class AutoSyncExtensionAbility extends WorkSchedulerExtensionAbility {
  onWorkStart(workInfo: workScheduler.WorkInfo): void {
    hilog.info(DOMAIN, TAG, 'background sync work started: %{public}d', workInfo.workId);
    void this.runSilentSync();
  }

  onWorkStop(workInfo: workScheduler.WorkInfo): void {
    hilog.info(DOMAIN, TAG, 'background sync work stopped: %{public}d', workInfo.workId);
  }

  private async publishNewItems(items: TaskItem[], settings: AppSettings): Promise<void> {
    const newTasks: TaskItem[] = items.filter((item: TaskItem) =>
      item.type !== '考试' && settings.notifyNewTasksEnabled);
    const newExams: TaskItem[] = items.filter((item: TaskItem) =>
      item.type === '考试' && settings.notifyNewExamsEnabled);
    if (newTasks.length === 0 && newExams.length === 0) {
      return;
    }
    const requests: notificationManager.NotificationRequest[] = [];
    if (newTasks.length > 0) {
      requests.push({
        id: 22020101,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: `发现 ${newTasks.length} 项新学习任务`,
            text: newTasks.slice(0, 2).map((item: TaskItem) => item.title).join('、'),
            additionalText: '已静默同步到本机任务列表'
          }
        }
      });
    }
    if (newExams.length > 0) {
      requests.push({
        id: 22020102,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: `发现 ${newExams.length} 项新考试`,
            text: newExams.slice(0, 2).map((item: TaskItem) => item.title).join('、'),
            additionalText: '可在应用中批量写入系统日历'
          }
        }
      });
    }
    for (const request of requests) {
      try {
        await notificationManager.publish(request);
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'publish new task notification failed: %{public}s', JSON.stringify(error));
      }
    }
  }

  private async runSilentSync(): Promise<void> {
    try {
      const state: AppState = LocalStore.load(this.context);
      const settings: AppSettings = state.settings;
      if (!settings.autoSyncEnabled || !settings.rememberLoginForAutoSync) {
        return;
      }
      const snapshot: ChaoxingSessionSnapshot | undefined = await SessionVault.load();
      if (snapshot === undefined) {
        return;
      }
      const service: ChaoxingService = new ChaoxingService();
      if (!service.restoreSession(snapshot)) {
        return;
      }

      const previousPending: PendingSyncBatch | undefined = LocalStore.loadPendingSync(this.context);
      let baselineTasks: TaskItem[] = state.tasks;
      if (previousPending !== undefined) {
        baselineTasks = mergeChaoxingTasks(state.tasks, previousPending.tasks,
          settings.ignoredTaskIds, previousPending.complete).tasks;
      }

      // A single account-level scan: no institution chooser, FID lookup or workspace partition.
      const result: ChaoxingSyncResult = await service.syncTasks(75000, state.chaoxingRest, false);
      const merged = mergeChaoxingTasks(baselineTasks, result.tasks,
        settings.ignoredTaskIds, result.complete, result.scannedCourseKeys);

      // Preserve unconsumed partial batches until a full account-wide snapshot succeeds.
      let mailboxTasks: TaskItem[] = result.tasks;
      if (!result.complete && previousPending !== undefined) {
        mailboxTasks = mergeChaoxingTasks(previousPending.tasks, result.tasks,
          settings.ignoredTaskIds, false).tasks;
      }

      const syncedAt: string = new Date().toISOString();
      const summary: string = result.authExpired
        ? '后台静默同步：学习通登录态已失效，请在应用内重新连接'
        : (result.busyUntil > Date.now()
          ? '后台静默同步：学习通处于限流冷静期，已保留本地任务'
          : (`后台静默同步：读取 ${result.courseCount} 门课程，获取 ${result.tasks.length} 项任务` +
            (result.readCourses < result.courseCount ? `，完整读取 ${result.readCourses} 门` : '') +
            (result.errors.length > 0 ? `，${result.errors.length} 项局部异常` : '')));
      const batch: PendingSyncBatch = {
        tasks: mailboxTasks,
        complete: result.complete,
        syncedAt: syncedAt,
        summary: summary,
        rest: result.rest,
        notices: result.notices,
        scannedCourseKeys: result.scannedCourseKeys
      };
      if (!(await LocalStore.savePendingSync(this.context, batch))) {
        throw new Error('后台同步已读取，但无法写入待合并数据；本机任务未被覆盖。');
      }
      const nextSettings: AppSettings = cloneSettings(settings);
      nextSettings.lastSyncAt = syncedAt;
      nextSettings.lastSyncSummary = summary;
      await this.publishNewItems(merged.newlyAdded, nextSettings);
      hilog.info(DOMAIN, TAG, 'account-wide background sync completed: new=%{public}d total=%{public}d',
        merged.newlyAdded.length, merged.tasks.length);
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '后台同步失败';
      try {
        const previousPending: PendingSyncBatch | undefined = LocalStore.loadPendingSync(this.context);
        const batch: PendingSyncBatch = {
          tasks: previousPending !== undefined ? previousPending.tasks : [],
          complete: false,
          syncedAt: new Date().toISOString(),
          summary: `后台静默同步失败：${message.substring(0, 140)}`,
          rest: previousPending !== undefined ? previousPending.rest : {},
          notices: previousPending !== undefined ? previousPending.notices : [],
          scannedCourseKeys: previousPending !== undefined ? previousPending.scannedCourseKeys : []
        };
        await LocalStore.savePendingSync(this.context, batch);
      } catch (saveError) {
        hilog.warn(DOMAIN, TAG, 'save background failure status failed: %{public}s', JSON.stringify(saveError));
      }
      hilog.warn(DOMAIN, TAG, 'account-wide background silent sync failed: %{public}s', message);
    }
  }

}
