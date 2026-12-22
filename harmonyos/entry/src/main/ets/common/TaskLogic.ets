import { AppSettings, DailyLog, TaskItem, TaskStats, cloneTask } from '../model/AppModels';
import { extractScoreLabel, isPlatformDone } from './ChaoxingParse';
import { deferIsoByDays, formatCountdown, parseDueMs, startOfDayMs, todayKey } from './DateUtils';

export function isTaskDone(task: TaskItem): boolean {
  if (task.done || task.progress >= 100) {
    return true;
  }
  if (task.manualOverride || task.source !== 'chaoxing') {
    return false;
  }
  return isPlatformDone(task.sourceKind, task.sourceStatus);
}

/** 平台状态已经表明交过/出分时，把本地完成标记补上，避免卡片继续显示未完成。 */
export function reconcilePlatformDone(tasks: TaskItem[]): TaskItem[] {
  const next: TaskItem[] = [];
  for (const task of tasks) {
    if (task.manualOverride || task.source !== 'chaoxing' || task.done || task.progress >= 100) {
      next.push(task);
      continue;
    }
    if (isPlatformDone(task.sourceKind, task.sourceStatus)) {
      const updated: TaskItem = cloneTask(task);
      updated.done = true;
      updated.progress = 100;
      next.push(updated);
      continue;
    }
    const mailLike: boolean = task.note.indexOf('课程名称') >= 0 || task.note.indexOf('试卷名称') >= 0 ||
      task.note.indexOf('考试名称') >= 0 || task.course === '消息';
    if (mailLike && (task.sourceStatus === '未完成' || task.sourceStatus === '已读' || task.sourceStatus === '未读')) {
      const pending: TaskItem = cloneTask(task);
      pending.sourceStatus = '待核对';
      next.push(pending);
      continue;
    }
    next.push(task);
  }
  return next;
}

export function taskScoreText(task: TaskItem): string {
  const fromStatus: string = extractScoreLabel(task.sourceStatus);
  if (fromStatus.length > 0) {
    return fromStatus;
  }
  return extractScoreLabel(task.note);
}

function noteField(note: string, labels: string[]): string {
  for (const label of labels) {
    const at: number = note.indexOf(label);
    if (at < 0) {
      continue;
    }
    let rest: string = note.substring(at + label.length).replace(/^[\s:：]+/, '');
    const stops: string[] = ['课程名称', '作业名称', '试卷名称', '考试名称', '开始时间', '结束时间',
      '截止时间', '考试时间', '答题时长', '考试时长', '提示', '\n'];
    let cut: number = rest.length;
    for (const stop of stops) {
      const pos: number = rest.indexOf(stop);
      if (pos > 0 && pos < cut) {
        cut = pos;
      }
    }
    rest = rest.substring(0, cut).replace(/^\s+|\s+$/g, '');
    if (rest.length > 0) {
      return rest;
    }
  }
  return '';
}

/** 列表和卡包共用的补充说明：作业名、起止、时长、通知摘要。 */
export function taskFactText(task: TaskItem): string {
  const parts: string[] = [];
  const workName: string = noteField(task.note, ['作业名称', '试卷名称', '考试名称']);
  if (workName.length > 0 && task.title.indexOf(workName) < 0) {
    parts.push(workName);
  }
  const startText: string = noteField(task.note, ['开始时间']);
  const endText: string = noteField(task.note, ['结束时间', '截止时间']);
  const examPeriod: string = noteField(task.note, ['考试时间']);
  if (examPeriod.length > 0) {
    parts.push('考试 ' + examPeriod);
  } else {
    if (startText.length > 0) {
      parts.push('开始 ' + startText);
    }
    if (endText.length > 0) {
      parts.push('结束 ' + endText);
    }
  }
  const duration: string = noteField(task.note, ['答题时长', '考试时长']);
  if (duration.length > 0) {
    parts.push(duration);
  }
  if (parts.length === 0 && task.note.length > 0 && task.note.indexOf('学习通状态') < 0 &&
    task.note.indexOf('来自学习通收件箱') < 0) {
    const compact: string = task.note.replace(/\s+/g, ' ').trim();
    parts.push(compact.length > 72 ? compact.substring(0, 72) + '…' : compact);
  }
  return parts.join(' · ');
}

export function isTaskPinned(task: TaskItem): boolean {
  return task.pinned === true;
}

