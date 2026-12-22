import { abilityAccessCtrl, common, PermissionRequestResult } from '@kit.AbilityKit';
import { calendarManager } from '@kit.CalendarKit';
import { TaskItem } from '../model/AppModels';

const CALENDAR_NAME: string = 'com.chadianwang.reminder.exams';
const CALENDAR_DISPLAY_NAME: string = '差点忘了 · 考试安排';

export interface CalendarExportResult {
  exportedKeys: string[];
  exportedCount: number;
  skippedCount: number;
}

export function calendarTaskKey(task: TaskItem): string {
  return `${task.id}|${task.startAt}|${task.dueAt}`;
}

function normalizedTime(value: string): number {
  if (value.length === 0) {
    return Number.NaN;
  }
  const dateOnly: RegExpMatchArray | null = value.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  let parsed: number = Number.NaN;
  if (dateOnly !== null) {
    parsed = new Date(Number(dateOnly[1]), Number(dateOnly[2]) - 1, Number(dateOnly[3])).getTime();
  } else {
    parsed = Date.parse(value);
  }
  if (!Number.isFinite(parsed)) {
    return Number.NaN;
  }
  return Math.floor(parsed / 60000) * 60000;
}

function buildEvent(task: TaskItem, reminderMinutes: number): calendarManager.Event | undefined {
  const start: number = normalizedTime(task.startAt);
  if (!Number.isFinite(start)) {
    return undefined;
  }
  let end: number = normalizedTime(task.dueAt);
  const startIsDateOnly: boolean = /^\d{4}-\d{2}-\d{2}$/.test(task.startAt);
  if (startIsDateOnly && (!Number.isFinite(end) || end <= start)) {
    end = start + 24 * 60 * 60 * 1000;
  } else if (!Number.isFinite(end) || end <= start) {
    end = start + 60 * 60 * 1000;
  }
  const descriptionParts: string[] = [];
  if (task.course.length > 0) {
    descriptionParts.push(`课程：${task.course}`);
  }
  if (task.semester.length > 0) {
    descriptionParts.push(`学期：${task.semester}`);
  }
  if (task.note.length > 0) {
    descriptionParts.push(task.note);
  }
  descriptionParts.push(`来源：差点忘了 / 学习通`);
  descriptionParts.push(`任务标识：${task.id}`);
  if (task.webUrl.length > 0 || task.sourceUrl.length > 0) {
    descriptionParts.push(`链接：${task.webUrl.length > 0 ? task.webUrl : task.sourceUrl}`);
  }
  const event: calendarManager.Event = {
    type: calendarManager.EventType.NORMAL,
    title: task.title.length > 0 ? task.title : '学习通考试',
    startTime: start,
    endTime: end,
    isAllDay: startIsDateOnly,
    description: descriptionParts.join('\n'),
    reminderTime: reminderMinutes > 0 ? [reminderMinutes] : []
  };
  return event;
}

/** Native CalendarKit export. Uses a dedicated local calendar and only WRITE_CALENDAR permission. */
export class CalendarService {
  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  private async ensurePermission(): Promise<void> {
    const manager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
    let result: PermissionRequestResult;
    try {
      // READ_CALENDAR 用于在日历已存在时复用，避免重复创建考试日历。
      result = await manager.requestPermissionsFromUser(
        this.context, ['ohos.permission.WRITE_CALENDAR', 'ohos.permission.READ_CALENDAR']);
    } catch (error) {
      const detail: string = error instanceof Error ? error.message : '系统权限服务暂不可用';
      throw new Error(`申请系统日历权限失败：${detail}`);
    }
    const granted: boolean = result.authResults.length > 0 &&
      result.authResults.every((status: number) => status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED);
    if (!granted) {
      throw new Error('未获得系统日历写入权限，无法添加考试日程');
    }
  }

  async exportExams(tasks: TaskItem[], alreadyExported: string[], reminderMinutes: number): Promise<CalendarExportResult> {
    const exported: string[] = [];
    const events: calendarManager.Event[] = [];
    let skipped: number = 0;
    const seen: string[] = alreadyExported.slice();
    for (const task of tasks) {
      if (task.type !== '考试') {
        skipped += 1;
        continue;
      }
      const key: string = calendarTaskKey(task);
      if (seen.indexOf(key) >= 0) {
        skipped += 1;
        continue;
      }
      const event: calendarManager.Event | undefined = buildEvent(task, reminderMinutes);
      if (event === undefined) {
        skipped += 1;
        continue;
      }
      events.push(event);
      exported.push(key);
      seen.push(key);
    }
    if (events.length === 0) {
      return { exportedKeys: [], exportedCount: 0, skippedCount: skipped };
    }
    await this.ensurePermission();
    try {
      const manager: calendarManager.CalendarManager = calendarManager.getCalendarManager(this.context);
      const account: calendarManager.CalendarAccount = {
        name: CALENDAR_NAME,
        type: calendarManager.CalendarType.LOCAL,
        displayName: CALENDAR_DISPLAY_NAME
      };
      let calendar: calendarManager.Calendar;
      try {
        calendar = await manager.createCalendar(account);
      } catch (createError) {
        // 同名日历已存在时（部分系统版本会报错），改为获取已有日历继续写入。
        try {
          calendar = await manager.getCalendar(account);
        } catch (getError) {
          const detail: string = createError instanceof Error ? createError.message : '日历不可用';
          throw new Error(detail);
        }
      }
      const config: calendarManager.CalendarConfig = {
        enableReminder: true,
        color: '#6F63E9'
      };
      await calendar.setConfig(config);
      await calendar.addEvents(events);
    } catch (error) {
      const detail: string = error instanceof Error ? error.message : '系统日历服务返回未知错误';
      throw new Error(`写入系统日历失败：${detail}`);
    }
    return {
      exportedKeys: exported,
      exportedCount: exported.length,
      skippedCount: skipped
    };
  }
}
