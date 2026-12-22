export function pad2(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

export function todayKey(date: Date = new Date()): string {
  return `${date.getFullYear()}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())}`;
}

export function startOfDayMs(ms: number): number {
  const d: Date = new Date(ms);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate(), 0, 0, 0, 0).getTime();
}

export function greetingFor(date: Date): string {
  const hour: number = date.getHours();
  if (hour < 6) {
    return '夜深了，早点休息';
  }
  if (hour < 12) {
    return '早上好，从容开启今天';
  }
  if (hour < 18) {
    return '下午好，稳步推进计划';
  }
  return '晚上好，轻松收尾今天';
}

export function monthDayLabel(date: Date): string {
  return `${date.getMonth() + 1}月${date.getDate()}日`;
}

export function weekdayLabel(date: Date): string {
  const names: string[] = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六'];
  return names[date.getDay()];
}

export function shortWeekdayLabel(date: Date): string {
  const names: string[] = ['日', '一', '二', '三', '四', '五', '六'];
  return names[date.getDay()];
}

export function formatClock(ms: number): string {
  const d: Date = new Date(ms);
  return `${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}

export function formatDateOnly(ms: number): string {
  const d: Date = new Date(ms);
  const now: Date = new Date();
  if (d.getFullYear() === now.getFullYear()) {
    return monthDayLabel(d);
  }
  return `${d.getFullYear()}年${monthDayLabel(d)}`;
}

export function formatFullDateTime(ms: number): string {
  const d: Date = new Date(ms);
  return `${d.getFullYear()}年${monthDayLabel(d)} ${formatClock(ms)}`;
}

export function formatDateTime(ms: number): string {
  const d: Date = new Date(ms);
  return `${monthDayLabel(d)} ${formatClock(ms)}`;
}

export function parseDueMs(dueAt: string): number {
  if (!dueAt) {
    return NaN;
  }
  const ms: number = Date.parse(dueAt);
  return Number.isFinite(ms) ? ms : NaN;
}

export function formatDueLabel(dueAt: string, nowMs: number): string {
  const due: number = parseDueMs(dueAt);
  if (!Number.isFinite(due)) {
    return '';
  }
  const dueDate: Date = new Date(due);
  const nowDate: Date = new Date(nowMs);
  const dayDiff: number = Math.round((startOfDayMs(due) - startOfDayMs(nowMs)) / 86400000);
  let dayLabel: string = '';
  if (dayDiff === 0) {
    dayLabel = '今天';
  } else if (dayDiff === 1) {
    dayLabel = '明天';
  } else if (dayDiff === 2) {
    dayLabel = '后天';
  } else if (dayDiff === -1) {
    dayLabel = '昨天';
  } else if (dueDate.getFullYear() === nowDate.getFullYear()) {
    dayLabel = monthDayLabel(dueDate);
  } else {
    dayLabel = `${dueDate.getFullYear()}年${monthDayLabel(dueDate)}`;
  }
  return `${dayLabel} ${formatClock(due)}`;
}

/** Concise human-friendly countdown string, e.g. "剩 3 小时", "已逾期 2 天". */
export function formatCountdown(targetMs: number, nowMs: number): string {
  if (!Number.isFinite(targetMs)) {
    return '';
  }
  const diffMs: number = targetMs - nowMs;
  if (diffMs < 0) {
    const overdueMin: number = Math.max(1, Math.floor(-diffMs / 60000));
    if (overdueMin < 60) {
      return `已逾期 ${overdueMin} 分钟`;
    }
    const overdueHours: number = Math.floor(overdueMin / 60);
    if (overdueHours < 24) {
      return `已逾期 ${overdueHours} 小时`;
    }
    const overdueDays: number = Math.floor(overdueHours / 24);
    return `已逾期 ${overdueDays} 天`;
  }
  const remainMin: number = Math.max(1, Math.ceil(diffMs / 60000));
  if (remainMin < 60) {
    return `剩 ${remainMin} 分钟`;
  }
  const remainHours: number = Math.floor(remainMin / 60);
  if (remainHours < 24) {
    return `剩 ${remainHours} 小时`;
  }
  const remainDays: number = Math.ceil((startOfDayMs(targetMs) - startOfDayMs(nowMs)) / 86400000);
  if (remainDays === 1) {
    return '明天截止';
  }
  return `剩 ${remainDays} 天`;
}

/** Build an ISO timestamp N days from today at HH:MM local time. */
export function buildPresetDueIso(daysFromToday: number, hour: number, minute: number, nowMs: number): string {
  const base: Date = new Date(nowMs);
  const target: Date = new Date(base.getFullYear(), base.getMonth(), base.getDate() + daysFromToday, hour, minute, 0, 0);
  return target.toISOString();
}

/** Shift an existing ISO deadline forward by N days, or schedule for N days from today at 23:59 if unset. */
export function deferIsoByDays(dueAt: string, days: number, nowMs: number): string {
  const current: number = parseDueMs(dueAt);
  if (Number.isFinite(current)) {
    const baseMs: number = current < nowMs ? nowMs : current;
    const baseDate: Date = new Date(baseMs);
    const shifted: Date = new Date(
      baseDate.getFullYear(),
      baseDate.getMonth(),
      baseDate.getDate() + days,
      baseDate.getHours(),
      baseDate.getMinutes(),
      0,
      0
    );
    return shifted.toISOString();
  }
  return buildPresetDueIso(days, 23, 59, nowMs);
}

export function timeStringToMinutes(value: string): number {
  const parts: string[] = value.split(':');
  if (parts.length !== 2) {
    return 20 * 60;
  }
  const hour: number = Number(parts[0]);
  const minute: number = Number(parts[1]);
  if (!Number.isFinite(hour) || !Number.isFinite(minute)) {
    return 20 * 60;
  }
  return Math.min(23, Math.max(0, Math.floor(hour))) * 60 + Math.min(59, Math.max(0, Math.floor(minute)));
}

export function timeStringToDate(value: string): Date {
  const minutes: number = timeStringToMinutes(value);
  const d: Date = new Date();
  d.setHours(Math.floor(minutes / 60), minutes % 60, 0, 0);
  return d;
}

export function timeStringLabel(value: string): string {
  const minutes: number = timeStringToMinutes(value);
  return `${pad2(Math.floor(minutes / 60))}:${pad2(minutes % 60)}`;
}