/** 按任务 ID 幂等新增或替换，避免重复回调生成重复项目。 */
export function upsertTask(tasks: TaskItem[], task: TaskItem): TaskItem[] {
  const result: TaskItem[] = [];
  let inserted: boolean = false;
  for (const item of tasks) {
    if (item.id === task.id) {
      if (!inserted) {
        result.push(task);
        inserted = true;
      }
    } else {
      result.push(item);
    }
  }
  if (!inserted) {
    result.push(task);
  }
  return result;
}

export function normalizeCourseIdentity(value: string): string {
  const parts: string[] = value.split(':').filter((part: string) => part.length > 0);
  if (parts.length >= 3) {
    return `${parts[parts.length - 2]}:${parts[parts.length - 1]}`;
  }
  return parts.join(':');
}

export function ignoredKeysForTask(task: TaskItem): string[] {
  const keys: string[] = [task.id];
  const courseIdentity: string = normalizeCourseIdentity(task.courseKey);
  const title: string = task.title.trim().toLowerCase();
  if (task.sourceUrl.trim().length > 0) {
    keys.push(`url:${task.sourceUrl.trim()}`);
  }
  keys.push(`record:${task.sourceKind}:${courseIdentity}:${title}:${task.startAt}:${task.dueAt}`);
  return keys;
}

function isTaskIgnored(task: TaskItem, ignoredIds: string[]): boolean {
  const keys: string[] = ignoredKeysForTask(task);
  return keys.some((key: string) => ignoredIds.indexOf(key) >= 0);
}

function isSpecificTaskUrl(url: string): boolean {
  const lower: string = url.toLowerCase();
  return lower.indexOf('examlist') < 0 && lower.indexOf('exam-list') < 0 && lower.indexOf('/work/list') < 0;
}

function sameImportedRecord(oldTask: TaskItem, incoming: TaskItem): boolean {
  if (oldTask.source !== 'chaoxing') {
    return false;
  }
  if (oldTask.id === incoming.id) {
    return true;
  }
  const oldUrl: string = oldTask.webUrl.length > 0 ? oldTask.webUrl : oldTask.sourceUrl;
  const newUrl: string = incoming.webUrl.length > 0 ? incoming.webUrl : incoming.sourceUrl;
  if (oldUrl.length > 0 && newUrl.length > 0 && oldUrl === newUrl && isSpecificTaskUrl(oldUrl)) {
    return true;
  }
  if (oldTask.sourceKind !== incoming.sourceKind) {
    return false;
  }
  const oldCourse: string = normalizeCourseIdentity(oldTask.courseKey);
  const newCourse: string = normalizeCourseIdentity(incoming.courseKey);
  if (incoming.sourceKind === 'exam') {
    if (oldTask.title.trim() !== incoming.title.trim()) {
      return false;
    }
    if (oldTask.startAt === incoming.startAt || oldTask.dueAt === incoming.dueAt) {
      return true;
    }
    // 时间解析修正（如时区偏移修复）会让新旧时间戳不相等：
    // 同名考试只要任一时间端相差在 10 分钟以内，或恰好相差 8 小时
    // （历史版本把无时区 ISO 串按 UTC 解析产生的记录），仍视为同一场考试，
    // 避免重复建卡并保留用户已有进度。
    const isSameMoment = (a: string, b: string): boolean => {
      const oldMs: number = parseDueMs(a);
      const newMs: number = parseDueMs(b);
      if (!Number.isFinite(oldMs) || !Number.isFinite(newMs)) {
        return false;
      }
      const diff: number = Math.abs(oldMs - newMs);
      return diff <= 600000 || Math.abs(diff - 28800000) <= 300000;
    };
    return isSameMoment(oldTask.startAt, incoming.startAt) || isSameMoment(oldTask.dueAt, incoming.dueAt);
  }
  if (oldCourse.length === 0 || newCourse.length === 0 || oldCourse !== newCourse) {
    return false;
  }
  if (incoming.sourceKind === 'chapter') {
    return true;
  }
  if (oldTask.sourceUrl.length > 0 && incoming.sourceUrl.length > 0) {
    return oldTask.sourceUrl === incoming.sourceUrl;
  }
  return oldTask.title.trim() === incoming.title.trim();
}

export interface TaskMergeResult {
  tasks: TaskItem[];
  newlyAdded: TaskItem[];
}

