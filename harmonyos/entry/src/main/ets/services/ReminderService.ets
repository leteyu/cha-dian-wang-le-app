import { reminderAgentManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppSettings, TaskItem } from '../model/AppModels';
import { parseDueMs, timeStringToMinutes } from '../common/DateUtils';
import { filterTasks, pendingSorted } from '../common/TaskLogic';

const DOMAIN: number = 0x0000;
const TAG: string = 'ChadianLocal';
const DAILY_NOTIFICATION_ID: number = 20261215;
const NEW_TASK_NOTIFICATION_ID: number = 22020101;
const NEW_EXAM_NOTIFICATION_ID: number = 22020102;

function taskReminderMoment(value: string, isExamStart: boolean): number {
  if (isExamStart) {
    const dateOnly: RegExpMatchArray | null = value.match(/^(\d{4})-(\d{2})-(\d{2})$/);
    if (dateOnly !== null) {
      return new Date(Number(dateOnly[1]), Number(dateOnly[2]) - 1, Number(dateOnly[3])).getTime();
    }
  }
  return parseDueMs(value);
}

/** 本机系统代理提醒：每日提醒 + 截止前提醒，不依赖任何服务器。 */
export class ReminderService {
  private context: common.UIAbilityContext;
  private queue: Promise<void> = Promise.resolve();
  private permissionAttempted: boolean = false;
  private permissionDenied: boolean = false;
  private notificationSeed: number = 200000 + (Date.now() % 900000000);

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  private enqueue<T>(task: () => Promise<T>): Promise<T> {
    const run: Promise<T> = this.queue.then((): Promise<T> => task(), (): Promise<T> => task());
    this.queue = run.then((): void => {
    }, (): void => {
    });
    return run;
  }

  private nextNotificationId(): number {
    this.notificationSeed += 1;
    if (this.notificationSeed >= 2000000000) {
      this.notificationSeed = 200001;
    }
    if (this.notificationSeed === DAILY_NOTIFICATION_ID) {
      this.notificationSeed += 1;
    }
    return this.notificationSeed;
  }

