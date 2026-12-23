import {
  ChaoxingNoticeItem,
  ChaoxingRestRecord,
  cloneNotices,
  cloneRestMap,
  emptyRestRecord
} from '../common/ChaoxingParse';

export { ChaoxingNoticeItem, ChaoxingRestRecord };

export interface TaskItem {
  id: string;
  title: string;
  course: string;
  type: string;
  semester: string;
  courseKey: string;
  dueAt: string;
  startAt: string;
  publishedAt: string;
  progress: number;
  done: boolean;
  note: string;
  source: string;
  sourceKind: string;
  sourceId: string;
  sourceStatus: string;
  sourceUrl: string;
  webUrl: string;
  appLink: string;
  manualOverride: boolean;
  pinned?: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface AppSettings {
  dailyReminderEnabled: boolean;
  dailyReminderTime: string;
  deadlineReminderEnabled: boolean;
  reminderLeadMinutes: number;
  dateRangeEnabled: boolean;
  dateStart: string;
  dateEnd: string;
  showChaoxingHomework: boolean;
  showChaoxingExam: boolean;
  showChaoxingChapter: boolean;
  showChaoxingQuiz: boolean;
  showChaoxingTopic: boolean;
  showChaoxingSign: boolean;
  showChaoxingNotice: boolean;
  lastSyncAt: string;
  lastSyncSummary: string;
  ignoredTaskIds: string[];
  autoSyncEnabled: boolean;
  syncIntervalMinutes: number;
  notifyNewTasksEnabled: boolean;
  notifyNewExamsEnabled: boolean;
  rememberLoginForAutoSync: boolean;
  calendarReminderMinutes: number;
  calendarExportedTaskKeys: string[];
  themeMode: string;
  groupByUrgency: boolean;
  privacyAcceptedVersion: string;
}

export interface DailyLog {
  date: string;
  total: number;
  done: number;
  unfinished: number;
  progress: number;
}

export interface AppState {
  version: number;
  tasks: TaskItem[];
  settings: AppSettings;
  dailyLogs: Record<string, DailyLog>;
  updatedAt: string;
  exportedAt?: string;
  chaoxingRest: Record<string, ChaoxingRestRecord>;
  chaoxingNotices: ChaoxingNoticeItem[];
  chaoxingMailSeen: string[];
}

export interface TaskStats {
  total: number;
  todo: number;
  done: number;
  overdue: number;
  soon: number;
  today: number;
  rate: number;
  progress: number;
}

export const APP_VERSION: string = '3.4.4';
export const APP_STATE_VERSION: number = 7;
export const TASK_TYPES: string[] = ['作业', '考试', '章节学习', '测验', '讨论', '签到', '通知', '其他'];
export const LEAD_OPTIONS: number[] = [15, 30, 60, 120, 180];

function safeText(value: string, fallback: string): string {
  if (value === undefined || value === null) {
    return fallback;
  }
  const text: string = String(value).trim();
  return text.length > 0 ? text : fallback;
}

function safeRawText(value: string, fallback: string): string {
  if (value === undefined || value === null) {
    return fallback;
  }
  return String(value).trim();
}

function safeNumber(value: number, fallback: number): number {
  const num: number = Number(value);
  return Number.isFinite(num) ? num : fallback;
}

function safeBool(value: boolean | undefined, fallback: boolean): boolean {
  return typeof value === 'boolean' ? value : fallback;
}

function safeThemeMode(value: string): string {
  if (value === 'light' || value === 'dark' || value === 'system') {
    return value;
  }
  return 'system';
}

export function emptyTask(): TaskItem {
  return {
    id: '',
    title: '',
    course: '',
    type: '作业',
    semester: '',
    courseKey: '',
    dueAt: '',
    startAt: '',
    publishedAt: '',
    progress: 0,
    done: false,
    note: '',
    source: 'manual',
    sourceKind: '',
    sourceId: '',
    sourceStatus: '',
    sourceUrl: '',
    webUrl: '',
    appLink: '',
    manualOverride: false,
    pinned: false,
    createdAt: '',
    updatedAt: ''
  };
}

export function newTaskId(): string {
  return `${Date.now().toString(36)}-${Math.floor(Math.random() * 1679616).toString(36)}`;
}

export function defaultSettings(): AppSettings {
  return {
    dailyReminderEnabled: true,
    dailyReminderTime: '20:00',
    deadlineReminderEnabled: true,
    reminderLeadMinutes: 60,
    dateRangeEnabled: false,
    dateStart: '',
    dateEnd: '',
    showChaoxingHomework: true,
    showChaoxingExam: true,
    showChaoxingChapter: true,
    showChaoxingQuiz: true,
    showChaoxingTopic: true,
    showChaoxingSign: true,
    showChaoxingNotice: true,
    lastSyncAt: '',
    lastSyncSummary: '',
    ignoredTaskIds: [],
    autoSyncEnabled: true,
    syncIntervalMinutes: 60,
    notifyNewTasksEnabled: true,
    notifyNewExamsEnabled: true,
    rememberLoginForAutoSync: false,
    calendarReminderMinutes: 60,
    calendarExportedTaskKeys: [],
    themeMode: 'system',
    groupByUrgency: false,
    privacyAcceptedVersion: ''
  };
}

export function defaultState(): AppState {
  return {
    version: APP_STATE_VERSION,
    tasks: [],
    settings: defaultSettings(),
    dailyLogs: {},
    updatedAt: new Date().toISOString(),
    chaoxingRest: {},
    chaoxingNotices: [],
    chaoxingMailSeen: []
  };
}

export function cloneTask(task: TaskItem): TaskItem {
  return {
    id: task.id,
    title: task.title,
    course: task.course,
    type: task.type,
    semester: task.semester,
    courseKey: task.courseKey,
    dueAt: task.dueAt,
    startAt: task.startAt,
    publishedAt: task.publishedAt,
    progress: task.progress,
    done: task.done,
    note: task.note,
    source: task.source,
    sourceKind: task.sourceKind,
    sourceId: task.sourceId,
    sourceStatus: task.sourceStatus,
    sourceUrl: task.sourceUrl,
    webUrl: task.webUrl,
    appLink: task.appLink,
    manualOverride: task.manualOverride,
    pinned: task.pinned === true,
    createdAt: task.createdAt,
    updatedAt: task.updatedAt
  };
}

export function cloneSettings(settings: AppSettings): AppSettings {
  return {
    dailyReminderEnabled: settings.dailyReminderEnabled,
    dailyReminderTime: settings.dailyReminderTime,
    deadlineReminderEnabled: settings.deadlineReminderEnabled,
    reminderLeadMinutes: settings.reminderLeadMinutes,
    dateRangeEnabled: settings.dateRangeEnabled,
    dateStart: settings.dateStart,
    dateEnd: settings.dateEnd,
    showChaoxingHomework: settings.showChaoxingHomework,
    showChaoxingExam: settings.showChaoxingExam,
    showChaoxingChapter: settings.showChaoxingChapter,
    showChaoxingQuiz: settings.showChaoxingQuiz,
    showChaoxingTopic: settings.showChaoxingTopic,
    showChaoxingSign: settings.showChaoxingSign,
    showChaoxingNotice: settings.showChaoxingNotice,
    lastSyncAt: settings.lastSyncAt,
    lastSyncSummary: settings.lastSyncSummary,
    ignoredTaskIds: settings.ignoredTaskIds.slice(),
    autoSyncEnabled: settings.autoSyncEnabled,
    syncIntervalMinutes: settings.syncIntervalMinutes,
    notifyNewTasksEnabled: settings.notifyNewTasksEnabled,
    notifyNewExamsEnabled: settings.notifyNewExamsEnabled,
    rememberLoginForAutoSync: settings.rememberLoginForAutoSync,
    calendarReminderMinutes: settings.calendarReminderMinutes,
    calendarExportedTaskKeys: settings.calendarExportedTaskKeys.slice(),
    themeMode: settings.themeMode,
    groupByUrgency: settings.groupByUrgency,
    privacyAcceptedVersion: settings.privacyAcceptedVersion
  };
}

export function normalizeTask(raw: TaskItem): TaskItem {
  const nowIso: string = new Date().toISOString();
  let progress: number = Math.min(100, Math.max(0, Math.round(safeNumber(raw.progress, 0))));
  const done: boolean = safeBool(raw.done, false) || progress >= 100;
  if (done) {
    progress = 100;
  }
  const typeText: string = safeText(raw.type, '作业');
  return {
    id: safeText(raw.id, newTaskId()),
    title: safeText(raw.title, '未命名任务'),
    course: safeRawText(raw.course, ''),
    type: TASK_TYPES.includes(typeText) ? typeText : '其他',
    semester: safeRawText(raw.semester, ''),
    courseKey: safeRawText(raw.courseKey, ''),
    dueAt: safeRawText(raw.dueAt, ''),
    startAt: safeRawText(raw.startAt, ''),
    publishedAt: safeRawText(raw.publishedAt, ''),
    progress: progress,
    done: done,
    note: safeRawText(raw.note, ''),
    source: safeRawText(raw.source, 'manual') === 'chaoxing' ? 'chaoxing' : 'manual',
    sourceKind: safeRawText(raw.sourceKind, ''),
    sourceId: safeRawText(raw.sourceId, ''),
    sourceStatus: safeRawText(raw.sourceStatus, ''),
    sourceUrl: safeRawText(raw.sourceUrl, ''),
    webUrl: safeRawText(raw.webUrl, ''),
    appLink: safeRawText(raw.appLink, ''),
    manualOverride: safeBool(raw.manualOverride, false),
    pinned: safeBool(raw.pinned, false),
    createdAt: safeText(raw.createdAt, nowIso),
    updatedAt: safeText(raw.updatedAt, nowIso)
  };
}

export function normalizeSettings(raw: AppSettings | undefined): AppSettings {
  const base: AppSettings = defaultSettings();
  if (raw === undefined || raw === null) {
    return base;
  }
  const timeText: string = safeText(raw.dailyReminderTime, base.dailyReminderTime);
  const validTime: boolean = /^\d{1,2}:\d{2}$/.test(timeText);
  const rawLead: number = Math.round(safeNumber(raw.reminderLeadMinutes, base.reminderLeadMinutes));
  const lead: number = Math.min(10080, Math.max(1, rawLead));
  const rawStart: string = safeRawText(raw.dateStart, '');
  const rawEnd: string = safeRawText(raw.dateEnd, '');
  const validDatePattern: RegExp = /^\d{4}-\d{2}-\d{2}$/;
  return {
    dailyReminderEnabled: safeBool(raw.dailyReminderEnabled, base.dailyReminderEnabled),
    dailyReminderTime: validTime ? timeText : base.dailyReminderTime,
    deadlineReminderEnabled: safeBool(raw.deadlineReminderEnabled, base.deadlineReminderEnabled),
    reminderLeadMinutes: lead,
    dateRangeEnabled: safeBool(raw.dateRangeEnabled, base.dateRangeEnabled),
    dateStart: validDatePattern.test(rawStart) ? rawStart : '',
    dateEnd: validDatePattern.test(rawEnd) ? rawEnd : '',
    showChaoxingHomework: safeBool(raw.showChaoxingHomework, base.showChaoxingHomework),
    showChaoxingExam: safeBool(raw.showChaoxingExam, base.showChaoxingExam),
    showChaoxingChapter: safeBool(raw.showChaoxingChapter, base.showChaoxingChapter),
    showChaoxingQuiz: safeBool(raw.showChaoxingQuiz, base.showChaoxingQuiz),
    showChaoxingTopic: safeBool(raw.showChaoxingTopic, base.showChaoxingTopic),
    showChaoxingSign: safeBool(raw.showChaoxingSign, base.showChaoxingSign),
    showChaoxingNotice: safeBool(raw.showChaoxingNotice, base.showChaoxingNotice),
    lastSyncAt: safeRawText(raw.lastSyncAt, ''),
    lastSyncSummary: safeRawText(raw.lastSyncSummary, ''),
    ignoredTaskIds: Array.isArray(raw.ignoredTaskIds) ? raw.ignoredTaskIds.filter((item: string) => typeof item === 'string').slice(0, 5000) : [],
    autoSyncEnabled: safeBool(raw.autoSyncEnabled, base.autoSyncEnabled),
    syncIntervalMinutes: Math.min(1440, Math.max(30, Math.round(safeNumber(raw.syncIntervalMinutes, base.syncIntervalMinutes)))),
    notifyNewTasksEnabled: safeBool(raw.notifyNewTasksEnabled, base.notifyNewTasksEnabled),
    notifyNewExamsEnabled: safeBool(raw.notifyNewExamsEnabled, base.notifyNewExamsEnabled),
    rememberLoginForAutoSync: safeBool(raw.rememberLoginForAutoSync, base.rememberLoginForAutoSync),
    calendarReminderMinutes: Math.min(10080, Math.max(0, Math.round(safeNumber(raw.calendarReminderMinutes, base.calendarReminderMinutes)))),
    calendarExportedTaskKeys: Array.isArray(raw.calendarExportedTaskKeys) ? raw.calendarExportedTaskKeys.filter((item: string) => typeof item === 'string').slice(0, 5000) : [],
    themeMode: safeThemeMode(safeRawText(raw.themeMode, 'system')),
    groupByUrgency: safeBool(raw.groupByUrgency, base.groupByUrgency),
    privacyAcceptedVersion: safeRawText(raw.privacyAcceptedVersion, '')
  };
}

export function normalizeState(raw: AppState): AppState {
  const fallback: AppState = defaultState();
  if (raw === undefined || raw === null) {
    return fallback;
  }
  const tasks: TaskItem[] = [];
  if (Array.isArray(raw.tasks)) {
    for (const item of raw.tasks) {
      tasks.push(normalizeTask(item));
    }
  }
  const logs: Record<string, DailyLog> = {};
  if (raw.dailyLogs !== undefined && raw.dailyLogs !== null) {
    const keys: string[] = Object.keys(raw.dailyLogs);
    for (const key of keys) {
      const entry: DailyLog = raw.dailyLogs[key];
      if (entry !== undefined && entry !== null) {
        logs[key] = {
          date: safeText(entry.date, key),
          total: Math.max(0, Math.round(safeNumber(entry.total, 0))),
          done: Math.max(0, Math.round(safeNumber(entry.done, 0))),
          unfinished: Math.max(0, Math.round(safeNumber(entry.unfinished, 0))),
          progress: Math.min(100, Math.max(0, Math.round(safeNumber(entry.progress, 0))))
        };
      }
    }
  }
  const seen: string[] = [];
  if (Array.isArray(raw.chaoxingMailSeen)) {
    for (const key of raw.chaoxingMailSeen) {
      if (typeof key === 'string' && key.length > 0 && seen.indexOf(key) < 0) {
        seen.push(key);
      }
      if (seen.length >= 300) {
        break;
      }
    }
  }
  return {
    version: APP_STATE_VERSION,
    tasks: tasks,
    settings: normalizeSettings(raw.settings),
    dailyLogs: logs,
    updatedAt: safeText(raw.updatedAt, new Date().toISOString()),
    chaoxingRest: normalizeRestMap(raw.chaoxingRest),
    chaoxingNotices: cloneNotices(raw.chaoxingNotices).slice(0, 40),
    chaoxingMailSeen: seen
  };
}

function normalizeRestMap(raw: Record<string, ChaoxingRestRecord> | undefined): Record<string, ChaoxingRestRecord> {
  const cloned: Record<string, ChaoxingRestRecord> = cloneRestMap(raw);
  const keys: string[] = Object.keys(cloned);
  const next: Record<string, ChaoxingRestRecord> = {};
  for (const key of keys) {
    if (key.indexOf(':') < 0) {
      continue;
    }
    const item: ChaoxingRestRecord = cloned[key];
    const fallback: ChaoxingRestRecord = emptyRestRecord();
    next[key] = {
      streak: Math.max(0, Math.round(Number.isFinite(item.streak) ? item.streak : fallback.streak)),
      since: Math.max(0, Math.round(Number.isFinite(item.since) ? item.since : fallback.since)),
      resting: item.resting === true,
      lastAt: Math.max(0, Math.round(Number.isFinite(item.lastAt) ? item.lastAt : fallback.lastAt)),
      newest: Math.max(0, Math.round(Number.isFinite(item.newest) ? item.newest : fallback.newest)),
      cold: item.cold === true,
      warm: Math.max(0, Math.round(Number.isFinite(item.warm) ? item.warm : fallback.warm)),
      act: item.act === true
    };
  }
  return next;
}