export function mergeChaoxingTasks(current: TaskItem[], incoming: TaskItem[],
  ignoredIds: string[], complete: boolean, scannedCourseKeys?: string[]): TaskMergeResult {
  const matchedCurrentIndexes: number[] = [];
  const incomingToCurrent: Record<number, number> = {};

  for (let incomingIndex = 0; incomingIndex < incoming.length; incomingIndex += 1) {
    const nextTask: TaskItem = incoming[incomingIndex];
    let matchIndex: number = -1;
    for (let currentIndex = 0; currentIndex < current.length; currentIndex += 1) {
      if (matchedCurrentIndexes.indexOf(currentIndex) >= 0) {
        continue;
      }
      if (sameImportedRecord(current[currentIndex], nextTask)) {
        matchIndex = currentIndex;
        break;
      }
    }
    if (matchIndex >= 0) {
      matchedCurrentIndexes.push(matchIndex);
      incomingToCurrent[incomingIndex] = matchIndex;
    }
  }

  const next: TaskItem[] = [];
  for (let currentIndex = 0; currentIndex < current.length; currentIndex += 1) {
    const oldTask: TaskItem = current[currentIndex];
    const imported: boolean = oldTask.source === 'chaoxing' && !oldTask.manualOverride;
    if (complete && imported && matchedCurrentIndexes.indexOf(currentIndex) < 0) {
      if (scannedCourseKeys !== undefined) {
        const identity: string = normalizeCourseIdentity(oldTask.courseKey);
        const accountExam: boolean = identity.length === 0 &&
          (oldTask.sourceKind === 'exam' || oldTask.type === '考试');
        if (!accountExam && scannedCourseKeys.indexOf(identity) < 0) {
          next.push(oldTask);
          continue;
        }
      }
      continue;
    }
    next.push(oldTask);
  }

  const newlyAdded: TaskItem[] = [];
  for (let incomingIndex = 0; incomingIndex < incoming.length; incomingIndex += 1) {
    const item: TaskItem = incoming[incomingIndex];
    const matchIndex: number = incomingToCurrent[incomingIndex] ?? -1;
    if (matchIndex >= 0) {
      const oldTask: TaskItem = current[matchIndex];
      if (oldTask.manualOverride) {
        // 用户手动改过的任务（进度/标题等）不被同步覆盖，但链接字段属于“来源元数据”：
        // 旧记录没有链接（早期版本同步结果）时，用本次同步拿到的真实任务点地址回填，
        // 否则用户点击“打开任务点”永远只能打开学习通首页。
        const oldUrl: string = oldTask.webUrl.length > 0 ? oldTask.webUrl : oldTask.sourceUrl;
        const newUrl: string = item.webUrl.length > 0 ? item.webUrl : item.sourceUrl;
        if (oldUrl.length === 0 && newUrl.length > 0) {
          const backfilled: TaskItem = {
            id: oldTask.id,
            title: oldTask.title,
            course: oldTask.course,
            type: oldTask.type,
            semester: oldTask.semester,
            courseKey: oldTask.courseKey,
            dueAt: oldTask.dueAt,
            startAt: oldTask.startAt,
            publishedAt: oldTask.publishedAt,
            progress: oldTask.progress,
            done: oldTask.done,
            note: oldTask.note,
            source: oldTask.source,
            sourceKind: oldTask.sourceKind,
            sourceId: oldTask.sourceId,
            sourceStatus: oldTask.sourceStatus,
            sourceUrl: newUrl,
            webUrl: newUrl,
            appLink: oldTask.appLink.length > 0 ? oldTask.appLink : item.appLink,
            manualOverride: true,
            pinned: oldTask.pinned === true,
            createdAt: oldTask.createdAt,
            updatedAt: item.updatedAt
          };
          const backfillPosition: number = next.findIndex((candidate: TaskItem) => candidate.id === oldTask.id);
          if (backfillPosition >= 0) {
            next[backfillPosition] = backfilled;
          }
        }
        continue;
      }
      if (isTaskIgnored(item, ignoredIds)) {
        continue;
      }
      const compatible: TaskItem = {
        id: oldTask.id,
        title: item.title,
        course: item.course,
        type: item.type,
        semester: item.semester,
        courseKey: item.courseKey,
        dueAt: item.dueAt,
        startAt: item.startAt,
        publishedAt: item.publishedAt,
        progress: item.sourceKind === 'chapter' ? item.progress : (item.done ? 100 : 0),
        done: item.done,
        note: item.note,
        source: item.source,
        sourceKind: item.sourceKind,
        sourceId: oldTask.sourceId.length > 0 ? oldTask.sourceId : oldTask.id,
        sourceStatus: item.sourceStatus,
        sourceUrl: item.sourceUrl,
        webUrl: item.webUrl,
        appLink: item.appLink,
        manualOverride: false,
        pinned: oldTask.pinned === true,
        createdAt: oldTask.createdAt,
        updatedAt: item.updatedAt
      };
      const position: number = next.findIndex((candidate: TaskItem) => candidate.id === oldTask.id);
      if (position >= 0) {
        next[position] = compatible;
      }
      continue;
    }
    if (isTaskIgnored(item, ignoredIds)) {
      continue;
    }
    next.push(item);
    newlyAdded.push(item);
  }
  return { tasks: next, newlyAdded: newlyAdded };
}

