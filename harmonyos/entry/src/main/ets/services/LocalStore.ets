import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AppState,
  ChaoxingNoticeItem,
  ChaoxingRestRecord,
  TaskItem,
  cloneSettings,
  defaultState,
  normalizeState,
  normalizeTask
} from '../model/AppModels';
import { cloneNotices, cloneRestMap } from '../common/ChaoxingParse';
import { mergeChaoxingTasks } from '../common/TaskLogic';

const DOMAIN: number = 0x0000;
const TAG: string = 'ChadianLocal';
const PREF_STORE: string = 'chadianwang_local_v2';
const MAILBOX_STORE: string = 'chadianwang_sync_mailbox_v1';
const KEY_STATE: string = 'state_json';
const KEY_PENDING_SYNC: string = 'pending_background_sync_json';

export interface PendingSyncBatch {
  tasks: TaskItem[];
  complete: boolean;
  syncedAt: string;
  summary: string;
  rest: Record<string, ChaoxingRestRecord>;
  notices: ChaoxingNoticeItem[];
  scannedCourseKeys: string[];
}

let cachedStore: preferences.Preferences | undefined = undefined;
let cachedMailboxStore: preferences.Preferences | undefined = undefined;

function getStore(context: common.Context): preferences.Preferences {
  if (cachedStore === undefined) {
    try {
      cachedStore = preferences.getPreferencesSync(context, { name: PREF_STORE });
    } catch (error) {
      throw new Error('无法读取本机存储');
    }
  }
  return cachedStore;
}

/** The Extension process writes to a dedicated Preferences file, avoiding cross-process writes
 * to the UI-owned settings/task file. */
function getMailboxStore(context: common.Context): preferences.Preferences {
  if (cachedMailboxStore === undefined) {
    try {
      cachedMailboxStore = preferences.getPreferencesSync(context, { name: MAILBOX_STORE });
    } catch (error) {
      throw new Error('无法读取后台同步邮箱');
    }
  }
  return cachedMailboxStore;
}

export class LocalStore {
  static load(context: common.Context): AppState {
    try {
      const saved: preferences.ValueType = getStore(context).getSync(KEY_STATE, '');
      if (typeof saved === 'string' && saved.length > 0) {
        return normalizeState(JSON.parse(saved) as AppState);
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'load saved state failed: %{public}s', JSON.stringify(error));
    }
    const initial: AppState = defaultState();
    LocalStore.save(context, initial);
    return initial;
  }

  static save(context: common.Context, state: AppState): boolean {
    try {
      const store: preferences.Preferences = getStore(context);
      store.putSync(KEY_STATE, JSON.stringify(state));
      store.flush().catch(() => {
        hilog.warn(DOMAIN, TAG, 'flush state failed');
      });
      return true;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'save state failed: %{public}s', JSON.stringify(error));
      return false;
    }
  }

  /** Background processes write a separate mailbox instead of replacing the UI-owned full state. */
  static async savePendingSync(context: common.Context, batch: PendingSyncBatch): Promise<boolean> {
    try {
      const store: preferences.Preferences = getMailboxStore(context);
      store.putSync(KEY_PENDING_SYNC, JSON.stringify(batch));
      await store.flush();
      return true;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'save pending sync failed: %{public}s', JSON.stringify(error));
      return false;
    }
  }

  static loadPendingSync(context: common.Context): PendingSyncBatch | undefined {
    try {
      const value: preferences.ValueType = getMailboxStore(context).getSync(KEY_PENDING_SYNC, '');
      if (typeof value !== 'string' || value.length === 0) {
        return undefined;
      }
      const batch: PendingSyncBatch = JSON.parse(value) as PendingSyncBatch;
      if (!Array.isArray(batch.tasks) || typeof batch.complete !== 'boolean' ||
        typeof batch.syncedAt !== 'string' || !Number.isFinite(Date.parse(batch.syncedAt)) ||
        typeof batch.summary !== 'string') {
        return undefined;
      }
      const normalizedTasks: TaskItem[] = batch.tasks.map((task: TaskItem): TaskItem => normalizeTask(task));
      const scanned: string[] = [];
      if (Array.isArray(batch.scannedCourseKeys)) {
        for (const key of batch.scannedCourseKeys) {
          if (typeof key === 'string' && key.length > 0) {
            scanned.push(key);
          }
        }
      }
      return {
        tasks: normalizedTasks,
        complete: batch.complete,
        syncedAt: batch.syncedAt,
        summary: batch.summary,
        rest: cloneRestMap(batch.rest),
        notices: cloneNotices(batch.notices),
        scannedCourseKeys: scanned
      };
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'load pending sync failed: %{public}s', JSON.stringify(error));
      return undefined;
    }
  }

  /** Merge the mailbox into the latest foreground state; never replace newer local edits. */
  static consumePendingSync(context: common.Context, current: AppState): AppState {
    const batch: PendingSyncBatch | undefined = LocalStore.loadPendingSync(context);
    if (batch === undefined) {
      return current;
    }
    const merged = mergeChaoxingTasks(current.tasks, batch.tasks,
      current.settings.ignoredTaskIds, batch.complete, batch.scannedCourseKeys);
    const settings = cloneSettings(current.settings);
    settings.lastSyncAt = batch.syncedAt;
    settings.lastSyncSummary = batch.summary;
    const next: AppState = {
      version: current.version,
      tasks: merged.tasks,
      settings: settings,
      dailyLogs: current.dailyLogs,
      updatedAt: new Date().toISOString(),
      chaoxingRest: Object.keys(batch.rest).length > 0 ? cloneRestMap(batch.rest) : cloneRestMap(current.chaoxingRest),
      chaoxingNotices: batch.notices.length > 0 ? cloneNotices(batch.notices) : cloneNotices(current.chaoxingNotices),
      chaoxingMailSeen: current.chaoxingMailSeen.slice()
    };
    if (LocalStore.save(context, next)) {
      // Keep the mailbox until the foreground state has been flushed successfully. If the
      // process exits early, the same idempotent batch is replayed on next launch.
      void LocalStore.clearPendingAfterStateFlush(context, batch);
      return next;
    }
    return current;
  }

  private static async clearPendingAfterStateFlush(context: common.Context, consumed: PendingSyncBatch): Promise<void> {
    try {
      await getStore(context).flush();
      const latest: PendingSyncBatch | undefined = LocalStore.loadPendingSync(context);
      if (latest === undefined || latest.syncedAt !== consumed.syncedAt ||
        latest.summary !== consumed.summary) {
        return;
      }
      const mailbox: preferences.Preferences = getMailboxStore(context);
      mailbox.putSync(KEY_PENDING_SYNC, '');
      await mailbox.flush();
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'clear pending sync after state flush failed: %{public}s', JSON.stringify(error));
    }
  }
}
