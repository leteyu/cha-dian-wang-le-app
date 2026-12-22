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

  private async scheduleDaily(settings: AppSettings): Promise<boolean> {
    const minutes: number = timeStringToMinutes(settings.dailyReminderTime);
    const request: reminderAgentManager.ReminderRequestAlarm = {
      reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM,
      hour: Math.floor(minutes / 60),
      minute: minutes % 60,
      daysOfWeek: [1, 2, 3, 4, 5, 6, 7],
      title: '差点忘了：检查今天的学习任务',
      content: '花几分钟看看未完成事项，别错过截止时间。',
      notificationId: DAILY_NOTIFICATION_ID
    };
    return await this.publish(request);
  }

  private async scheduleDeadlines(tasks: TaskItem[], settings: AppSettings, budget: number): Promise<void> {
    const leadMs: number = Math.max(1, settings.reminderLeadMinutes) * 60000;
    const eligible: TaskItem[] = filterTasks(tasks, 'all', '', 'all', Date.now(), settings);
    const pending: TaskItem[] = pendingSorted(eligible);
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
    pending.sort((left: TaskItem, right: TaskItem): number => reminderTime(left) - reminderTime(right));
    let scheduled: number = 0;
    for (const task of pending) {
      if (scheduled >= budget) {
        break;
      }
      const due: number = reminderTime(task);
      if (!Number.isFinite(due)) {
        continue;
      }
      let trigger: number = due - leadMs;
      if (trigger - Date.now() < 5000) {
        // 提前量已过：回退为在任务时刻本身提醒（仍需在未来），避免任务永远无提醒。
        trigger = due;
      }
      const seconds: number = Math.floor((trigger - Date.now()) / 1000);
      if (seconds < 5) {
        continue;
      }
      const safeTitle: string = task.title.length > 80 ? task.title.substring(0, 80) : task.title;
      const request: reminderAgentManager.ReminderRequestTimer = {
        reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_TIMER,
        triggerTimeInSeconds: seconds,
        title: `差点忘了：${safeTitle}`,
        content: task.type === '考试' ? `${safeTitle} 即将开始，请提前做好准备。` : `${safeTitle} 即将截止，请及时完成。`,
        expiredContent: '该学习任务的提醒已过期。',
        notificationId: this.nextNotificationId()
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
      const wantsDaily: boolean = settings.dailyReminderEnabled;
      const wantsDeadline: boolean = settings.deadlineReminderEnabled;
      if (!wantsDaily && !wantsDeadline) {
        return await this.isEnabled();
      }
      const enabled: boolean = await this.ensurePermission(allowPrompt);
      if (!enabled) {
        return false;
      }
      // 系统单应用提醒上限为 30 条（每日提醒占 1 条），先预留再分配截止提醒预算。
      let budget: number = 29;
      if (wantsDaily) {
        const dailyOk: boolean = await this.scheduleDaily(settings);
        if (!dailyOk) {
          // 每日提醒都发布失败，说明配额未释放或已被占满，截止提醒不再尝试。
          return true;
        }
        budget = 29;
      }
      if (wantsDeadline) {
        await this.scheduleDeadlines(tasks, settings, budget);
      }
      return true;
    });
  }
}