function parseDateOnlyLocalMs(value: string): number {
  const dateOnly: RegExpMatchArray | null = value.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (dateOnly !== null) {
    return new Date(Number(dateOnly[1]), Number(dateOnly[2]) - 1, Number(dateOnly[3])).getTime();
  }
  return Number.NaN;
}

export function taskSortDeadlineMs(task: TaskItem): number {
  if (task.type === '考试' && task.startAt.length > 0) {
    const dateOnlyMs: number = parseDateOnlyLocalMs(task.startAt);
    if (Number.isFinite(dateOnlyMs)) {
      return dateOnlyMs;
    }
    const startMs: number = parseDueMs(task.startAt);
    if (Number.isFinite(startMs)) {
      return startMs;
    }
  }
  return parseDueMs(task.dueAt);
}

export function isOverdue(task: TaskItem, nowMs: number): boolean {
  if (isTaskDone(task)) {
    return false;
  }
  if (task.type === '考试' && task.startAt.length > 0) {
    const dateOnlyMs: number = parseDateOnlyLocalMs(task.startAt);
    if (Number.isFinite(dateOnlyMs)) {
      return nowMs >= dateOnlyMs + 86400000;
    }
    const endMs: number = parseDueMs(task.dueAt);
    if (Number.isFinite(endMs)) {
      return endMs < nowMs;
    }
    const startMs: number = parseDueMs(task.startAt);
    return Number.isFinite(startMs) && startMs < nowMs;
  }
  const due: number = parseDueMs(task.dueAt);
  return Number.isFinite(due) && due < nowMs;
}

export function isDueSoon(task: TaskItem, nowMs: number): boolean {
  if (isTaskDone(task) || isOverdue(task, nowMs)) {
    return false;
  }
  if (task.type === '考试' && task.startAt.length > 0) {
    const dateOnlyMs: number = parseDateOnlyLocalMs(task.startAt);
    if (Number.isFinite(dateOnlyMs)) {
      return nowMs >= dateOnlyMs - 24 * 3600000 && nowMs < dateOnlyMs + 86400000;
    }
    const startMs: number = parseDueMs(task.startAt);
    const endMs: number = parseDueMs(task.dueAt);
    if (Number.isFinite(startMs)) {
      if (nowMs >= startMs && Number.isFinite(endMs) && nowMs <= endMs) {
        return true;
      }
      return startMs >= nowMs && startMs - nowMs <= 24 * 3600000;
    }
  }
  const due: number = parseDueMs(task.dueAt);
  return Number.isFinite(due) && due >= nowMs && due - nowMs <= 24 * 3600000;
}

export function isDueToday(task: TaskItem, nowMs: number): boolean {
  if (isTaskDone(task)) {
    return false;
  }
  const todayStart: number = startOfDayMs(nowMs);
  const todayEnd: number = todayStart + 86400000;
  if ((task.type === '考试' || task.sourceKind === 'exam') && task.startAt.length > 0) {
    const startMs: number = parseDueMs(task.startAt);
    const endMs: number = parseDueMs(task.dueAt);
    if (Number.isFinite(startMs) && Number.isFinite(endMs)) {
      return nowMs >= startOfDayMs(startMs) && nowMs < startOfDayMs(endMs) + 86400000;
    }
  }
  const target: number = taskSortDeadlineMs(task);
  return Number.isFinite(target) && target >= todayStart && target < todayEnd;
}

export function dueTone(task: TaskItem, nowMs: number): number {
  if (isOverdue(task, nowMs)) {
    return 2;
  }
  if (isDueSoon(task, nowMs)) {
    return 1;
  }
  return 0;
}