  async isEnabled(): Promise<boolean> {
    try {
      return await notificationManager.isNotificationEnabled();
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'query notification failed: %{public}s', JSON.stringify(error));
      return false;
    }
  }

  /** 用户主动点击“开启通知”时调用，必定尝试弹出系统授权框。 */
  async requestPermission(): Promise<boolean> {
    const already: boolean = await this.isEnabled();
    if (already) {
      this.permissionDenied = false;
      return true;
    }
    this.permissionAttempted = true;
    try {
      await notificationManager.requestEnableNotification(this.context);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'request notification failed: %{public}s', JSON.stringify(error));
    }
    const enabled: boolean = await this.isEnabled();
    this.permissionDenied = !enabled;
    return enabled;
  }

  private async ensurePermission(allowPrompt: boolean): Promise<boolean> {
    const enabled: boolean = await this.isEnabled();
    if (enabled) {
      this.permissionDenied = false;
      return true;
    }
    if (!allowPrompt) {
      return false;
    }
    if (this.permissionAttempted && this.permissionDenied) {
      return false;
    }
    this.permissionAttempted = true;
    try {
      await notificationManager.requestEnableNotification(this.context);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'request notification failed: %{public}s', JSON.stringify(error));
    }
    const nowEnabled: boolean = await this.isEnabled();
    this.permissionDenied = !nowEnabled;
    return nowEnabled;
  }

  /** Only newly discovered items are published; periodic successful sync stays silent. */
  async notifyNewItems(items: TaskItem[], settings: AppSettings): Promise<void> {
    const newTasks: TaskItem[] = items.filter((item: TaskItem) =>
      item.type !== '考试' && settings.notifyNewTasksEnabled);
    const newExams: TaskItem[] = items.filter((item: TaskItem) =>
      item.type === '考试' && settings.notifyNewExamsEnabled);
    if (newTasks.length === 0 && newExams.length === 0 || !(await this.ensurePermission(false))) {
      return;
    }
    if (newTasks.length > 0) {
      const taskTitles: string = newTasks.slice(0, 2).map((item: TaskItem) => item.title).join('、');
      const request: notificationManager.NotificationRequest = {
        id: NEW_TASK_NOTIFICATION_ID,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: `新增 ${newTasks.length} 项学习任务`,
            text: taskTitles,
            additionalText: '已静默同步到本机任务列表'
          }
        }
      };
      try {
        await notificationManager.publish(request);
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'publish new task notice failed: %{public}s', JSON.stringify(error));
      }
    }
    if (newExams.length > 0) {
      const examTitles: string = newExams.slice(0, 2).map((item: TaskItem) => item.title).join('、');
      const request: notificationManager.NotificationRequest = {
        id: NEW_EXAM_NOTIFICATION_ID,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: `新增 ${newExams.length} 项考试`,
            text: examTitles,
            additionalText: '已同步到本机，可批量写入系统日历'
          }
        }
      };
      try {
        await notificationManager.publish(request);
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'publish new exam notice failed: %{public}s', JSON.stringify(error));
      }
    }
  }

  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private isLimitError(error: Object): boolean {
    try {
      return JSON.stringify(error).includes('1700002');
    } catch (jsonError) {
      return false;
    }
  }

  /**
   * 发布单条提醒：系统对每个应用的提醒数量有上限（超限返回 1700002）。
   * 取消全部提醒后计数释放存在延迟，因此遇到上限时短暂等待后重试一次，
   * 仍失败则把错误抛给调用方，由调用方停止继续发布，避免刷错误日志。
   */
  private async publish(request: reminderAgentManager.ReminderRequest): Promise<boolean> {
    try {
      await reminderAgentManager.publishReminder(request);
      return true;
    } catch (error) {
      if (!this.isLimitError(error)) {
        hilog.warn(DOMAIN, TAG, 'publish reminder failed: %{public}s', JSON.stringify(error));
        return false;
      }
      await this.delay(1000);
      try {
        await reminderAgentManager.publishReminder(request);
        return true;
      } catch (retryError) {
        hilog.warn(DOMAIN, TAG, 'publish reminder failed after retry: %{public}s', JSON.stringify(retryError));
        return false;
      }
    }
  }

  private buildWantAgent(): reminderAgentManager.WantAgent {
    return {
      pkgName: this.context.abilityInfo.bundleName,
      abilityName: this.context.abilityInfo.name
    };
  }

  private async scheduleDaily(tasks: TaskItem[], settings: AppSettings): Promise<boolean> {
    const minutes: number = timeStringToMinutes(settings.dailyReminderTime);
    const now: number = Date.now();
    let todo: number = 0;
    let overdue: number = 0;
    for (const task of tasks) {
      if (task.done || task.progress >= 100) {
        continue;
      }
      todo += 1;
      const due: number = parseDueMs(task.dueAt);
      if (Number.isFinite(due) && due < now) {
        overdue += 1;
      }
    }
    const title: string = overdue > 0
      ? `差点忘了 · 有 ${overdue} 项任务已逾期`
      : (todo > 0 ? `差点忘了 · 今日还有 ${todo} 项待办` : '差点忘了 · 检查今天的学习任务');
    const request: reminderAgentManager.ReminderRequestAlarm = {
      reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM,
      hour: Math.floor(minutes / 60),
      minute: minutes % 60,
      daysOfWeek: [1, 2, 3, 4, 5, 6, 7],
      title: title,
      content: '打开卡包查看待办，快速推进今天的作业与考试安排。',
      notificationId: DAILY_NOTIFICATION_ID,
      wantAgent: this.buildWantAgent()
    };
    return await this.publish(request);
  }

  private async scheduleDeadlines(tasks: TaskItem[], settings: AppSettings, budget: number): Promise<void> {
    const leadMinutes: number = Math.max(1, Math.min(10080, Math.round(settings.reminderLeadMinutes || 60)));
    const leadMs: number = leadMinutes * 60000;
    const now: number = Date.now();
    const eligible: TaskItem[] = filterTasks(tasks, 'all', '', 'all', now, settings);
    const pending: TaskItem[] = pendingSorted(eligible).filter((t: TaskItem) => !t.done && t.progress < 100);
    // Exams are reminders for the start of the sitting, not its end time.
    const reminderTime = (task: TaskItem): number => {
      if (task.type === '考试' && task.startAt.length > 0) {
        const examStart: number = taskReminderMoment(task.startAt, true);
        if (Number.isFinite(examStart)) {
          return examStart;
        }
      }
      return parseDueMs(task.dueAt);
    };
    pending.sort((left: TaskItem, right: TaskItem): number => {
      const diff: number = reminderTime(left) - reminderTime(right);
      return diff !== 0 ? diff : left.id.localeCompare(right.id);
    });
    const maxAlarms: number = Math.min(budget, 16);
    let scheduled: number = 0;
    for (const task of pending) {
      if (scheduled >= maxAlarms) {
        break;
      }
      const due: number = reminderTime(task);
      if (!Number.isFinite(due) || due <= now) {
        continue;
      }
      const trigger: number = due - leadMs;
      // Align with Android ReminderScheduler / DeadlinePlan: skip tasks already inside lead window (no stale/duplicate alarm spam)
      if (trigger <= now + 15000) {
        continue;
      }
      const seconds: number = Math.floor((trigger - now) / 1000);
      if (seconds < 15) {
        continue;
      }
      const safeTitle: string = task.title.length > 80 ? task.title.substring(0, 80) : task.title;
      const typePrefix: string = task.type.length > 0 ? `[${task.type}] ` : '';
      const coursePrefix: string = task.course.length > 0 ? `${task.course} · ` : '';
      const actionWord: string = task.type === '考试' ? '开始' : '截止';
      const request: reminderAgentManager.ReminderRequestTimer = {
        reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_TIMER,
        triggerTimeInSeconds: seconds,
        title: `${typePrefix}${safeTitle}`,
        content: `${coursePrefix}将在约 ${leadMinutes} 分钟后${actionWord}`,
        expiredContent: '该学习任务的提醒已过期。',
        notificationId: this.nextNotificationId(),
        wantAgent: this.buildWantAgent()
      };
      const published: boolean = await this.publish(request);
      if (published) {
        scheduled += 1;
      } else {
        // 发布失败（含重试后仍超限）时停止后续发布，避免连续失败刷屏。
        break;
      }
    }
  }

  /**
   * 重排全部本机提醒。返回通知权限是否可用。
   * allowPrompt 仅在首次/主动场景为 true；任务变化触发的重排不会反复弹授权框。
   */
  async reschedule(tasks: TaskItem[], settings: AppSettings, allowPrompt: boolean = false): Promise<boolean> {
    return this.enqueue<boolean>(async (): Promise<boolean> => {
      try {
        await reminderAgentManager.cancelAllReminders();
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'cancel all reminders failed: %{public}s', JSON.stringify(error));
      }
      // Align with Android ReminderScheduler: NEVER register system reminders before privacy consent
      if (settings.privacyAcceptedVersion.trim().length === 0) {
        return false;
      }
      const wantsDaily: boolean = settings.dailyReminderEnabled;
      const wantsDeadline: boolean = settings.deadlineReminderEnabled;
      if (!wantsDaily && !wantsDeadline) {
        return await this.isEnabled();
      }
      const enabled: boolean = await this.ensurePermission(allowPrompt);
      if (!enabled) {
        return false;
      }
      // 系统单应用提醒上限为 30 条（每日提醒占 1 条），对齐 Android 最多保留最近 16 条截止前提醒。
      let budget: number = 16;
      if (wantsDaily) {
        const dailyOk: boolean = await this.scheduleDaily(tasks, settings);
        if (!dailyOk) {
          return true;
        }
      }
      if (wantsDeadline) {
        await this.scheduleDeadlines(tasks, settings, budget);
      }
      return true;
    });
  }
}
