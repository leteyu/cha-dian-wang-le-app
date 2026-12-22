import { workScheduler } from '@kit.BackgroundTasksKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppSettings } from '../model/AppModels';

const DOMAIN: number = 0x0000;
const TAG: string = 'ChadianAutoSync';
const WORK_ID: number = 220201;
const BUNDLE_NAME: string = 'com.chadianwang.reminder';
const EXTENSION_NAME: string = 'AutoSyncExtensionAbility';
const SYSTEM_MINIMUM_MINUTES: number = 120;

function createWork(intervalMinutes: number): workScheduler.WorkInfo {
  const systemInterval: number = Math.max(SYSTEM_MINIMUM_MINUTES, intervalMinutes);
  return {
    workId: WORK_ID,
    bundleName: BUNDLE_NAME,
    abilityName: EXTENSION_NAME,
    networkType: workScheduler.NetworkType.NETWORK_TYPE_ANY,
    isRepeat: true,
    repeatCycleTime: systemInterval * 60 * 1000,
    isPersisted: true
  };
}

/** Foreground intervals are handled by Index; WorkScheduler is the deferred background fallback. */
export class AutoSyncScheduler {
  static configure(settings: AppSettings): boolean {
    const shouldRun: boolean = settings.autoSyncEnabled && settings.rememberLoginForAutoSync;
    const work: workScheduler.WorkInfo = createWork(settings.syncIntervalMinutes);
    try {
      try {
        workScheduler.stopWork(work, true);
      } catch (stopError) {
        // No previous job is a normal first-run condition.
      }
      if (!shouldRun) {
        return true;
      }
      workScheduler.startWork(work);
      return true;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'configure deferred sync failed: %{public}s', JSON.stringify(error));
      return false;
    }
  }
}