export function taskCountdownText(task: TaskItem, nowMs: number): string {
  if (isTaskDone(task)) {
    return '';
  }
  if (task.type === '考试' && task.startAt.length > 0) {
    const dateOnlyMs: number = parseDateOnlyLocalMs(task.startAt);
    if (Number.isFinite(dateOnlyMs)) {
      if (nowMs >= dateOnlyMs && nowMs < dateOnlyMs + 86400000) {
        return '今日考试';
      }
      if (nowMs >= dateOnlyMs + 86400000) {
        return '考试已过';
      }
      return formatCountdown(dateOnlyMs, nowMs);
    }
    const startMs: number = parseDueMs(task.startAt);
    const endMs: number = parseDueMs(task.dueAt);
    if (Number.isFinite(startMs)) {
      if (nowMs >= startMs && Number.isFinite(endMs) && nowMs <= endMs) {
        return '考试进行中';
      }
      return formatCountdown(startMs, nowMs);
    }
  }
  const due: number = parseDueMs(task.dueAt);
  if (!Number.isFinite(due)) {
    return '';
  }
  return formatCountdown(due, nowMs);
}

export function deferTaskByDays(task: TaskItem, days: number, nowMs: number): TaskItem {
  const next: TaskItem = cloneTask(task);
  next.dueAt = deferIsoByDays(task.dueAt, days, nowMs);
  if (next.source === 'chaoxing') {
    next.manualOverride = true;
  }
  next.updatedAt = new Date(nowMs).toISOString();
  return next;
}

export function toggleTaskPinned(task: TaskItem, nowMs: number): TaskItem {
  const next: TaskItem = cloneTask(task);
  next.pinned = !(task.pinned === true);
  next.updatedAt = new Date(nowMs).toISOString();
  return next;
}

export function matchesQuickFilter(task: TaskItem, filter: string, nowMs: number): boolean {
  if (filter === 'todo') {
    return !isTaskDone(task);
  }
  if (filter === 'done') {
    return isTaskDone(task);
  }
  if (filter === 'today') {
    return !isTaskDone(task) && (isDueToday(task, nowMs) || isOverdue(task, nowMs));
  }
  if (filter === 'exam') {
    return task.type === '考试' || task.sourceKind === 'exam';
  }
  if (filter === 'pinned') {
    return isTaskPinned(task);
  }
  if (filter === 'overdue') {
    return isOverdue(task, nowMs);
  }
  if (filter === 'soon') {
    return isOverdue(task, nowMs) || isDueSoon(task, nowMs);
  }
  return true;
}

export interface WalletFilterCounts {
  all: number;
  today: number;
  soon: number;
  exam: number;
  overdue: number;
  pinned: number;
  archived: number;
}

export function countWalletFilters(tasks: TaskItem[], nowMs: number): WalletFilterCounts {
  let activeCount: number = 0;
  let todayCount: number = 0;
  let soonCount: number = 0;
  let examCount: number = 0;
  let overdueCount: number = 0;
  let pinnedCount: number = 0;
  let archivedCount: number = 0;

  for (const task of tasks) {
    if (isTaskDone(task)) {
      archivedCount += 1;
    } else {
      activeCount += 1;
      if (isDueToday(task, nowMs) || isOverdue(task, nowMs)) {
        todayCount += 1;
      }
      if (isOverdue(task, nowMs)) {
        overdueCount += 1;
        soonCount += 1;
      } else if (isDueSoon(task, nowMs)) {
        soonCount += 1;
      }
      if (task.type === '考试' || task.sourceKind === 'exam') {
        examCount += 1;
      }
      if (isTaskPinned(task)) {
        pinnedCount += 1;
      }
    }
  }

  return {
    all: activeCount,
    today: todayCount,
    soon: soonCount,
    exam: examCount,
    overdue: overdueCount,
    pinned: pinnedCount,
    archived: archivedCount
  };
}

export interface WalletSplitResult {
  active: TaskItem[];
  archived: TaskItem[];
}

export function splitActiveAndArchived(tasks: TaskItem[]): WalletSplitResult {
  const active: TaskItem[] = [];
  const archived: TaskItem[] = [];
  for (const task of tasks) {
    if (isTaskDone(task)) {
      archived.push(task);
    } else {
      active.push(task);
    }
  }
  return { active: active, archived: archived };
}

function kindDeckWeight(task: TaskItem): number {
  const key: string = taskKindKey(task);
  if (key === 'sign') {
    return 0;
  }
  if (key === 'quiz') {
    return 1;
  }
  if (key === 'exam') {
    return 2;
  }
  if (key === 'homework') {
    return 3;
  }
  if (key === 'topic') {
    return 4;
  }
  if (key === 'notice') {
    return 5;
  }
  if (key === 'chapter') {
    return 6;
  }
  return 7;
}

function deckRank(task: TaskItem, nowMs: number): number {
  if (isTaskPinned(task)) {
    return 0;
  }
  if (isOverdue(task, nowMs)) {
    return 10;
  }
  if (isDueSoon(task, nowMs)) {
    return 20;
  }
  return 30 + kindDeckWeight(task);
}

/**
 * 卡包收录全部未完成分类，只按优先级排序：
 * 置顶 → 逾期 → 即将截止 → 签到 / 练习 / 考试 / 作业 / 讨论 / 通知 / 章节 / 其他。
 */
export function buildWalletDeckTasks(tasks: TaskItem[], nowMs: number, maxCards: number = 24): TaskItem[] {
  const pending: TaskItem[] = [];
  for (const task of tasks) {
    if (!isTaskDone(task)) {
      pending.push(task);
    }
  }
  pending.sort((a: TaskItem, b: TaskItem): number => {
    const rankDiff: number = deckRank(a, nowMs) - deckRank(b, nowMs);
    if (rankDiff !== 0) {
      return rankDiff;
    }
    const aDue: number = taskSortDeadlineMs(a);
    const bDue: number = taskSortDeadlineMs(b);
    const aValid: boolean = Number.isFinite(aDue);
    const bValid: boolean = Number.isFinite(bDue);
    if (aValid && bValid && aDue !== bDue) {
      return aDue - bDue;
    }
    if (aValid !== bValid) {
      return aValid ? -1 : 1;
    }
    if (a.title === b.title) {
      return 0;
    }
    return a.title > b.title ? 1 : -1;
  });
  if (pending.length <= maxCards) {
    return pending;
  }
  return pending.slice(0, maxCards);
}

export function taskDateKey(task: TaskItem): string {
  const candidates: string[] = [task.dueAt, task.startAt, task.publishedAt];
  for (const candidate of candidates) {
    if (candidate.trim().length === 0) {
      continue;
    }
    const dateOnly: RegExpMatchArray | null = candidate.match(/^(\d{4}-\d{2}-\d{2})$/);
    if (dateOnly !== null && dateOnly.length > 1) {
      return dateOnly[1];
    }
    const parsed: number = Date.parse(candidate);
    if (Number.isFinite(parsed)) {
      const date: Date = new Date(parsed);
      return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
    }
  }
  return '';
}

function chaoxingTypeAllowed(task: TaskItem, settings: AppSettings | undefined): boolean {
  if (settings === undefined || task.source !== 'chaoxing') {
    return true;
  }
  const kind: string = task.sourceKind.toLowerCase();
  const type: string = task.type;
  if (kind === 'homework' || type === '作业') {
    return settings.showChaoxingHomework;
  }
  if (kind === 'exam' || type === '考试') {
    return settings.showChaoxingExam;
  }
  if (kind === 'chapter' || type === '章节学习' || type === '章节任务') {
    return settings.showChaoxingChapter;
  }
  if (kind === 'quiz' || type === '测验') {
    return settings.showChaoxingQuiz;
  }
  if (kind === 'topic' || type === '讨论') {
    return settings.showChaoxingTopic;
  }
  if (kind === 'sign' || type === '签到') {
    return settings.showChaoxingSign;
  }
  if (kind === 'notice' || type === '通知') {
    return settings.showChaoxingNotice;
  }
  return true;
}

/** 学习通分类键，对齐航院通 CX_KINDS：作业/考试/练习/签到/讨论/通知/其他，另加本应用的章节。 */
export function taskKindKey(task: TaskItem): string {
  const kind: string = task.sourceKind.toLowerCase();
  const type: string = task.type;
  if (kind === 'homework' || kind === 'work' || type === '作业') {
    return 'homework';
  }
  if (kind === 'exam' || type === '考试') {
    return 'exam';
  }
  if (kind === 'quiz' || type === '测验') {
    return 'quiz';
  }
  if (kind === 'sign' || type === '签到') {
    return 'sign';
  }
  if (kind === 'topic' || type === '讨论') {
    return 'topic';
  }
  if (kind === 'notice' || type === '通知') {
    return 'notice';
  }
  if (kind === 'chapter' || type === '章节学习' || type === '章节任务') {
    return 'chapter';
  }
  return 'other';
}

export function matchesKindFilter(task: TaskItem, kindFilter: string): boolean {
  if (kindFilter.length === 0 || kindFilter === 'all') {
    return true;
  }
  return taskKindKey(task) === kindFilter;
}

export interface KindFilterCounts {
  all: number;
  homework: number;
  exam: number;
  quiz: number;
  sign: number;
  topic: number;
  notice: number;
  chapter: number;
  other: number;
}

export function countKindFilters(tasks: TaskItem[]): KindFilterCounts {
  const counts: KindFilterCounts = {
    all: 0,
    homework: 0,
    exam: 0,
    quiz: 0,
    sign: 0,
    topic: 0,
    notice: 0,
    chapter: 0,
    other: 0
  };
  for (const task of tasks) {
    counts.all += 1;
    const key: string = taskKindKey(task);
    if (key === 'homework') {
      counts.homework += 1;
    } else if (key === 'exam') {
      counts.exam += 1;
    } else if (key === 'quiz') {
      counts.quiz += 1;
    } else if (key === 'sign') {
      counts.sign += 1;
    } else if (key === 'topic') {
      counts.topic += 1;
    } else if (key === 'notice') {
      counts.notice += 1;
    } else if (key === 'chapter') {
      counts.chapter += 1;
    } else {
      counts.other += 1;
    }
  }
  return counts;
}

export function matchesDateRange(task: TaskItem, settings: AppSettings | undefined): boolean {
  if (settings === undefined || !settings.dateRangeEnabled) {
    return true;
  }
  const dateKey: string = taskDateKey(task);
  if (dateKey.length === 0) {
    return false;
  }
  if (settings.dateStart.length > 0 && dateKey < settings.dateStart) {
    return false;
  }
  if (settings.dateEnd.length > 0 && dateKey > settings.dateEnd) {
    return false;
  }
  return true;
}

export function filterTasks(tasks: TaskItem[], quickFilter: string, query: string,
  semester: string, nowMs: number, settings?: AppSettings, kindFilter: string = 'all'): TaskItem[] {
  const keyword: string = query.trim().toLowerCase();
  const result: TaskItem[] = [];
  for (const task of tasks) {
    if (!matchesQuickFilter(task, quickFilter, nowMs)) {
      continue;
    }
    if (!matchesKindFilter(task, kindFilter)) {
      continue;
    }
    if (!chaoxingTypeAllowed(task, settings) || !matchesDateRange(task, settings)) {
      continue;
    }
    if (semester !== 'all' && task.semester !== semester) {
      continue;
    }
    if (keyword.length > 0) {
      const haystack: string = `${task.title} ${task.course} ${task.type} ${task.note} ${task.sourceStatus}`.toLowerCase();
      if (!haystack.includes(keyword)) {
        continue;
      }
    }
    result.push(task);
  }
  return result;
}

function createdMs(task: TaskItem): number {
  const parsed: number = Date.parse(task.createdAt);
  return Number.isFinite(parsed) ? parsed : 0;
}

export function sortTasks(tasks: TaskItem[], mode: string): TaskItem[] {
  const copy: TaskItem[] = [];
  for (const task of tasks) {
    copy.push(task);
  }
  copy.sort((a: TaskItem, b: TaskItem): number => {
    const aDone: boolean = isTaskDone(a);
    const bDone: boolean = isTaskDone(b);
    if (aDone !== bDone) {
      return aDone ? 1 : -1;
    }
    // Pinned active passes float to top in default due-date view
    if (!aDone && mode === 'due') {
      const aPin: boolean = isTaskPinned(a);
      const bPin: boolean = isTaskPinned(b);
      if (aPin !== bPin) {
        return aPin ? -1 : 1;
      }
    }
    if (mode === 'created') {
      return createdMs(b) - createdMs(a);
    }
    if (mode === 'progress') {
      if (a.progress !== b.progress) {
        return a.progress - b.progress;
      }
      return createdMs(b) - createdMs(a);
    }
    const aDue: number = taskSortDeadlineMs(a);
    const bDue: number = taskSortDeadlineMs(b);
    const aHas: boolean = Number.isFinite(aDue);
    const bHas: boolean = Number.isFinite(bDue);
    if (aHas !== bHas) {
      return aHas ? -1 : 1;
    }
    if (aHas && bHas && aDue !== bDue) {
      return aDue - bDue;
    }
    return createdMs(b) - createdMs(a);
  });
  return copy;
}

export function pendingSorted(tasks: TaskItem[]): TaskItem[] {
  const pending: TaskItem[] = [];
  for (const task of tasks) {
    if (!isTaskDone(task)) {
      pending.push(task);
    }
  }
  pending.sort((a: TaskItem, b: TaskItem): number => {
    const aDue: number = taskSortDeadlineMs(a);
    const bDue: number = taskSortDeadlineMs(b);
    const aHas: boolean = Number.isFinite(aDue);
    const bHas: boolean = Number.isFinite(bDue);
    if (aHas !== bHas) {
      return aHas ? -1 : 1;
    }
    if (aHas && bHas && aDue !== bDue) {
      return aDue - bDue;
    }
    return createdMs(b) - createdMs(a);
  });
  return pending;
}

export function computeStats(tasks: TaskItem[], nowMs: number): TaskStats {
  let total: number = 0;
  let todo: number = 0;
  let done: number = 0;
  let overdue: number = 0;
  let soon: number = 0;
  let today: number = 0;
  let progressSum: number = 0;
  for (const task of tasks) {
    total += 1;
    progressSum += Math.min(100, Math.max(0, task.progress));
    if (isTaskDone(task)) {
      done += 1;
    } else {
      todo += 1;
      if (isDueToday(task, nowMs)) {
        today += 1;
      }
      if (isOverdue(task, nowMs)) {
        overdue += 1;
      } else if (isDueSoon(task, nowMs)) {
        soon += 1;
      }
    }
  }
  return {
    total: total,
    todo: todo,
    done: done,
    overdue: overdue,
    soon: soon,
    today: today,
    rate: total > 0 ? Math.round((done / total) * 100) : 0,
    progress: total > 0 ? Math.round(progressSum / total) : 0
  };
}

export function computeDailyLog(tasks: TaskItem[], dateKey: string, nowMs: number): DailyLog {
  const stats: TaskStats = computeStats(tasks, nowMs);
  return {
    date: dateKey,
    total: stats.total,
    done: stats.done,
    unfinished: stats.todo,
    progress: stats.progress
  };
}

export interface DayBar {
  key: string;
  label: string;
  progress: number;
  isToday: boolean;
}

export interface CategoryStat {
  key: string;
  label: string;
  total: number;
  done: number;
}

export function buildWeekBars(logs: Record<string, DailyLog>, nowMs: number): DayBar[] {
  const bars: DayBar[] = [];
  const labels: string[] = ['日', '一', '二', '三', '四', '五', '六'];
  const todayKeyStr: string = todayKey(new Date(nowMs));
  for (let offset = 6; offset >= 0; offset -= 1) {
    const date: Date = new Date(nowMs - offset * 86400000);
    const key: string = todayKey(date);
    let progress: number = 0;
    if (logs[key] !== undefined && logs[key] !== null) {
      progress = logs[key].progress;
    }
    bars.push({
      key: key,
      label: labels[date.getDay()],
      progress: progress,
      isToday: key === todayKeyStr
    });
  }
  return bars;
}

export function computeStreakDays(logs: Record<string, DailyLog>, nowMs: number): number {
  let streak: number = 0;
  for (let offset = 0; offset < 90; offset += 1) {
    const key: string = todayKey(new Date(nowMs - offset * 86400000));
    const entry: DailyLog | undefined = logs[key];
    if (entry !== undefined && entry !== null && (entry.done > 0 || entry.progress >= 50)) {
      streak += 1;
    } else if (offset === 0) {
      continue;
    } else {
      break;
    }
  }
  return streak;
}

export function buildCategoryBreakdown(tasks: TaskItem[]): CategoryStat[] {
  const keys: string[] = ['homework', 'exam', 'chapter', 'quiz', 'topic', 'sign', 'notice', 'other'];
  const labels: string[] = ['作业', '考试', '章节', '练习', '讨论', '签到', '通知', '其他'];
  const totals: Record<string, number> = {};
  const dones: Record<string, number> = {};
  for (const k of keys) {
    totals[k] = 0;
    dones[k] = 0;
  }
  for (const task of tasks) {
    const raw: string = taskKindKey(task);
    const bucket: string = totals[raw] !== undefined ? raw : 'other';
    totals[bucket] = totals[bucket] + 1;
    if (isTaskDone(task)) {
      dones[bucket] = dones[bucket] + 1;
    }
  }
  const out: CategoryStat[] = [];
  for (let i = 0; i < keys.length; i += 1) {
    const k: string = keys[i];
    if (totals[k] > 0) {
      out.push({
        key: k,
        label: labels[i],
        total: totals[k],
        done: dones[k]
      });
    }
  }
  return out;
}

export function daysLeftLabel(dueAt: string, nowMs: number): string {
  const due: number = parseDueMs(dueAt);
  if (!Number.isFinite(due)) {
    return '';
  }
  const diff: number = Math.ceil((startOfDayMs(due) - startOfDayMs(nowMs)) / 86400000);
  if (diff < 0) {
    return `已超过 ${-diff} 天`;
  }
  if (diff === 0) {
    return '今天截止';
  }
  if (diff === 1) {
    return '明天截止';
  }
  return `还有 ${diff} 天`;
}
