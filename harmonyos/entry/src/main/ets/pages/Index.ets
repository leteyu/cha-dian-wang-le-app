import { ConfigurationConstant, common } from '@kit.AbilityKit';
import { Palette, Radius, Elevation, GlassMaterial, PressScale, TABULAR_NUMS, pressAnim, iconAnim, liquidSpring, liquidIconSwapTransition } from '../common/AppTheme';
import { liquidPageTransition, liquidBackdropTransition, liquidViewTransition, liquidToastTransition } from '../common/LiquidMotion';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { webview } from '@kit.ArkWeb';
import {
  APP_STATE_VERSION,
  APP_VERSION,
  AppSettings,
  AppState,
  DailyLog,
  LEAD_OPTIONS,
  TaskItem,
  TaskStats,
  defaultState,
  cloneSettings,
  cloneTask,
  emptyTask,
  normalizeState,
  ChaoxingNoticeItem
} from '../model/AppModels';
import { cloneNotices, cloneRestMap } from '../common/ChaoxingParse';
import { LocalStore } from '../services/LocalStore';
import { ReminderService } from '../services/ReminderService';
import { AutoSyncScheduler } from '../services/AutoSyncScheduler';
import { SessionVault } from '../services/SessionVault';
import { CalendarService, calendarTaskKey } from '../services/CalendarService';
import { BackupService } from '../services/BackupService';
import { BrowserCookieEntry, ChaoxingCookieRecord, ChaoxingService, ChaoxingPollResult, ChaoxingSyncResult, WebTransportResponse, chaoxingUserAgent } from '../services/ChaoxingService';
import { TaskEditor } from '../components/TaskEditor';
import { WalletCarouselView } from '../components/WalletCarouselView';
import { WalletListView } from '../components/WalletListView';
import { SettingsPanel } from '../components/SettingsPanel';
import { PassDetailSheet } from '../components/PassDetailSheet';
import { FocusTimerSheet } from '../components/FocusTimerSheet';
import { StatsSheet } from '../components/StatsSheet';
import { LiquidGlassDock } from '../components/LiquidGlassDock';
import { QuickAddSheet } from '../components/QuickAddSheet';
import { WebLoginSheet, PasswordLoginSheet } from '../components/ChaoxingAuthSheets';
import { UndoToastBar } from '../components/UndoToastBar';
import { PrivacyConsentDialog, LegalDocView } from '../components/PrivacyCompliance';
import { PRIVACY_POLICY_VERSION } from '../common/PrivacyDocs';
import {
  CategoryStat,
  DayBar,
  WalletFilterCounts,
  buildCategoryBreakdown,
  buildWalletDeckTasks,
  buildWeekBars,
  computeDailyLog,
  computeStats,
  computeStreakDays,
  countKindFilters,
  countWalletFilters,
  isTaskDone,
  deferTaskByDays,
  filterTasks,
  KindFilterCounts,
  pendingSorted,
  sortTasks,
  toggleTaskPinned,
  upsertTask,
  mergeChaoxingTasks,
  ignoredKeysForTask,
  reconcilePlatformDone
} from '../common/TaskLogic';
import {
  pad2,
  timeStringToDate,
  todayKey
} from '../common/DateUtils';

interface SortOption {
  key: string;
  label: string;
}

const SORT_OPTIONS: SortOption[] = [
  { key: 'due', label: '截止时间' },
  { key: 'created', label: '添加时间' },
  { key: 'progress', label: '完成进度' }
];

@Entry
@Component
struct Index {
  @State private state: AppState = defaultState();
  // 0 = 卡包首页，1 = 全部票卡
  @State private activeView: number = 0;
  @State private collapsedTaskIds: string[] = [];
  @State private isWide: boolean = false;
  @State private quickFilter: string = 'all';
  @State private kindFilter: string = 'all';
  @State private searchText: string = '';
  @State private sortMode: string = 'due';
  @State private filterSemester: string = 'all';

  // Sheets & Modals
  // 隐私合规：未同意隐私政策前仅显示同意弹窗（privacyGate=true）。
  @State private privacyGate: boolean = false;
  @State private showLegalDoc: boolean = false;
  @State private legalDocKind: string = 'privacy';
  @State private showSettingsSheet: boolean = false;
  @State private showQuickAddSheet: boolean = false;
  @State private showPassDetail: boolean = false;
  @State private detailTaskId: string = '';
  @State private showFocusTimer: boolean = false;
  @State private showStatsSheet: boolean = false;
  @State private focusTaskId: string = '';
  @State private focusTaskTitle: string = '自由专注';
  @State private showEditor: boolean = false;

  @State private selectMode: boolean = false;
  @State private selectedTaskIds: string[] = [];
  @State private editorTask: TaskItem = emptyTask();
  @State private editorIsNew: boolean = true;
  @State private notificationEnabled: boolean = false;
  @State private nowMs: number = Date.now();
  @State private busy: boolean = false;
  @State private showQrPanel: boolean = false;
  @State private qrPixelMap: image.PixelMap | undefined = undefined;
  @State private chaoxingBusy: boolean = false;
  @State private syncProgressText: string = '';
  @State private syncProgressPct: number = 0;
  @State private chaoxingStatus: string = '未连接';
  @State private chaoxingMessage: string = '手机直接连接学习通 HTTPS，不需要自建服务器。';
  @State private showPwdPanel: boolean = false;
  @State private pwdAccount: string = '';
  @State private pwdPassword: string = '';
  @State private pwdAgreed: boolean = false;
  @State private pwdError: string = '';
  @State private pwdBusy: boolean = false;
  @State private pwdMode: string = 'password';
  @State private smsCode: string = '';
  @State private smsCountdown: number = 0;
  @State private smsBusy: boolean = false;
  @State private showWebLoginPanel: boolean = false;
  @State private webLoginUrl: string = '';
  @State private webLoginTitle: string = '学习通官方登录页';
  @State private webLoginProgress: number = 0;
  @State private webLoginBusy: boolean = false;
  @State private webLoginMessage: string = '';
  @State private webLoginVerifyMode: boolean = false;
  @State private webLoginTaskMode: boolean = false;
  private webLoginBlockedUrl: string = '';
  private webLoginController: webview.WebviewController = new webview.WebviewController();
  private webLoginCookiePoll: number = -1;
  private webLoginAdopting: boolean = false;
  private webVerifyProbing: boolean = false;
  // Option A: Persistent same-kernel ArkWeb background transport (shares WebCookieManager, TLS & HTTP/2 with verify WebView)
  private bgWebController: webview.WebviewController = new webview.WebviewController();
  private bgWebReady: boolean = false;
  private bgWebCurrentUrl: string = '';
  private bgWebStatus: number = 200;
  private bgWebMode: string = ''; // '' | 'GET' | 'POST_PREP'
  private bgWebPostUrl: string = '';
  private bgWebPostBody: string = '';
  private bgWebTimer: number = -1;
  private bgWebSettleTimer: number = -1;
  private bgWebResolver: ((res: WebTransportResponse | undefined) => void) | undefined = undefined;
  @State private calendarBusy: boolean = false;
  @State private syncIntervalInput: string = '60';
  @State private deadlineCustomInput: string = '60';
  @State private calendarReminderInput: string = '60';

  // Undo snackbar & tactile UI press states
  @State private avatarPressed: boolean = false;
  @State private syncPressed: boolean = false;
  @State private cardExpanded: boolean = false;
  @State private cardCollapseSignal: number = 0;
  @State private dockMenuOpen: boolean = false;
  @State private dockMenuCloseSignal: number = 0;
  @State private syncSpinAngle: number = 0;
  @State private gearSpinAngle: number = 0;
  @State private undoVisible: boolean = false;
  @State private undoMessage: string = '';
  // 应用内左缘侧滑返回：拖拽偏移量（0 = 未触发），用于返回指示器跟手动画。
  @State private edgeBackX: number = 0;
  private undoPrevTasks: TaskItem[] | undefined = undefined;
  private undoPrevSettings: AppSettings | undefined = undefined;
  private undoTimer: number = -1;

  private hostContext: common.UIAbilityContext | undefined = undefined;
  private reminderService: ReminderService | undefined = undefined;
  private chaoxingService: ChaoxingService | undefined = undefined;
  private calendarService: CalendarService | undefined = undefined;
  private reminderTimer: number = -1;
  private clockTimer: number = -1;
  private qrPollTimer: number = -1;
  private autoSyncTimer: number = -1;
  private qrPollBusy: boolean = false;
  private smsCountdownToken: number = 0;
  private todayKeyCache: string = '';
  private lastManualChaoxingSyncAt: number = 0;

  aboutToAppear(): void {
    this.nowMs = Date.now();
    this.todayKeyCache = todayKey(new Date(this.nowMs));
    let accepted: boolean = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.hostContext = context;
      this.reminderService = new ReminderService(context);
      this.chaoxingService = new ChaoxingService();
      this.calendarService = new CalendarService(context);
      const initial: AppState = LocalStore.load(context);
      const loaded: AppState = LocalStore.consumePendingSync(context, initial);
      this.state = loaded;
      this.syncIntervalInput = String(loaded.settings.syncIntervalMinutes);
      this.deadlineCustomInput = String(loaded.settings.reminderLeadMinutes);
      this.calendarReminderInput = String(loaded.settings.calendarReminderMinutes);
      this.applyState(loaded.tasks, loaded.settings, false);
      this.applyThemeMode(loaded.settings.themeMode);
      accepted = loaded.settings.privacyAcceptedVersion === PRIVACY_POLICY_VERSION;
    } catch (error) {
      hilog.error(0x0000, 'ChadianLocal', 'init failed: %{public}s', JSON.stringify(error));
      this.state = defaultState();
    }
    if (!accepted) {
      // 未同意隐私政策前：不申请权限、不联网、不恢复会话、不启动定时器。
      this.privacyGate = true;
      return;
    }
    this.startRuntime();
  }

  /** 隐私政策同意后启动后台能力（提醒、自动同步、时钟）。 */
  private startRuntime(): void {
    this.bootstrapReminders();
    void this.restoreSessionAndStartAutoSync();
    this.clockTimer = setInterval(() => {
      this.nowMs = Date.now();
      this.refreshExternalStateIfChanged();
      const key: string = todayKey(new Date(this.nowMs));
      if (key !== this.todayKeyCache) {
        this.todayKeyCache = key;
        this.applyState(this.state.tasks, this.state.settings, false);
      }
    }, 30000);
  }

  aboutToDisappear(): void {
    this.clearUndoTimer();
    if (this.reminderTimer >= 0) {
      clearTimeout(this.reminderTimer);
      this.reminderTimer = -1;
    }
    if (this.clockTimer >= 0) {
      clearInterval(this.clockTimer);
      this.clockTimer = -1;
    }
    this.stopQrPolling();
    if (this.autoSyncTimer >= 0) {
      clearInterval(this.autoSyncTimer);
      this.autoSyncTimer = -1;
    }
    if (this.showQrPanel) {
      // Do not leave an abandoned QR challenge alive after navigating away.
      this.closeQrPanel();
    }
    if (this.showPwdPanel) {
      // 离开页面时丢弃账号密码输入并关闭面板。
      this.showPwdPanel = false;
      this.pwdAccount = '';
      this.pwdPassword = '';
      this.pwdError = '';
      this.smsCode = '';
      this.stopSmsCountdown();
    }
    if (this.showWebLoginPanel) {
      this.closeWebLogin();
    }
    // Cookie 不进入 Preferences；只有用户明确开启“记住登录”时才存入系统 AssetStore。
  }

  private refreshExternalStateIfChanged(): void {
    const context: common.UIAbilityContext | undefined = this.hostContext;
    if (context === undefined || this.busy || this.showEditor) {
      return;
    }
    const diskState: AppState = LocalStore.consumePendingSync(context, LocalStore.load(context));
    if (diskState.updatedAt !== this.state.updatedAt) {
      this.state = diskState;
      this.applyState(diskState.tasks, diskState.settings, false);
      this.scheduleRemindersSoon(false);
    }
  }

  private async restoreSessionAndStartAutoSync(): Promise<void> {
    const settings: AppSettings = this.state.settings;
    if (!settings.rememberLoginForAutoSync) {
      AutoSyncScheduler.configure(settings);
      return;
    }
    try {
      const snapshot = await SessionVault.load();
      if (snapshot !== undefined && this.chaoxingService !== undefined && this.chaoxingService.restoreSession(snapshot)) {
        this.chaoxingStatus = '已连接';
        this.chaoxingMessage = '已从系统安全存储恢复登录态，后台静默同步已就绪。';
        AutoSyncScheduler.configure(settings);
        this.startForegroundAutoSync();
        const lastSyncMs: number = Date.parse(settings.lastSyncAt);
        const stale: boolean = !Number.isFinite(lastSyncMs) || Date.now() - lastSyncMs >= 30 * 60 * 1000;
        if (settings.autoSyncEnabled || stale) {
          void this.syncChaoxingTasks(true);
        }
      } else {
        this.chaoxingStatus = '需要重新登录';
        this.chaoxingMessage = '保存的学习通会话已失效，请重新扫码登录。';
        const disabled: AppSettings = cloneSettings(settings);
        disabled.rememberLoginForAutoSync = false;
        this.commitSettings(disabled);
        await SessionVault.clear();
      }
    } catch (error) {
      this.chaoxingStatus = '需要重新登录';
      this.chaoxingMessage = '无法恢复安全会话，请重新扫码登录。';
      const disabled: AppSettings = cloneSettings(settings);
      disabled.rememberLoginForAutoSync = false;
      this.commitSettings(disabled);
      await SessionVault.clear();
      hilog.warn(0x0000, 'ChadianLocal', 'restore secure session failed: %{public}s', JSON.stringify(error));
    }
  }

  private startForegroundAutoSync(): void {
    if (this.autoSyncTimer >= 0) {
      clearInterval(this.autoSyncTimer);
      this.autoSyncTimer = -1;
    }
    if (!this.state.settings.autoSyncEnabled || this.chaoxingService === undefined ||
      !this.chaoxingService.isConnected()) {
      return;
    }
    const minutes: number = Math.max(30, Math.min(1440, this.state.settings.syncIntervalMinutes));
    this.autoSyncTimer = setInterval(() => {
      if (!this.chaoxingBusy && this.chaoxingService !== undefined && this.chaoxingService.isConnected()) {
        void this.syncChaoxingTasks(true);
      }
    }, minutes * 60 * 1000);
  }

  private async persistSessionForBackground(): Promise<void> {
    if (!this.state.settings.rememberLoginForAutoSync || this.chaoxingService === undefined ||
      !this.chaoxingService.isConnected()) {
      return;
    }
    try {
      await SessionVault.save(this.chaoxingService.getSessionSnapshot());
      AutoSyncScheduler.configure(this.state.settings);
      this.startForegroundAutoSync();
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '安全保存登录态失败';
      const disabled: AppSettings = cloneSettings(this.state.settings);
      disabled.rememberLoginForAutoSync = false;
      this.commitSettings(disabled);
      await SessionVault.clear();
      this.chaoxingMessage = `${message}。后台记住登录已关闭，前台同步不受影响。`;
      this.toast(this.chaoxingMessage);
    }
  }

  private setAutoSyncEnabled(value: boolean): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.autoSyncEnabled = value;
    this.commitSettings(next);
    if (value && this.chaoxingService !== undefined && this.chaoxingService.isConnected()) {
      this.startForegroundAutoSync();
    } else if (!value && this.autoSyncTimer >= 0) {
      clearInterval(this.autoSyncTimer);
      this.autoSyncTimer = -1;
    }
  }

  private setSyncIntervalMinutes(value: number): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.syncIntervalMinutes = Math.max(30, Math.min(1440, Math.round(value)));
    this.syncIntervalInput = String(next.syncIntervalMinutes);
    this.commitSettings(next);
    this.startForegroundAutoSync();
  }

  private applySyncIntervalInput(): void {
    const parsed: number = Number(this.syncIntervalInput);
    if (!Number.isFinite(parsed) || parsed < 30 || parsed > 1440) {
      this.syncIntervalInput = String(this.state.settings.syncIntervalMinutes);
      this.toast('同步间隔必须为 30 至 1440 分钟');
      return;
    }
    this.setSyncIntervalMinutes(parsed);
    this.toast('自动同步间隔已更新');
  }

  private async setRememberLogin(value: boolean): Promise<void> {
    if (value) {
      if (this.chaoxingService === undefined || !this.chaoxingService.isConnected()) {
        this.toast('请先连接学习通，再开启后台记住登录');
        return;
      }
      try {
        // Persist the protected session before registering the background worker.
        await SessionVault.save(this.chaoxingService.getSessionSnapshot());
        const enabled: AppSettings = cloneSettings(this.state.settings);
        enabled.rememberLoginForAutoSync = true;
        this.commitSettings(enabled);
        AutoSyncScheduler.configure(enabled);
        this.startForegroundAutoSync();
        this.toast('已安全保存登录态，后台同步已启用');
      } catch (error) {
        await SessionVault.clear();
        const message: string = error instanceof Error ? error.message : '安全保存登录态失败';
        this.toast(`${message}。后台记住登录未开启。`);
      }
      return;
    }
    await SessionVault.clear();
    const disabled: AppSettings = cloneSettings(this.state.settings);
    disabled.rememberLoginForAutoSync = false;
    this.commitSettings(disabled);
    AutoSyncScheduler.configure(disabled);
    this.toast('已清除系统安全存储中的学习通登录态');
  }

  private setNotifyNewTasks(value: boolean): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.notifyNewTasksEnabled = value;
    this.commitSettings(next);
  }

  private setNotifyNewExams(value: boolean): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.notifyNewExamsEnabled = value;
    this.commitSettings(next);
  }

  private applyDeadlineCustomInput(): void {
    const minutes: number = Number(this.deadlineCustomInput);
    if (!Number.isFinite(minutes) || minutes < 1 || minutes > 10080) {
      this.deadlineCustomInput = String(this.state.settings.reminderLeadMinutes);
      this.toast('截止提醒提前量须为 1 至 10080 分钟');
      return;
    }
    this.setLeadMinutes(minutes);
    this.toast(`截止提醒已调整为提前 ${Math.round(minutes)} 分钟`);
  }

  private applyCalendarReminderInput(): void {
    const minutes: number = Number(this.calendarReminderInput);
    if (!Number.isFinite(minutes) || minutes < 0 || minutes > 10080) {
      this.calendarReminderInput = String(this.state.settings.calendarReminderMinutes);
      this.toast('考试日历提醒须为 0 至 10080 分钟');
      return;
    }
    const next: AppSettings = cloneSettings(this.state.settings);
    next.calendarReminderMinutes = Math.round(minutes);
    this.commitSettings(next);
    this.toast(minutes === 0 ? '考试日历提醒已关闭' : `考试日历将提前 ${Math.round(minutes)} 分钟提醒`);
  }

  private async exportExamTasksToCalendar(tasks: TaskItem[]): Promise<void> {
    if (this.calendarBusy) {
      return;
    }
    const calendar: CalendarService | undefined = this.calendarService;
    if (calendar === undefined) {
      this.toast('系统日历服务尚未初始化');
      return;
    }
    this.calendarBusy = true;
    try {
      const result = await calendar.exportExams(tasks, this.state.settings.calendarExportedTaskKeys,
        this.state.settings.calendarReminderMinutes);
      if (result.exportedCount > 0) {
        const next: AppSettings = cloneSettings(this.state.settings);
        for (const key of result.exportedKeys) {
          if (next.calendarExportedTaskKeys.indexOf(key) < 0) {
            next.calendarExportedTaskKeys.push(key);
          }
        }
        this.commitSettings(next);
        this.toast(`已将 ${result.exportedCount} 场考试写入系统日历`);
      } else {
        this.toast(result.skippedCount > 0 ? '没有可新增的考试：可能已导出或缺少有效时间' : '没有找到考试项目');
      }
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '写入系统日历失败';
      this.toast(message);
      hilog.warn(0x0000, 'ChadianLocal', 'calendar export failed: %{public}s', JSON.stringify(error));
    } finally {
      this.calendarBusy = false;
    }
  }

  private exportAllUnexportedExams(): void {
    const exams: TaskItem[] = this.state.tasks.filter((task: TaskItem) => task.type === '考试');
    void this.exportExamTasksToCalendar(exams);
  }

  private exportSelectedExams(): void {
    const selected: TaskItem[] = this.state.tasks.filter((task: TaskItem) =>
      this.selectedTaskIds.indexOf(task.id) >= 0 && task.type === '考试');
    void this.exportExamTasksToCalendar(selected);
  }

  private resetCalendarExportMarkers(): void {
    if (this.state.settings.calendarExportedTaskKeys.length === 0) {
      this.toast('当前没有已导出的考试记录');
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '重置考试日历导出记录',
      message: '此操作只清除本应用的去重标记，不会删除系统日历中的事件。请先在系统日历中删除旧事件，否则重新导出可能产生重复日程。确定继续吗？',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '重置记录',
        fontColor: '#D56470',
        action: () => {
          const next: AppSettings = cloneSettings(this.state.settings);
          next.calendarExportedTaskKeys = [];
          this.commitSettings(next);
          this.toast('已重置本机导出记录，可以重新添加考试');
        }
      }
    });
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2200 });
    } catch (error) {
      hilog.warn(0x0000, 'ChadianLocal', 'toast failed: %{public}s', JSON.stringify(error));
    }
  }

  /**
   * 应用内返回导航（侧滑返回 / 系统返回键共用）：
   * 按层级从上到下关闭最上层的目标，返回 true 表示已消费；
   * 没有任何面板/二级视图打开时返回 false（交给系统默认行为，如退出应用）。
   */
  private handleBackNavigation(): boolean {
    // 0) 隐私政策 / 用户协议全文页：返回关闭。
    if (this.showLegalDoc) {
      this.showLegalDoc = false;
      return true;
    }
    // 0.5) 未同意隐私政策前：返回键不绕过同意弹窗（仅允许系统退到后台）。
    if (this.privacyGate) {
      return false;
    }
    // 1) 学习通官方 WebView 面板：优先让网页内部后退一页，无历史再关闭面板。
    if (this.showWebLoginPanel) {
      try {
        if (this.webLoginController.accessBackward()) {
          this.webLoginController.backward();
          return true;
        }
      } catch (error) {
        hilog.warn(0x0000, 'ChadianLocal', 'web backward failed: %{public}s', JSON.stringify(error));
      }
      this.closeWebLogin();
      return true;
    }
    // 2) 密码/短信登录面板：关闭并丢弃输入。
    if (this.showPwdPanel) {
      this.closePasswordLogin();
      return true;
    }
    // 3) 扫码面板：结束本次扫码挑战（不清除已建立的会话）。
    if (this.showQrPanel) {
      this.closeQrPanel();
      return true;
    }
    // 4) 任务编辑器。
    if (this.showEditor) {
      this.showEditor = false;
      return true;
    }
    // 5) 专注计时。
    if (this.showFocusTimer) {
      this.showFocusTimer = false;
      return true;
    }
    // 5.5) 学习数据统计面板。
    if (this.showStatsSheet) {
      this.showStatsSheet = false;
      return true;
    }
    // 6) 快速添加面板。
    if (this.showQuickAddSheet) {
      this.showQuickAddSheet = false;
      return true;
    }
    // 7) 票卡详情。
    if (this.showPassDetail) {
      this.showPassDetail = false;
      return true;
    }
    // 8) 设置面板（扫码面板内嵌在设置里，已在第 3 步处理）。
    if (this.showSettingsSheet) {
      this.showSettingsSheet = false;
      return true;
    }
    // 8.5) 底部液态玻璃胶囊向上展开菜单 → 收回栏里。
    if (this.dockMenuOpen) {
      this.dockMenuCloseSignal += 1;
      return true;
    }
    // 9) 多选模式。
    if (this.selectMode) {
      this.cancelTaskSelection();
      return true;
    }
    // 9.5) 首页展开的横向卡片详情 → 平滑折叠回竖屏卡包。
    if (this.activeView === 0 && this.cardExpanded) {
      this.cardCollapseSignal += 1;
      return true;
    }
    // 10) 票卡列表视图 → 回到卡包首页。
    if (this.activeView !== 0) {
      this.activeView = 0;
      return true;
    }
    return false;
  }

  /** 当前是否存在可被侧滑/返回键关闭的“上一级”目标。 */
  private hasBackTarget(): boolean {
    return this.showLegalDoc || this.showWebLoginPanel || this.showPwdPanel || this.showQrPanel || this.showEditor ||
      this.showFocusTimer || this.showStatsSheet || this.showQuickAddSheet || this.showPassDetail || this.showSettingsSheet ||
      this.dockMenuOpen || this.selectMode || this.cardExpanded || this.activeView !== 0;
  }

  onBackPress(): boolean {
    return this.handleBackNavigation();
  }

  private withSnapshot(tasks: TaskItem[], settings: AppSettings, baseLogs: Record<string, DailyLog>): AppState {
    const logs: Record<string, DailyLog> = {};
    // 只保留最近 90 天的每日记录，防止状态文件随时间无限增长。
    const cutoff: string = todayKey(new Date(this.nowMs - 90 * 86400000));
    const keys: string[] = Object.keys(baseLogs);
    for (const key of keys) {
      if (key >= cutoff) {
        logs[key] = baseLogs[key];
      }
    }
    const snapshotTasks: TaskItem[] = filterTasks(tasks, 'all', '', 'all', this.nowMs, settings);
    logs[this.todayKeyCache] = computeDailyLog(snapshotTasks, this.todayKeyCache, this.nowMs);
    return {
      version: APP_STATE_VERSION,
      tasks: tasks,
      settings: settings,
      dailyLogs: logs,
      updatedAt: new Date().toISOString(),
      chaoxingRest: cloneRestMap(this.state.chaoxingRest),
      chaoxingNotices: cloneNotices(this.state.chaoxingNotices),
      chaoxingMailSeen: this.state.chaoxingMailSeen.slice()
    };
  }

  private applyState(tasks: TaskItem[], settings: AppSettings, reschedule: boolean = true): void {
    const next: AppState = this.withSnapshot(reconcilePlatformDone(tasks), settings, this.state.dailyLogs);
    this.state = next;
    if (this.hostContext !== undefined) {
      LocalStore.save(this.hostContext, next);
    }
    if (reschedule) {
      this.scheduleRemindersSoon(false);
    }
  }

  private bootstrapReminders(): void {
    const svc: ReminderService | undefined = this.reminderService;
    if (svc === undefined) {
      return;
    }
    svc.isEnabled().then((enabled: boolean) => {
      this.notificationEnabled = enabled;
      this.scheduleRemindersSoon(false);
    }).catch((error: Error) => {
      hilog.warn(0x0000, 'ChadianLocal', 'check notification failed: %{public}s', JSON.stringify(error));
    });
  }

  private scheduleRemindersSoon(allowPrompt: boolean): void {
    if (this.reminderTimer >= 0) {
      clearTimeout(this.reminderTimer);
    }
    this.reminderTimer = setTimeout(() => {
      this.reminderTimer = -1;
      const svc: ReminderService | undefined = this.reminderService;
      if (svc === undefined) {
        return;
      }
      svc.reschedule(this.state.tasks, this.state.settings, allowPrompt).then((enabled: boolean) => {
        this.notificationEnabled = enabled;
      }).catch((error: Error) => {
        hilog.warn(0x0000, 'ChadianLocal', 'reschedule reminders failed: %{public}s', JSON.stringify(error));
      });
    }, 500);
  }

  private enableNotifications(): void {
    const svc: ReminderService | undefined = this.reminderService;
    if (svc === undefined) {
      return;
    }
    svc.requestPermission().then((enabled: boolean) => {
      this.notificationEnabled = enabled;
      if (enabled) {
        this.toast('通知权限已开启');
        this.scheduleRemindersSoon(false);
      } else {
        this.toast('未获得通知权限，请在系统设置中开启');
      }
    }).catch((error: Error) => {
      this.toast('无法请求通知权限');
      hilog.warn(0x0000, 'ChadianLocal', 'request permission failed: %{public}s', JSON.stringify(error));
    });
  }

  private agreePrivacyPolicy(): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.privacyAcceptedVersion = PRIVACY_POLICY_VERSION;
    this.state = {
      version: APP_STATE_VERSION,
      tasks: this.state.tasks,
      settings: next,
      dailyLogs: this.state.dailyLogs,
      updatedAt: new Date().toISOString(),
      chaoxingRest: cloneRestMap(this.state.chaoxingRest),
      chaoxingNotices: cloneNotices(this.state.chaoxingNotices),
      chaoxingMailSeen: this.state.chaoxingMailSeen.slice()
    };
    if (this.hostContext !== undefined) {
      LocalStore.save(this.hostContext, this.state);
    }
    this.showLegalDoc = false;
    this.privacyGate = false;
    this.startRuntime();
    this.toast('已同意隐私政策，开始使用');
  }

  private disagreePrivacyPolicy(): void {
    this.showLegalDoc = false;
    this.privacyGate = true;
    const ctx: common.UIAbilityContext | undefined = this.hostContext;
    if (ctx !== undefined) {
      try {
        ctx.terminateSelf();
      } catch (error) {
        hilog.warn(0x0000, 'ChadianLocal', 'terminateSelf failed: %{public}s', JSON.stringify(error));
      }
    }
  }

  private openLegalDoc(kind: string): void {
    this.legalDocKind = kind === 'agreement' ? 'agreement' : 'privacy';
    this.showLegalDoc = true;
  }

  private commitSettings(settings: AppSettings): void {
    const previous: AppSettings = this.state.settings;
    const schedulerChanged: boolean = previous.autoSyncEnabled !== settings.autoSyncEnabled ||
      previous.syncIntervalMinutes !== settings.syncIntervalMinutes ||
      previous.rememberLoginForAutoSync !== settings.rememberLoginForAutoSync;
    this.applyState(this.state.tasks, settings);
    if (schedulerChanged) {
      AutoSyncScheduler.configure(settings);
      this.startForegroundAutoSync();
    }
  }

  private setDailyEnabled(value: boolean): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.dailyReminderEnabled = value;
    this.commitSettings(next);
  }

  private setDeadlineEnabled(value: boolean): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.deadlineReminderEnabled = value;
    this.commitSettings(next);
  }

  private setDailyTime(value: string): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.dailyReminderTime = value;
    this.commitSettings(next);
  }

  private setLeadMinutes(value: number): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.reminderLeadMinutes = Math.max(1, Math.round(value));
    this.deadlineCustomInput = String(next.reminderLeadMinutes);
    this.commitSettings(next);
  }

  private pickDailyTime(): void {
    const base: Date = timeStringToDate(this.state.settings.dailyReminderTime);
    this.getUIContext().showTimePickerDialog({
      selected: base,
      useMilitaryTime: true,
      onAccept: (result: TimePickerResult) => {
        this.setDailyTime(pad2(result.hour) + ':' + pad2(result.minute));
      }
    });
  }

  private leadValues(): number[] {
    const values: number[] = [];
    for (const value of LEAD_OPTIONS) {
      values.push(value);
    }
    const current: number = this.state.settings.reminderLeadMinutes;
    if (values.indexOf(current) < 0) {
      values.push(current);
    }
    values.sort((a: number, b: number) => a - b);
    return values;
  }

  private leadOptions(): SelectOption[] {
    const options: SelectOption[] = [];
    for (const value of this.leadValues()) {
      options.push({ value: '提前 ' + value + ' 分钟' });
    }
    return options;
  }

  private leadSelectedIndex(): number {
    const values: number[] = this.leadValues();
    const index: number = values.indexOf(this.state.settings.reminderLeadMinutes);
    return index >= 0 ? index : 0;
  }

  private handleAreaChange(width: number): void {
    if (!Number.isFinite(width) || width <= 0) {
      return;
    }
    const wide: boolean = width >= 720;
    if (wide !== this.isWide) {
      this.isWide = wide;
    }
  }

  private nowDate(): Date {
    return new Date(this.nowMs);
  }

  private coreFilteredTasks(): TaskItem[] {
    return filterTasks(this.state.tasks, 'all', '', 'all', this.nowMs, this.state.settings);
  }

  private stats(): TaskStats {
    return computeStats(this.coreFilteredTasks(), this.nowMs);
  }

  private summaryText(stats: TaskStats): string {
    if (stats.total === 0) {
      return '还没有任务，点击右下角加号新建第一个吧。';
    }
    if (stats.todo === 0) {
      return '全部完成，今天可以放松一下了。';
    }
    if (stats.overdue > 0) {
      return '有 ' + stats.overdue + ' 项已逾期，先处理最紧急的事项吧。';
    }
    if (stats.soon > 0) {
      return '有 ' + stats.soon + ' 项将在 24 小时内截止，注意安排时间。';
    }
    return '还有 ' + stats.todo + ' 项待完成，保持自己的节奏。';
  }

  private semesterFilterKeys(): string[] {
    const keys: string[] = [];
    for (const task of this.state.tasks) {
      if (keys.indexOf(task.semester) < 0) {
        keys.push(task.semester);
      }
    }
    return keys;
  }

  private semesterLabel(key: string): string {
    return key.length > 0 ? key : '未归档';
  }

  private effectiveSemester(): string {
    if (this.filterSemester === 'all') {
      return 'all';
    }
    return this.semesterFilterKeys().indexOf(this.filterSemester) >= 0 ? this.filterSemester : 'all';
  }

  private semesterOptions(): SelectOption[] {
    const options: SelectOption[] = [{ value: '全部学期' }];
    for (const key of this.semesterFilterKeys()) {
      options.push({ value: this.semesterLabel(key) });
    }
    return options;
  }

  private semesterSelectedIndex(): number {
    const effective: string = this.effectiveSemester();
    if (effective === 'all') {
      return 0;
    }
    return this.semesterFilterKeys().indexOf(effective) + 1;
  }

  private semesterValueLabel(): string {
    const effective: string = this.effectiveSemester();
    return effective === 'all' ? '全部学期' : this.semesterLabel(effective);
  }

  private sortSelectOptions(): SelectOption[] {
    const options: SelectOption[] = [];
    for (const item of SORT_OPTIONS) {
      options.push({ value: item.label });
    }
    return options;
  }

  private sortSelectedIndex(): number {
    for (let i = 0; i < SORT_OPTIONS.length; i += 1) {
      if (SORT_OPTIONS[i].key === this.sortMode) {
        return i;
      }
    }
    return 0;
  }

  private sortValueLabel(): string {
    const index: number = this.sortSelectedIndex();
    return SORT_OPTIONS[index].label;
  }

  private visibleTasks(): TaskItem[] {
    const filtered: TaskItem[] = filterTasks(
      this.state.tasks,
      this.quickFilter,
      this.searchText,
      this.effectiveSemester(),
      this.nowMs,
      this.state.settings,
      this.effectiveKindFilter()
    );
    const visible: TaskItem[] = [];
    for (const task of filtered) {
      if (this.collapsedTaskIds.indexOf(task.id) < 0) {
        visible.push(task);
      }
    }
    return sortTasks(visible, this.sortMode);
  }

  private upcomingTasks(limit: number): TaskItem[] {
    return pendingSorted(this.coreFilteredTasks()).slice(0, limit);
  }

  private weekBars(): DayBar[] {
    return buildWeekBars(this.state.dailyLogs, this.nowMs);
  }

  private kindScopedTasks(): TaskItem[] {
    return filterTasks(
      this.state.tasks,
      this.quickFilter,
      this.searchText,
      this.effectiveSemester(),
      this.nowMs,
      this.state.settings,
      'all'
    );
  }

  private kindFilterCounts(): KindFilterCounts {
    return countKindFilters(this.kindScopedTasks());
  }

  private effectiveKindFilter(): string {
    if (this.kindFilter === 'all') {
      return 'all';
    }
    const counts: KindFilterCounts = this.kindFilterCounts();
    if (this.kindFilter === 'homework' && counts.homework > 0) {
      return 'homework';
    }
    if (this.kindFilter === 'exam' && counts.exam > 0) {
      return 'exam';
    }
    if (this.kindFilter === 'quiz' && counts.quiz > 0) {
      return 'quiz';
    }
    if (this.kindFilter === 'sign' && counts.sign > 0) {
      return 'sign';
    }
    if (this.kindFilter === 'topic' && counts.topic > 0) {
      return 'topic';
    }
    if (this.kindFilter === 'notice' && counts.notice > 0) {
      return 'notice';
    }
    if (this.kindFilter === 'chapter' && counts.chapter > 0) {
      return 'chapter';
    }
    if (this.kindFilter === 'other' && counts.other > 0) {
      return 'other';
    }
    return 'all';
  }

  private resetFilters(): void {
    this.quickFilter = 'all';
    this.kindFilter = 'all';
    this.searchText = '';
    this.filterSemester = 'all';
    const settings: AppSettings = cloneSettings(this.state.settings);
    settings.dateRangeEnabled = false;
    settings.dateStart = '';
    settings.dateEnd = '';
    settings.showChaoxingHomework = true;
    settings.showChaoxingExam = true;
    settings.showChaoxingChapter = true;
    settings.showChaoxingQuiz = true;
    settings.showChaoxingTopic = true;
    settings.showChaoxingSign = true;
    settings.showChaoxingNotice = true;
    this.commitSettings(settings);
  }

  private filterDateLabel(value: string, placeholder: string): string {
    if (value.length === 0) {
      return placeholder;
    }
    const parts: string[] = value.split('-');
    return parts.length === 3 ? `${parts[0]}.${parts[1]}.${parts[2]}` : value;
  }

  private pickFilterDate(isStart: boolean): void {
    const raw: string = isStart ? this.state.settings.dateStart : this.state.settings.dateEnd;
    const parts: string[] = raw.length > 0 ? raw.split('-') : [];
    const now: Date = new Date();
    const selected: Date = parts.length === 3
      ? new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2])) : now;
    this.getUIContext().showDatePickerDialog({
      start: new Date(2000, 0, 1),
      end: new Date(2100, 11, 31),
      selected: selected,
      onDateAccept: (value: Date) => {
        const key: string = `${value.getFullYear()}-${pad2(value.getMonth() + 1)}-${pad2(value.getDate())}`;
        const settings: AppSettings = cloneSettings(this.state.settings);
        if (isStart) {
          if (settings.dateEnd.length > 0 && key > settings.dateEnd) {
            this.toast('开始日期不能晚于结束日期');
            return;
          }
          settings.dateStart = key;
        } else {
          if (settings.dateStart.length > 0 && key < settings.dateStart) {
            this.toast('结束日期不能早于开始日期');
            return;
          }
          settings.dateEnd = key;
        }
        this.commitSettings(settings);
      }
    });
  }

  private setDateRangeEnabled(value: boolean): void {
    const settings: AppSettings = cloneSettings(this.state.settings);
    settings.dateRangeEnabled = value;
    this.commitSettings(settings);
  }

  private setChaoxingFilter(kind: string, value: boolean): void {
    const settings: AppSettings = cloneSettings(this.state.settings);
    if (kind === 'homework') {
      settings.showChaoxingHomework = value;
    } else if (kind === 'exam') {
      settings.showChaoxingExam = value;
    } else if (kind === 'chapter') {
      settings.showChaoxingChapter = value;
    } else if (kind === 'quiz') {
      settings.showChaoxingQuiz = value;
    } else if (kind === 'topic') {
      settings.showChaoxingTopic = value;
    } else if (kind === 'sign') {
      settings.showChaoxingSign = value;
    } else if (kind === 'notice') {
      settings.showChaoxingNotice = value;
    }
    this.commitSettings(settings);
  }

  private stopQrPolling(): void {
    if (this.qrPollTimer >= 0) {
      clearInterval(this.qrPollTimer);
      this.qrPollTimer = -1;
    }
    this.qrPollBusy = false;
  }

  private closeQrPanel(): void {
    // 只结束本次扫码挑战（停止轮询、丢弃二维码），不清除已建立的登录会话。
    this.stopQrPolling();
    this.showQrPanel = false;
    this.qrPixelMap = undefined;
    if (this.chaoxingService !== undefined) {
      this.chaoxingService.abandonQrChallenge();
    }
    if (this.chaoxingStatus === '等待扫码' || this.chaoxingStatus === '已扫码' ||
      this.chaoxingStatus === '二维码已过期' || this.chaoxingStatus === '扫码已取消' ||
      this.chaoxingStatus === '正在连接' || this.chaoxingStatus === '连接失败') {
      this.chaoxingStatus = this.chaoxingService !== undefined && this.chaoxingService.isConnected() ? '已连接' : '未连接';
      this.chaoxingMessage = '已关闭二维码。可随时重新扫码登录。';
    }
  }

  private async startChaoxingQr(): Promise<void> {
    if (this.chaoxingBusy) {
      return;
    }
    if (this.chaoxingService === undefined) {
      this.chaoxingService = new ChaoxingService();
    }
    this.stopQrPolling();
    this.chaoxingBusy = true;
    this.showQrPanel = true;
    this.qrPixelMap = undefined;
    this.chaoxingStatus = '正在连接';
    this.chaoxingMessage = '正在直接访问学习通登录服务…';
    try {
      const bytes: ArrayBuffer = await this.chaoxingService.beginQrLogin();
      const source: image.ImageSource = image.createImageSource(bytes);
      try {
        this.qrPixelMap = await source.createPixelMap();
      } finally {
        await source.release();
      }
      this.chaoxingStatus = '等待扫码';
      this.chaoxingMessage = '请使用学习通 App 扫码，并在手机上确认登录。';
      this.qrPollTimer = setInterval(() => {
        this.pollChaoxingQr();
      }, 1800);
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '二维码生成失败';
      this.chaoxingStatus = '连接失败';
      this.chaoxingMessage = message;
      this.toast(message.length > 48 ? message.substring(0, 48) + '…' : message);
    } finally {
      this.chaoxingBusy = false;
      this.syncProgressText = '';
      this.syncProgressPct = 0;
    }
  }

  private openPasswordLogin(mode: string = 'password'): void {
    if (this.chaoxingBusy) {
      return;
    }
    this.stopQrPolling();
    this.showQrPanel = false;
    this.qrPixelMap = undefined;
    this.pwdError = '';
    this.pwdMode = mode === 'sms' ? 'sms' : 'password';
    this.showPwdPanel = true;
  }

  private closePasswordLogin(): void {
    // 关闭面板即丢弃内存中的账号、密码与验证码输入，不保留、不落盘。
    this.showPwdPanel = false;
    this.pwdAccount = '';
    this.pwdPassword = '';
    this.smsCode = '';
    this.pwdError = '';
    this.stopSmsCountdown();
  }

  private stopSmsCountdown(): void {
    // 递增令牌让尚未触发的旧定时器自行失效，避免重复开始倒计时时被旧定时器多减。
    this.smsCountdownToken += 1;
    this.smsCountdown = 0;
  }

  private startSmsCountdown(): void {
    this.smsCountdownToken += 1;
    const token: number = this.smsCountdownToken;
    this.smsCountdown = 60;
    const tick = (): void => {
      if (token !== this.smsCountdownToken) {
        return;
      }
      if (this.smsCountdown > 0) {
        this.smsCountdown -= 1;
        if (this.smsCountdown > 0) {
          setTimeout(tick, 1000);
        }
      }
    };
    setTimeout(tick, 1000);
  }

  private async sendChaoxingSmsCode(): Promise<void> {
    if (this.smsBusy || this.pwdBusy || this.chaoxingBusy) {
      return;
    }
    const account: string = this.pwdAccount.trim();
    if (!/^\d{11}$/.test(account)) {
      this.pwdError = '请输入 11 位手机号';
      return;
    }
    if (this.chaoxingService === undefined) {
      this.chaoxingService = new ChaoxingService();
    }
    this.pwdError = '';
    this.smsBusy = true;
    try {
      const message: string = await this.chaoxingService.requestSmsCode(account);
      this.chaoxingMessage = message;
      this.startSmsCountdown();
      this.toast(message);
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '验证码发送失败';
      this.pwdError = message;
    } finally {
      this.smsBusy = false;
    }
  }

  private async startChaoxingSmsLogin(): Promise<void> {
    if (this.pwdBusy || this.smsBusy || this.chaoxingBusy) {
      return;
    }
    const account: string = this.pwdAccount.trim();
    const code: string = this.smsCode.trim();
    if (!/^\d{11}$/.test(account)) {
      this.pwdError = '请输入 11 位手机号';
      return;
    }
    if (!/^\d{6}$/.test(code)) {
      this.pwdError = '请输入 6 位短信验证码';
      return;
    }
    if (!this.pwdAgreed) {
      this.pwdError = '请先阅读并同意学习通《隐私政策》和《用户协议》';
      return;
    }
    if (this.chaoxingService === undefined) {
      this.chaoxingService = new ChaoxingService();
    }
    this.stopQrPolling();
    this.pwdError = '';
    this.pwdBusy = true;
    this.chaoxingBusy = true;
    this.chaoxingStatus = '正在登录';
    this.chaoxingMessage = '正在提交短信验证码登录…';
    try {
      const message: string = await this.chaoxingService.loginBySmsCode(account, code);
      this.pwdAccount = '';
      this.smsCode = '';
      this.stopSmsCountdown();
      this.showPwdPanel = false;
      this.chaoxingStatus = '已连接';
      this.chaoxingMessage = message;
      this.seedWebViewCookies();
      void this.persistSessionForBackground();
      this.startForegroundAutoSync();
      this.toast('学习通连接成功');
      this.navigateHomeAfterLogin();
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '学习通登录失败';
      this.pwdError = message;
      this.chaoxingStatus = '连接失败';
      this.chaoxingMessage = message;
      if (/HTTP 403|HTTP 429|\b9010\b|人机验证|安全验证|访问频率限制|请求过于频繁/.test(message)) {
        this.chaoxingStatus = '平台限制访问';
      }
    } finally {
      this.pwdBusy = false;
      this.chaoxingBusy = false;
    }
  }

  private async startChaoxingPasswordLogin(): Promise<void> {
    if (this.pwdBusy || this.chaoxingBusy) {
      return;
    }
    const account: string = this.pwdAccount.trim();
    const password: string = this.pwdPassword;
    if (account.length === 0) {
      this.pwdError = '请输入手机号/超星号';
      return;
    }
    if (password.length === 0) {
      this.pwdError = '请输入密码';
      return;
    }
    if (!this.pwdAgreed) {
      this.pwdError = '请先阅读并同意学习通《隐私政策》和《用户协议》';
      return;
    }
    if (this.chaoxingService === undefined) {
      this.chaoxingService = new ChaoxingService();
    }
    this.stopQrPolling();
    this.pwdError = '';
    this.pwdBusy = true;
    this.chaoxingBusy = true;
    this.chaoxingStatus = '正在登录';
    this.chaoxingMessage = '正在直接访问学习通登录服务…';
    try {
      const message: string = await this.chaoxingService.loginByPassword(account, password);
      // 登录成功后立即清空账号与密码输入，只保留内存会话。
      this.pwdAccount = '';
      this.pwdPassword = '';
      this.showPwdPanel = false;
      this.chaoxingStatus = '已连接';
      this.chaoxingMessage = message;
      this.seedWebViewCookies();
      void this.persistSessionForBackground();
      this.startForegroundAutoSync();
      this.toast('学习通连接成功');
      this.navigateHomeAfterLogin();
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '学习通登录失败';
      this.pwdError = message;
      this.chaoxingStatus = '连接失败';
      this.chaoxingMessage = message;
      if (/HTTP 403|HTTP 429|\b9010\b|人机验证|安全验证|访问频率限制|请求过于频繁/.test(message)) {
        this.chaoxingStatus = '平台限制访问';
      }
    } finally {
      this.pwdBusy = false;
      this.chaoxingBusy = false;
    }
  }

  private async openOfficialPage(url: string): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.hostContext;
    if (context === undefined) {
      this.toast('当前页面无法调用系统浏览器');
      return;
    }
    try {
      await context.openLink(url);
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '系统未能打开链接';
      this.toast(message.length > 40 ? message.substring(0, 40) + '…' : message);
    }
  }

  /**
   * 打开“应用内官方网页登录”面板：直接加载学习通官方登录页（passport2 /mlogin）。
   * 滑块验证、短信验证码、账号密码、扫码等全部由学习通官方页面自己完成，
   * 应用不解析、不模拟、不绕过任何风控；登录成功跳转后，仅把系统 WebView 的会话 Cookie
   * 复制到内存中的 ChaoxingService 并回验登录态，随后清空 WebView Cookie。
   */
  private async openWebLogin(): Promise<void> {
    if (this.chaoxingBusy || this.webLoginBusy) {
      return;
    }
    this.stopQrPolling();
    this.showQrPanel = false;
    this.qrPixelMap = undefined;
    this.closePasswordLogin();
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.clearAllCookiesSync();
    } catch (error) {
      hilog.warn(0x0000, 'ChadianLocal', 'reset webview cookies failed: %{public}s', JSON.stringify(error));
    }
    this.webLoginVerifyMode = false;
    this.webLoginTaskMode = false;
    this.webLoginTitle = '学习通官方登录页';
    this.webLoginProgress = 0;
    this.webLoginBusy = false;
    this.webLoginMessage = '请在学习通官方页面完成登录（支持滑块验证、短信验证码、账号密码与扫码）。登录成功跳转后会自动连接。';
    this.webLoginUrl = 'https://passport2.chaoxing.com/mlogin?fid=-1&newversion=true&refer=' +
      encodeURIComponent('https://i.chaoxing.com/');
    this.showWebLoginPanel = true;
  }

  /**
   * 安全验证的简化做法：不在应用里复刻 9010 图片验证码接口（它绑定一次挑战，挑战消耗后必然 404/405），
   * 而是直接把学习通官方验证页（被拦截的业务页）加载到同一个应用内 WebView 中，
   * 由用户在官方页面里完成图片验证码/滑块；官方验证通过后页面会正常打开，
   * 用户点“验证完成”或页面离开验证页时，再回验门户并继续同步。
   * 官方页面里的验证码由用户本人输入，应用不识别、不代提交、不绕过。
   */
  private openSecurityVerifyPage(): void {
    if (this.chaoxingBusy || this.webLoginBusy) {
      return;
    }
    if (this.chaoxingService === undefined || !this.chaoxingService.isConnected()) {
      // 尚未建立会话（例如密码/短信登录阶段就被 9010 拦截）：官方登录页本身就能完成滑块/验证码，
      // 直接进入官方登录页，而不是把用户挡在“请先连接”的提示上。
      this.openWebLogin();
      return;
    }
    this.stopQrPolling();
    this.showQrPanel = false;
    this.qrPixelMap = undefined;
    this.closePasswordLogin();
    let target: string = 'https://mooc1.chaoxing.com/visit/courses';
    const blocked: string = this.chaoxingService.getLastBlockedUrl();
    if (blocked.startsWith('https://') && this.isChaoxingHost(blocked)) {
      target = this.resolveVerifyWebUrl(blocked);
    }
    this.webLoginBlockedUrl = target;
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
    } catch (error) {
      hilog.warn(0x0000, 'ChadianLocal', 'enable webview cookies failed: %{public}s', JSON.stringify(error));
    }
    // Option A: NEVER wipe ArkWeb cookies before verify — preserve live WAF acw_tc / acw_sc__v2 / HttpOnly cookies!
    this.seedWebViewCookies();
    this.webLoginVerifyMode = true;
    this.webLoginTaskMode = false;
    this.webLoginTitle = '学习通安全验证';
    this.webLoginProgress = 0;
    this.webLoginBusy = false;
    this.webLoginMessage = '请在官方页面完成安全验证，通过后自动继续同步。若校园网反复触发验证，建议临时切 4G/5G 流量后刷新。';
    this.webLoginUrl = target;
    this.showWebLoginPanel = true;
  }

  /**
   * 将被拦截的接口地址映射为官方可视化页面地址：
   * POST-only JSON 接口（如 getNoticeList / courselistdata / activelist）在 WebView 中 GET 打开会报空页或 405，
   * 需自动回退到对应的官方通知页或课程列表页，确保用户能直接看到官方安全验证界面并本人完成验证。
   */
  private resolveVerifyWebUrl(blockedUrl: string): string {
    const lower: string = blockedUrl.toLowerCase();
    if (lower.indexOf('/pc/notice/getnoticelist') >= 0) {
      return lower.indexOf('xuexitong.com') >= 0
        ? 'https://notice.xuexitong.com/pc/notice/index'
        : 'https://notice.chaoxing.com/pc/notice/index';
    }
    if (lower.indexOf('/courselistdata') >= 0 || lower.indexOf('/backclazzdata') >= 0 ||
      lower.indexOf('/v2/apis/') >= 0 || lower.indexOf('/gettopicdiscussinfo') >= 0) {
      return lower.indexOf('xuexitong.com') >= 0
        ? 'https://mooc1.xuexitong.com/visit/courses'
        : 'https://mooc1.chaoxing.com/visit/courses';
    }
    return blockedUrl;
  }

  private isChaoxingHost(url: string): boolean {
    const hostMatch: RegExpMatchArray | null = url.match(/^https?:\/\/([^/:?#]+)/i);
    const host: string = hostMatch !== null ? hostMatch[1].toLowerCase() : '';
    return host === 'chaoxing.com' || host.endsWith('.chaoxing.com') ||
      host === 'xuexitong.com' || host.endsWith('.xuexitong.com');
  }

  private isHostScopedCookieName(name: string): boolean {
    const n: string = name.trim().toLowerCase();
    return n === 'jsessionid' || n === 'route' || n === 'k8s' || n === 'serverid' ||
      n === 'session' || n === 'acw_tc' || n === 'acw_sc__v2' || n === 'acw_sc__v3' ||
      n.startsWith('jsessionid');
  }

  /** 把当前内存会话 Cookie 非破坏性地注入系统 WebView（不清空现有 WAF Cookie，且按 host 隔离路由/反爬 Cookie）。 */
  private seedWebViewCookies(): void {
    if (this.chaoxingService === undefined) {
      return;
    }
    const cookies: ChaoxingCookieRecord[] = this.chaoxingService.getSessionSnapshot().cookies;
    for (const cookie of cookies) {
      const domain: string = cookie.domain.toLowerCase().replace(/^\./, '');
      if (domain.length === 0 || cookie.name.length === 0 || cookie.value.length === 0) {
        continue;
      }
      const parent: string = domain.endsWith('xuexitong.com') ? 'xuexitong.com' : 'chaoxing.com';
      const hostScoped: boolean = this.isHostScopedCookieName(cookie.name) && domain !== parent;
      const hosts: string[] = hostScoped
        ? [domain]
        : (domain.endsWith('xuexitong.com')
          ? ['mooc1.xuexitong.com', 'mooc2-ans.xuexitong.com', 'i.xuexitong.com', 'passport2.xuexitong.com',
            'notice.xuexitong.com', 'mobilelearn.xuexitong.com', 'xuexitong.com']
          : ['mooc1.chaoxing.com', 'mooc1-1.chaoxing.com', 'mooc1-2.chaoxing.com', 'mooc2-ans.chaoxing.com',
            'mooc1-api.chaoxing.com', 'passport2.chaoxing.com', 'notice.chaoxing.com',
            'mobilelearn.chaoxing.com', 'i.chaoxing.com', 'chaoxing.com']);
      const value: string = cookie.name + '=' + cookie.value + '; path=/; Secure';
      for (const host of hosts) {
        try {
          webview.WebCookieManager.configCookieSync('https://' + host + '/', value, false, true);
        } catch (_error) {
          // 单个 Cookie 注入失败不影响其余条目。
        }
      }
    }
  }

  /** 扫码/密码/短信登录后若 WebCookieManager 尚未持有认证 Cookie，则非破坏性补种，保留已有 WAF Cookie。 */
  private ensureWebViewAuthCookies(): void {
    const checkUrls: string[] = ['https://i.chaoxing.com/base', 'https://i.xuexitong.com/base'];
    for (const u of checkUrls) {
      try {
        const raw: string = webview.WebCookieManager.fetchCookieSync(u);
        if (raw.length > 0 && (raw.indexOf('UID=') >= 0 || raw.indexOf('_uid=') >= 0 ||
          raw.indexOf('vc3=') >= 0 || raw.indexOf('uf=') >= 0)) {
          return;
        }
      } catch (_err) {
        // Ignore
      }
    }
    this.seedWebViewCookies();
  }

  /**
   * 读取官方验证页当前可见文本：仍含 9010/图片验证码/人机验证提示则继续等待；
   * 页面已正常显示课程内容（不再有验证提示）时，说明用户已本人完成官方验证，自动采纳会话并继续同步。
   * 应用只读页面文本做判断，不识别、不填写、不提交验证码。
   */
  private async probeWebVerifyPage(): Promise<void> {
    if (!this.showWebLoginPanel || !this.webLoginVerifyMode || this.webLoginBusy || this.webLoginAdopting ||
      this.webVerifyProbing) {
      return;
    }
    this.webVerifyProbing = true;
    try {
      let raw: string = '';
      try {
        raw = await this.webLoginController.runJavaScript(
          "(function(){try{return (document.body&&document.body.innerText||'').slice(0,4000);}catch(e){return '';}})()");
      } catch (error) {
        return;
      }
      if (typeof raw !== 'string' || raw.length < 60) {
        return;
      }
      const text: string = raw.replace(/\n/g, ' ').replace(/\\"/g, '"');
      // 强拦截信号：仍停留在验证码/风控提示页，继续等待用户本人完成验证。
      if (/9010|请输入验证码|请输入图片中的验证码|人机验证|访问频率限制|请求过于频繁|操作异常|完成安全验证|请完成.{0,8}验证/.test(text)) {
        return;
      }
      // 弱信号：页面脚注/提示文案里出现“安全验证”但没有任何内容特征，不能据此判定已完成，
      // 需要同时满足“已离开被拦截地址”或“出现课程内容特征”之一。
      const hasContent: boolean = /课程|作业|章节|考试|消息|待办|首页|任务点|学习通/.test(text);
      const leftBlockedPage: boolean = this.webLoginUrl.length > 0 &&
        this.webLoginUrl !== this.webLoginBlockedUrl;
      if (!hasContent && !leftBlockedPage) {
        return;
      }
      if (text.length < 200 && !hasContent) {
        return;
      }
      this.webLoginMessage = '检测到官方验证已完成，正在采纳会话…';
      await this.confirmSecurityVerify();
    } finally {
      this.webVerifyProbing = false;
    }
  }

  /**
   * 任务点模式：读取官方任务页当前可见文本。
   * 若仍停留在 9010/验证码提示页，只提示用户在官方页面本人完成验证；正常显示后更新提示文案。
   * 应用只读文本，不识别、不填写、不提交验证码。
   */
  private async probeTaskPage(): Promise<void> {
    if (!this.showWebLoginPanel || !this.webLoginTaskMode || this.webVerifyProbing) {
      return;
    }
    this.webVerifyProbing = true;
    try {
      let raw: string = '';
      try {
        raw = await this.webLoginController.runJavaScript(
          "(function(){try{return (document.body&&document.body.innerText||'').slice(0,2000);}catch(e){return '';}})()");
      } catch (error) {
        return;
      }
      if (typeof raw !== 'string' || raw.length < 20) {
        return;
      }
      const text: string = raw.replace(/\n/g, ' ').replace(/\\"/g, '"');
      if (/9010|请输入验证码|请输入图片中的验证码|人机验证|安全验证|访问频率限制|请求过于频繁|操作异常/.test(text)) {
        this.webLoginMessage = '学习通要求安全验证：请直接在上方官方页面完成验证，通过后会自动显示任务页面。';
        return;
      }
      this.webLoginMessage = '可双指缩放页面。做完后点右上角“关闭”返回。';
    } finally {
      this.webVerifyProbing = false;
    }
  }

  /** 用户在官方验证页完成验证后点“验证完成”：采纳 WebView 中的会话并继续同步。 */
  private async confirmSecurityVerify(): Promise<void> {
    if (!this.showWebLoginPanel || this.webLoginAdopting || this.webLoginBusy || this.chaoxingService === undefined ||
      this.webLoginTaskMode) {
      return;
    }
    this.webLoginAdopting = true;
    this.webLoginBusy = true;
    this.webLoginMessage = '正在确认安全验证结果…';
    try {
      const entries: BrowserCookieEntry[] = await this.collectWebCookies();
      const adopted: boolean = entries.length > 0 && await this.chaoxingService.adoptBrowserCookies(entries);
      if (!adopted) {
        this.webLoginMessage = '尚未确认验证通过。请先在官方页面完成验证，再点“验证完成”。';
        return;
      }
      this.stopWebLoginWatch();
      this.showWebLoginPanel = false;
      this.webLoginVerifyMode = false;
      // Option A: Preserve ArkWeb CookieManager (WAF acw_tc / acw_sc__v2 / HttpOnly) so same-kernel sync succeeds!
      // 不直接断言“已通过”：以随后的重新同步结果为准（若平台仍限流，会在同步状态里明确显示）。
      this.chaoxingMessage = '安全验证已完成，稍候自动继续同步任务…';
      this.chaoxingStatus = '已连接';
      // 官方验证通过后平台对连续请求仍有短暂冷却：分 6s / 20s / 45s 三次尝试，
      // 首次即被限流则等待更久再试，避免立刻再次触发风控后没有任何后续重试。
      this.schedulePostVerifySync(0);
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '确认验证结果失败';
      this.webLoginMessage = `确认验证结果时出错：${message}。请完成验证后重试，或关闭改用官方登录页。`;
    } finally {
      this.webLoginAdopting = false;
      this.webLoginBusy = false;
    }
  }

  /**
   * 用户在官方 WebView 亲自完成安全验证后，温和等待 6 秒再发起单次同步确认；
   * 若平台仍要求验证或处于冷静期，立即停止自动重试，交回用户按提示手动处理。
   */
  private schedulePostVerifySync(attempt: number): void {
    if (attempt > 0) {
      return;
    }
    setTimeout(() => {
      if (this.chaoxingService === undefined || !this.chaoxingService.isConnected() ||
        this.chaoxingBusy || this.showWebLoginPanel || this.chaoxingService.isBusyCoolingDown()) {
        return;
      }
      void this.syncChaoxingTasks(true);
    }, 6000);
  }

  private closeWebLogin(): void {
    this.stopWebLoginWatch();
    this.showWebLoginPanel = false;
    this.webLoginBusy = false;
    this.webLoginAdopting = false;
    this.webLoginMessage = '';
    this.webLoginVerifyMode = false;
    this.webLoginTaskMode = false;
    this.webVerifyProbing = false;
  }

  private stopWebLoginWatch(): void {
    if (this.webLoginCookiePoll >= 0) {
      clearInterval(this.webLoginCookiePoll);
      this.webLoginCookiePoll = -1;
    }
  }

  private async collectWebCookies(): Promise<BrowserCookieEntry[]> {
    const entries: BrowserCookieEntry[] = [];
    try {
      const all: webview.WebHttpCookie[] = await webview.WebCookieManager.fetchAllCookies(false);
      for (const item of all) {
        if (item === undefined || item === null || typeof item.name !== 'string' || typeof item.value !== 'string' ||
          typeof item.domain !== 'string') {
          continue;
        }
        entries.push({
          name: item.name,
          value: item.value,
          domain: item.domain,
          path: typeof item.path === 'string' && item.path.length > 0 ? item.path : '/',
          secure: item.isSecure === true
        });
      }
    } catch (error) {
      hilog.warn(0x0000, 'ChadianLocal', 'fetchAllCookies failed: %{public}s', JSON.stringify(error));
    }
    if (entries.length > 0) {
      return entries;
    }
    // 兜底：按已知学习通入口逐个读取 Cookie 串（name=value; name2=value2）。
    // 覆盖被安全验证拦截的业务域，避免验证通过后从业务页拿不到 Cookie 而误判“尚未确认验证通过”。
    const probes: string[] = [
      'https://i.chaoxing.com/base',
      'http://i.chaoxing.com/base',
      'https://i.xuexitong.com/base',
      'http://i.xuexitong.com/base',
      'https://notice.chaoxing.com/pc/notice/index',
      'https://mobilelearn.chaoxing.com/',
      'https://mooc1.chaoxing.com/',
      'https://mooc1.xuexitong.com/',
      'https://mooc1-api.chaoxing.com/',
      'https://mooc2-ans.chaoxing.com/',
      'https://mooc2-ans.xuexitong.com/',
      'https://passport2.chaoxing.com/mlogin',
      'https://passport2.xuexitong.com/mlogin'
    ];
    const probeHosts: string[] = [];
    for (const probe of probes) {
      let raw: string = '';
      try {
        raw = webview.WebCookieManager.fetchCookieSync(probe);
      } catch (error) {
        continue;
      }
      if (raw.length === 0) {
        continue;
      }
      const hostMatch: RegExpMatchArray | null = probe.match(/^https?:\/\/([^/]+)/);
      const host: string = hostMatch !== null ? hostMatch[1].toLowerCase() : '';
      if (host.length === 0 || probeHosts.indexOf(host) >= 0) {
        continue;
      }
      probeHosts.push(host);
      const parent: string = host.endsWith('xuexitong.com') ? 'xuexitong.com' : 'chaoxing.com';
      for (const pair of raw.split(';')) {
        const trimmed: string = pair.trim();
        const equalAt: number = trimmed.indexOf('=');
        if (equalAt <= 0) {
          continue;
        }
        entries.push({
          name: trimmed.substring(0, equalAt).trim(),
          value: trimmed.substring(equalAt + 1).trim(),
          domain: parent,
          path: '/',
          secure: true
        });
      }
    }
    return entries;
  }

  private async tryAdoptWebSession(url: string): Promise<void> {
    if (!this.showWebLoginPanel || this.webLoginAdopting || this.webLoginBusy) {
      return;
    }
    if (this.webLoginVerifyMode || this.webLoginTaskMode) {
      // 安全验证 / 任务点模式不自动采纳会话，避免官方页面被误判为已登录。
      return;
    }
    const hostMatch: RegExpMatchArray | null = url.match(/^https?:\/\/([^/:?#]+)/i);
    const host: string = hostMatch !== null ? hostMatch[1].toLowerCase() : '';
    if (host.length === 0 || !(host === 'chaoxing.com' || host.endsWith('.chaoxing.com') ||
      host === 'xuexitong.com' || host.endsWith('.xuexitong.com'))) {
      return;
    }
    if (/^passport\d*\./.test(host) && /\/(m?login|login|enroll|v5\/|views\/error)/i.test(url)) {
      // 仍停留在官方登录/注册页，说明尚未登录成功。
      return;
    }
    if (this.chaoxingService === undefined) {
      this.chaoxingService = new ChaoxingService();
    }
    this.webLoginAdopting = true;
    this.webLoginBusy = true;
    this.webLoginMessage = '检测到已离开登录页，正在确认学习通登录态…';
    try {
      const entries: BrowserCookieEntry[] = await this.collectWebCookies();
      const adopted: boolean = entries.length > 0 && await this.chaoxingService.adoptBrowserCookies(entries);
      if (!adopted) {
        this.webLoginMessage = '尚未确认登录成功。若页面显示验证码或验证步骤，请先在官方页面完成；完成后会自动重试确认。';
        return;
      }
      this.stopWebLoginWatch();
      this.showWebLoginPanel = false;
      // 保留 WebView Cookie 罐：后续打开任务点及 HTTP 鉴权回捞（cxSyncFromWeb）可直接复用，
      // 仅在用户主动断开连接时清理 WebView Cookie。
      this.chaoxingStatus = '已连接';
      this.chaoxingMessage = '已通过学习通官方登录页完成登录，将读取当前账号可见的全部课程和任务。';
      void this.persistSessionForBackground();
      this.startForegroundAutoSync();
      this.toast('学习通连接成功');
      this.navigateHomeAfterLogin();
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '确认登录态失败';
      this.webLoginMessage = `确认登录态时出错：${message}。可点击右上角“我已登录”重试，或关闭后改用其他登录方式。`;
    } finally {
      this.webLoginAdopting = false;
      this.webLoginBusy = false;
    }
  }

  private async pollChaoxingQr(): Promise<void> {
    if (this.qrPollBusy || this.chaoxingService === undefined || this.qrPollTimer < 0) {
      return;
    }
    this.qrPollBusy = true;
    try {
      const result: ChaoxingPollResult = await this.chaoxingService.pollQrLogin();
      this.chaoxingMessage = result.message;
      if (result.state === 'scanned') {
        this.chaoxingStatus = '已扫码';
      } else if (result.state === 'confirmed') {
        this.stopQrPolling();
        this.chaoxingStatus = '已连接';
        this.showQrPanel = false;
        this.qrPixelMap = undefined;
        void this.persistSessionForBackground();
        this.startForegroundAutoSync();
        this.seedWebViewCookies();
        this.toast('学习通连接成功');
        this.navigateHomeAfterLogin();
      } else if (result.state === 'cancelled' || result.state === 'expired') {
        this.stopQrPolling();
        this.chaoxingStatus = result.state === 'expired' ? '二维码已过期' : '扫码已取消';
        this.qrPixelMap = undefined; // 旧二维码已失效，提示用户点“重新生成”。
      } else if (result.state === 'busy') {
        // 有其他学习通请求占用中：保持轮询，不改变状态文案。
      }
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '扫码状态查询失败';
      this.chaoxingMessage = message;
      if (/HTTP 403|HTTP 429|\b9010\b|人机验证|安全验证|访问频率限制|请求过于频繁/.test(message)) {
        this.chaoxingStatus = '平台限制访问';
        this.stopQrPolling();
      }
    } finally {
      this.qrPollBusy = false;
    }
  }

  /** 登录成功后关闭所有登录/设置浮层并回到首页卡包，随即自动开始同步。 */
  private navigateHomeAfterLogin(): void {
    this.showWebLoginPanel = false;
    this.showPwdPanel = false;
    this.showQrPanel = false;
    this.showSettingsSheet = false;
    this.showQuickAddSheet = false;
    this.activeView = 0;
    this.cardExpanded = false;
    setTimeout(() => {
      if (this.chaoxingService !== undefined && this.chaoxingService.isConnected() && !this.chaoxingBusy) {
        void this.syncChaoxingTasks(false);
      }
    }, 180);
  }

  private hostOfUrl(url: string): string {
    const m: RegExpMatchArray | null = url.match(/^https?:\/\/([^/:?#]+)/i);
    return m !== null && m[1] !== undefined ? m[1].toLowerCase() : '';
  }

  private finishBgWebFetch(res: WebTransportResponse | undefined): void {
    const resolver = this.bgWebResolver;
    this.bgWebResolver = undefined;
    this.bgWebMode = '';
    if (this.bgWebTimer >= 0) {
      clearTimeout(this.bgWebTimer);
      this.bgWebTimer = -1;
    }
    if (this.bgWebSettleTimer >= 0) {
      clearTimeout(this.bgWebSettleTimer);
      this.bgWebSettleTimer = -1;
    }
    if (res !== undefined && res.ok) {
      try {
        webview.WebCookieManager.saveCookieAsync();
      } catch (_err) {
        // Ignore
      }
    }
    if (resolver !== undefined) {
      resolver(res);
    }
  }

  private async runArkWebSameOriginPost(): Promise<void> {
    if (this.bgWebResolver === undefined) {
      return;
    }
    const targetUrl: string = this.bgWebPostUrl;
    const body: string = this.bgWebPostBody;
    const kickoffJs: string = `(function(){window.__cdwlPost=null;fetch(${JSON.stringify(targetUrl)},{method:'POST',credentials:'include',headers:{'Accept':'application/json, text/plain, */*','Content-Type':'application/x-www-form-urlencoded; charset=UTF-8','X-Requested-With':'XMLHttpRequest'},body:${JSON.stringify(body)}}).then(function(r){var s=r.status,u=r.url||${JSON.stringify(targetUrl)};return r.text().then(function(t){window.__cdwlPost=JSON.stringify({ok:true,status:s,url:u,body:t});});}).catch(function(e){window.__cdwlPost=JSON.stringify({ok:false,status:0,url:${JSON.stringify(targetUrl)},body:'',err:String(e)});});return '1';})()`;
    try {
      await this.bgWebController.runJavaScript(kickoffJs);
    } catch (_err) {
      this.finishBgWebFetch(undefined);
      return;
    }
    for (let i = 0; i < 120; i += 1) {
      if (this.bgWebResolver === undefined) {
        return;
      }
      await new Promise<void>((r) => setTimeout(r, 70));
      try {
        const raw: string = await this.bgWebController.runJavaScript('(function(){var v=window.__cdwlPost;if(v){window.__cdwlPost=null;return v;}return "";})()');
        if (typeof raw === 'string' && raw.length > 4 && raw !== '""') {
          let decoded: string = raw;
          if (decoded.startsWith('"')) {
            decoded = JSON.parse(decoded) as string;
          }
          const parsed: Record<string, Object> = JSON.parse(decoded) as Record<string, Object>;
          const okVal: boolean = parsed['ok'] === true;
          const stVal: number = typeof parsed['status'] === 'number' ? parsed['status'] as number : 200;
          const uVal: string = typeof parsed['url'] === 'string' ? parsed['url'] as string : targetUrl;
          const bVal: string = typeof parsed['body'] === 'string' ? parsed['body'] as string : '';
          this.finishBgWebFetch(okVal ? { ok: true, statusCode: stVal, finalUrl: uVal, bodyText: bVal } : undefined);
          return;
        }
      } catch (_err) {
        // Keep polling until timeout
      }
    }
    this.finishBgWebFetch(undefined);
  }

  private scheduleBgWebSettle(finishedUrl: string): void {
    this.bgWebCurrentUrl = finishedUrl;
    if (this.bgWebResolver === undefined) {
      return;
    }
    if (this.bgWebSettleTimer >= 0) {
      clearTimeout(this.bgWebSettleTimer);
    }
    this.bgWebSettleTimer = setTimeout(() => {
      this.bgWebSettleTimer = -1;
      if (this.bgWebResolver === undefined) {
        return;
      }
      if (this.bgWebMode === 'POST_PREP') {
        const targetHost: string = this.hostOfUrl(this.bgWebPostUrl);
        const landedHost: string = this.hostOfUrl(finishedUrl);
        if (targetHost.length > 0 && targetHost === landedHost) {
          this.bgWebMode = '';
          void this.runArkWebSameOriginPost();
          return;
        }
        // Redirected off-origin (e.g. passport2 login or 9010 verify) — return landed page instead of CORS error
        this.bgWebMode = 'GET';
      }
      if (this.bgWebMode !== 'GET') {
        return;
      }
      const js: string = `(function(){try{var ct=String(document.contentType||'');var b=(ct.indexOf('json')>=0||(document.body&&document.body.children.length===1&&document.body.children[0].tagName==='PRE'))?(document.body?document.body.innerText:''):(document.documentElement?document.documentElement.outerHTML:'');return JSON.stringify({url:String(location.href||''),body:b});}catch(e){return '';}})()`;
      this.bgWebController.runJavaScript(js).then((raw: string) => {
        if (this.bgWebResolver === undefined) {
          return;
        }
        let finalUrl: string = finishedUrl;
        let bodyText: string = '';
        try {
          if (typeof raw === 'string' && raw.length > 2 && raw !== '""') {
            const decoded: string = raw.startsWith('"') ? (JSON.parse(raw) as string) : raw;
            const obj: Record<string, Object> = JSON.parse(decoded) as Record<string, Object>;
            if (typeof obj['url'] === 'string' && (obj['url'] as string).length > 0) {
              finalUrl = obj['url'] as string;
            }
            if (typeof obj['body'] === 'string') {
              bodyText = obj['body'] as string;
            }
          }
        } catch (_err) {
          // Ignore parse issue
        }
        this.finishBgWebFetch({ ok: true, statusCode: this.bgWebStatus, finalUrl: finalUrl, bodyText: bodyText });
      }).catch(() => {
        this.finishBgWebFetch(undefined);
      });
    }, 220);
  }

  private runArkWebFetch(url: string, method: string, body: string, referer: string): Promise<WebTransportResponse | undefined> {
    if (!this.bgWebReady || this.showWebLoginPanel || this.bgWebResolver !== undefined) {
      return Promise.resolve(undefined);
    }
    return new Promise<WebTransportResponse | undefined>((resolve) => {
      this.bgWebResolver = resolve;
      this.bgWebStatus = 200;
      this.bgWebTimer = setTimeout(() => {
        this.finishBgWebFetch(undefined);
      }, 15000);
      try {
        webview.WebCookieManager.putAcceptCookieEnabled(true);
        this.ensureWebViewAuthCookies();
      } catch (_err) {
        // Ignore
      }
      if (method === 'POST') {
        this.bgWebPostUrl = url;
        this.bgWebPostBody = body;
        const targetHost: string = this.hostOfUrl(url);
        const curHost: string = this.hostOfUrl(this.bgWebCurrentUrl);
        if (targetHost.length > 0 && targetHost === curHost) {
          this.bgWebMode = '';
          void this.runArkWebSameOriginPost();
        } else {
          this.bgWebMode = 'POST_PREP';
          const prepUrl: string = (referer.startsWith('https://') && this.hostOfUrl(referer) === targetHost)
            ? referer : `https://${targetHost}/`;
          try {
            this.bgWebController.loadUrl(prepUrl);
          } catch (_err) {
            this.finishBgWebFetch(undefined);
          }
        }
      } else {
        this.bgWebMode = 'GET';
        try {
          if (referer.length > 0) {
            this.bgWebController.loadUrl(url, [{ headerKey: 'Referer', headerValue: referer }]);
          } else {
            this.bgWebController.loadUrl(url);
          }
        } catch (_err) {
          this.finishBgWebFetch(undefined);
        }
      }
    });
  }

  private async syncChaoxingTasks(silent: boolean = false): Promise<void> {
    if (this.chaoxingBusy || this.chaoxingService === undefined || !this.chaoxingService.isConnected()) {
      if (!silent) {
        this.toast('请先连接学习通账号');
      }
      return;
    }
    if (!silent && this.lastManualChaoxingSyncAt > 0 && Date.now() - this.lastManualChaoxingSyncAt < 90000) {
      this.toast('检查得太频繁了，请约 90 秒后再重新检查');
      return;
    }
    this.chaoxingBusy = true;
    this.syncProgressText = silent ? '静默同步学习通中…' : '正在连接学习通…';
    this.syncProgressPct = 8;
    this.chaoxingStatus = silent ? '静默同步中' : '正在同步';
    if (!silent) {
      this.lastManualChaoxingSyncAt = Date.now();
    }
    try {
      // First merge any extension result into the latest local state before starting a new request.
      if (this.hostContext !== undefined) {
        const diskState: AppState = LocalStore.consumePendingSync(this.hostContext,
          LocalStore.load(this.hostContext));
        if (diskState.updatedAt !== this.state.updatedAt) {
          this.state = diskState;
        }
      }
      // Option A: Bind same-kernel ArkWeb transport before syncing so TLS/HTTP2/CookieManager match 9010 verify
      this.chaoxingService.setWebTransport((url: string, method: string, body: string, referer: string) =>
        this.runArkWebFetch(url, method, body, referer));
      // Account-wide sync: read every course visible to the authenticated account.
      let result: ChaoxingSyncResult = await this.chaoxingService.syncTasks(
        0, this.state.chaoxingRest, !silent, (msg: string) => { this.updateSyncProgress(msg); });
      // 若 HTTP 罐子报鉴权失效，先从 WebView Cookie 罐回捞一次并重试（对齐双罐同步策略），避免误判掉线。
      if (result.authExpired) {
        try {
          const webEntries: BrowserCookieEntry[] = await this.collectWebCookies();
          if (webEntries.length > 0 && await this.chaoxingService.adoptBrowserCookies(webEntries)) {
            result = await this.chaoxingService.syncTasks(
              0, this.state.chaoxingRest, !silent, (msg: string) => { this.updateSyncProgress(msg); });
          }
        } catch (recoverError) {
          hilog.warn(0x0000, 'ChadianLocal', 'webview cookie recovery failed: %{public}s', JSON.stringify(recoverError));
        }
      }
      const inCooldown: boolean = result.busyUntil > Date.now();
      const merged = mergeChaoxingTasks(this.state.tasks, result.tasks,
        this.state.settings.ignoredTaskIds, result.complete, result.scannedCourseKeys);
      this.state.chaoxingRest = cloneRestMap(result.rest);
      if (result.notices.length > 0) {
        this.state.chaoxingNotices = cloneNotices(result.notices);
      }
      const settings: AppSettings = cloneSettings(this.state.settings);
      settings.lastSyncAt = new Date().toISOString();
      settings.lastSyncSummary = inCooldown
        ? (result.errors.length > 0 ? result.errors[0] : '学习通处于限流冷静期，已保留本地任务')
        : (result.authExpired
          ? '学习通登录态已失效，请重新连接学习通'
          : (`读取 ${result.courseCount} 门课程，获取 ${result.tasks.length} 项任务` +
            (result.readCourses < result.courseCount ? `，完整读取 ${result.readCourses} 门` : '') +
            (result.blocked ? '，需完成安全验证' : '') +
            (result.skippedCourses > 0 ? `，跳过结课 ${result.skippedCourses} 门` : '') +
            (result.notices.length > 0 ? `，收件箱 ${result.notices.length} 条` : '') +
            (result.errors.length > 0 ? `，${result.errors.length} 项局部异常` : '')));
      if (result.blocked && !inCooldown && !result.authExpired && result.courseCount === 0) {
        settings.lastSyncSummary = '课程列表尚未返回，请先完成学习通安全验证。已保留本机任务。';
      }
      this.applyState(merged.tasks, settings);
      const reminder: ReminderService | undefined = this.reminderService;
      if (reminder !== undefined && merged.newlyAdded.length > 0) {
        await reminder.notifyNewItems(merged.newlyAdded, settings);
      }
      this.chaoxingStatus = result.authExpired ? '需要重新登录' :
        (inCooldown ? '限流冷静中' :
          (result.blocked ? '平台限制访问' :
            (result.errors.length > 0 ? '部分同步' :
              (result.complete ? (silent ? '自动同步完成' : '同步完成') : '读取不完整'))));
      this.chaoxingMessage = settings.lastSyncSummary +
        (result.blocked && !inCooldown ? '。已保留已读取的任务，其余课程稍后重试或点“去完成安全验证”。' : '') +
        (!inCooldown && !result.authExpired && result.errors.length > 0 ? '。' + result.errors.slice(0, 3).join('；') : '。');
      if (!silent) {
        this.toast(`${this.chaoxingStatus}${merged.newlyAdded.length > 0 ? `，新增 ${merged.newlyAdded.length} 项` : ''}`);
      }
      if (result.blocked && !inCooldown && !silent && !this.showWebLoginPanel && !this.webLoginBusy) {
        // 手动同步被安全验证拦截（非纯 202 冷静期）：直接打开官方验证页，用户完成验证后自动继续同步。
        this.openSecurityVerifyPage();
      }
      if (this.state.settings.rememberLoginForAutoSync && this.chaoxingService.isConnected()) {
        await SessionVault.save(this.chaoxingService.getSessionSnapshot());
      }
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '学习通同步失败';
      this.chaoxingStatus = '同步失败';
      this.chaoxingMessage = message;
      if (!silent) {
        this.toast(message.length > 48 ? message.substring(0, 48) + '…' : message);
      }
      const settings: AppSettings = cloneSettings(this.state.settings);
      settings.lastSyncAt = new Date().toISOString();
      settings.lastSyncSummary = `同步失败：${message.substring(0, 160)}`;
      this.applyState(this.state.tasks, settings, false);
    } finally {
      this.chaoxingBusy = false;
      this.syncProgressText = '';
      this.syncProgressPct = 0;
    }
  }

  private disconnectChaoxing(): void {
    this.stopQrPolling();
    if (this.chaoxingService !== undefined) {
      this.chaoxingService.disconnect();
    }
    try {
      webview.WebCookieManager.clearAllCookiesSync();
    } catch (error) {
      // 忽略清理异常。
    }
    void SessionVault.clear();
    const stoppedSettings: AppSettings = cloneSettings(this.state.settings);
    stoppedSettings.rememberLoginForAutoSync = false;
    this.commitSettings(stoppedSettings);
    AutoSyncScheduler.configure(stoppedSettings);
    if (this.autoSyncTimer >= 0) {
      clearInterval(this.autoSyncTimer);
      this.autoSyncTimer = -1;
    }
    this.showQrPanel = false;
    this.qrPixelMap = undefined;
    this.showPwdPanel = false;
    this.pwdAccount = '';
    this.pwdPassword = '';
    this.smsCode = '';
    this.pwdError = '';
    this.stopSmsCountdown();
    if (this.showWebLoginPanel) {
      this.closeWebLogin();
    }
    this.chaoxingStatus = '未连接';
    this.chaoxingMessage = '已清除当前进程中的学习通会话。任务数据仍保留在本机。';
  }

  private openNewTask(taskType: string = ''): void {
    const task: TaskItem = emptyTask();
    if (taskType.length > 0) {
      task.type = taskType;
    }
    task.semester = this.effectiveSemester() !== 'all' ? this.effectiveSemester() : '';
    this.editorTask = task;
    this.editorIsNew = true;
    this.showEditor = true;
  }

  private openEditTask(task: TaskItem): void {
    this.editorTask = task;
    this.editorIsNew = false;
    this.showEditor = true;
  }

  private saveTaskFromEditor(task: TaskItem): void {
    const tasks: TaskItem[] = upsertTask(this.state.tasks, task);
    const wasNew: boolean = this.editorIsNew;
    this.showEditor = false;
    this.applyState(tasks, this.state.settings);
    this.toast(wasNew ? '已添加任务' : '已保存修改');
  }

  private isValidTaskLink(value: string): boolean {
    const link: string = value.trim();
    if (link.length === 0) {
      return false;
    }
    if (!/^[a-zA-Z][a-zA-Z0-9+.-]*:[^\s]+$/.test(link) || /^(javascript|data|file):/i.test(link)) {
      return false;
    }
    return true;
  }

  /**
   * 旧版本同步的任务没有保存链接（sourceUrl/webUrl 为空）。
   * 这里用任务自身携带的来源信息，按学习通真实页面地址推导一个“最接近该任务”的官方页面：
   * - 考试：学习通考试列表页（考试详情由列表页内跳转）；
   * - 作业/章节：该课程的课程页（courseid/clazzid 来自 courseKey）。
   * 推导结果只在点击时使用，不写回任务数据；重新同步后会被真实任务点地址替换。
   */
  private fallbackChaoxingUrl(task: TaskItem): string {
    if (task.sourceKind === 'exam' || task.type === '考试') {
      return 'https://mooc1-api.chaoxing.com/exam-ans/exam/test/examcode/examlist';
    }
    const parts: string[] = task.courseKey.split(':');
    if (parts.length >= 2 && parts[0].length > 0 && parts[1].length > 0) {
      return 'https://mooc1.chaoxing.com/visit/stucoursemiddle?courseid=' + encodeURIComponent(parts[0]) +
        '&clazzid=' + encodeURIComponent(parts[1]) + '&ismooc2=1&v=2';
    }
    return '';
  }

  /**
   * 点击学习通任务：在应用内直接打开该任务对应的学习通官方页面
   * （作业 = 作业详情页，章节 = 该课程章节/任务点页，考试 = 考试详情页），
   * 复用内存会话 Cookie。旧任务没有链接时，按 courseKey 推导该课程的官方页面再打开；
   * 仍无法推导时才退回“打开”（本地 App 优先）。
   */
  private openChaoxingTaskPoint(task: TaskItem): void {
    if (this.chaoxingService === undefined || !this.chaoxingService.isConnected()) {
      this.toast('请先连接学习通账号，再跳转到对应任务点');
      return;
    }
    let target: string = '';
    for (const value of [task.webUrl, task.sourceUrl]) {
      const link: string = value.trim();
      if (/^https?:\/\//i.test(link) && this.isChaoxingHost(link)) {
        target = link;
        break;
      }
    }
    if (target.length === 0) {
      target = this.fallbackChaoxingUrl(task);
    }
    if (target.length === 0) {
      void this.openTaskLink(task);
      return;
    }
    if (this.webLoginBusy || this.webLoginAdopting) {
      return;
    }
    this.stopQrPolling();
    this.showQrPanel = false;
    this.qrPixelMap = undefined;
    this.closePasswordLogin();
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.clearAllCookiesSync();
    } catch (error) {
      hilog.warn(0x0000, 'ChadianLocal', 'reset webview cookies failed: %{public}s', JSON.stringify(error));
    }
    this.seedWebViewCookies();
    this.webLoginVerifyMode = false;
    this.webLoginTaskMode = true;
    this.webLoginTitle = task.title;
    this.webLoginProgress = 0;
    this.webLoginBusy = false;
    this.webLoginMessage = '正在打开学习通任务页面…';
    this.webLoginUrl = target;
    this.showWebLoginPanel = true;
  }

  /** 任务主点击：学习通任务直达对应任务点，其余任务走“打开”（本地 App 优先）。 */
  private unreadNoticeCount(): number {
    let count: number = 0;
    for (const item of this.state.chaoxingNotices) {
      const key: string = item.id.length > 0 ? item.id : item.title;
      if (item.unread && this.state.chaoxingMailSeen.indexOf(key) < 0) {
        count += 1;
      }
    }
    return count;
  }

  private markNoticesSeen(): void {
    const seen: string[] = this.state.chaoxingMailSeen.slice();
    for (const item of this.state.chaoxingNotices) {
      const key: string = item.id.length > 0 ? item.id : item.title;
      if (key.length > 0 && seen.indexOf(key) < 0) {
        seen.push(key);
      }
    }
    this.state.chaoxingMailSeen = seen.slice(Math.max(0, seen.length - 300));
    this.applyState(this.state.tasks, this.state.settings, false);
  }

  private openChaoxingNotice(notice: ChaoxingNoticeItem): void {
    this.markNoticesSeen();
    if (notice.url.length === 0) {
      this.toast(notice.title);
      return;
    }
    const fake: TaskItem = emptyTask();
    fake.source = 'chaoxing';
    fake.title = notice.title;
    fake.webUrl = notice.url;
    fake.sourceUrl = notice.url;
    fake.sourceKind = 'notice';
    fake.type = '通知';
    this.openChaoxingTaskPoint(fake);
  }

  private openChaoxingHome(): void {
    const fake: TaskItem = emptyTask();
    fake.source = 'chaoxing';
    fake.title = '学习通';
    fake.webUrl = 'https://mooc2-ans.chaoxing.com/mooc2-ans/visit/interaction';
    fake.sourceUrl = fake.webUrl;
    this.openChaoxingTaskPoint(fake);
  }

  private collapseTask(id: string): void {
    if (this.collapsedTaskIds.indexOf(id) < 0) {
      this.collapsedTaskIds = this.collapsedTaskIds.concat([id]);
    }
  }

  private openTaskPrimary(task: TaskItem): void {
    if (task.source === 'chaoxing') {
      this.openChaoxingTaskPoint(task);
      return;
    }
    void this.openTaskLink(task);
  }

  /**
   * 打开任务链接：优先本地 App，其次系统浏览器。
   * 1) 显式 App 深链（appLink）先直接尝试打开本地 App；
   * 2) 网页链接先用 App Linking 模式尝试本地 App，失败再交给浏览器打开官网页面；
   * 3) 学习通任务没有链接时，退回浏览器打开学习通官网。
   */
  private async openTaskLink(task: TaskItem): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.hostContext;
    if (context === undefined) {
      this.toast('当前页面无法调用系统链接服务');
      return;
    }
    const appLinks: string[] = [];
    const webLinks: string[] = [];
    for (const value of [task.appLink, task.webUrl, task.sourceUrl]) {
      const link: string = value.trim();
      if (!this.isValidTaskLink(link)) {
        continue;
      }
      const isWeb: boolean = /^https?:\/\//i.test(link);
      const bucket: string[] = isWeb ? webLinks : appLinks;
      if (bucket.indexOf(link) < 0) {
        bucket.push(link);
      }
    }
    // 学习通任务：本机装有学习通 App 时，优先用其官方 scheme 打开本地 App。
    if (task.source === 'chaoxing') {
      const cxApp: string = 'cxstudy://com.xuexitong.study/lauchApp';
      if (appLinks.indexOf(cxApp) < 0) {
        appLinks.unshift(cxApp);
      }
    }
    // 1) 显式深链：直接交给本地 App。
    for (const link of appLinks) {
      try {
        await context.openLink(link, { appLinkingOnly: false, hideFailureTipDialog: true });
        this.toast('已用本地 App 打开');
        return;
      } catch (error) {
        hilog.warn(0x0000, 'ChadianLocal', 'app link failed: %{public}s', JSON.stringify(error));
      }
    }
    // 2) 网页链接：先尝试本地 App（App Linking），没有再交给浏览器。
    for (const link of webLinks) {
      try {
        await context.openLink(link, { appLinkingOnly: true, hideFailureTipDialog: true });
        this.toast('已用本地 App 打开');
        return;
      } catch (error) {
        // 本地没有支持该链接的 App，继续用浏览器打开。
      }
      try {
        await context.openLink(link);
        this.toast('已在浏览器打开');
        return;
      } catch (error) {
        hilog.warn(0x0000, 'ChadianLocal', 'browser link failed: %{public}s', JSON.stringify(error));
      }
    }
    // 3) 学习通任务缺少链接时，退回浏览器打开学习通官网。
    if (task.source === 'chaoxing') {
      try {
        await context.openLink('https://i.chaoxing.com/base');
        this.toast('已在浏览器打开学习通官网');
        return;
      } catch (error) {
        hilog.warn(0x0000, 'ChadianLocal', 'official site link failed: %{public}s', JSON.stringify(error));
      }
    }
    this.toast('该任务没有可打开的有效链接');
  }

  private toggleSelectedTask(id: string): void {
    const next: string[] = this.selectedTaskIds.slice();
    const index: number = next.indexOf(id);
    if (index >= 0) {
      next.splice(index, 1);
    } else {
      next.push(id);
    }
    this.selectedTaskIds = next;
  }

  private selectAllVisibleTasks(): void {
    const ids: string[] = [];
    for (const task of this.visibleTasks()) {
      ids.push(task.id);
    }
    this.selectedTaskIds = ids;
    this.toast(`已选择 ${ids.length} 项`);
  }

  private cancelTaskSelection(): void {
    this.selectMode = false;
    this.selectedTaskIds = [];
  }

  private confirmBatchDelete(): void {
    const ids: string[] = this.selectedTaskIds.slice();
    if (ids.length === 0) {
      this.toast('请先选择任务');
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '批量删除任务',
      message: `确定删除选中的 ${ids.length} 项任务吗？学习通任务会加入本机忽略列表，普通同步不会立即重新导入。`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: '#D56470',
        action: () => {
          const idSet: string[] = ids;
          const remaining: TaskItem[] = [];
          const settings: AppSettings = cloneSettings(this.state.settings);
          let removed: number = 0;
          for (const task of this.state.tasks) {
            if (idSet.indexOf(task.id) >= 0) {
              removed += 1;
              if (task.source === 'chaoxing') {
                for (const ignoredKey of ignoredKeysForTask(task)) {
                  if (settings.ignoredTaskIds.indexOf(ignoredKey) < 0) {
                    settings.ignoredTaskIds.push(ignoredKey);
                  }
                }
              }
            } else {
              remaining.push(task);
            }
          }
          if (settings.ignoredTaskIds.length > 5000) {
            settings.ignoredTaskIds = settings.ignoredTaskIds.slice(settings.ignoredTaskIds.length - 5000);
          }
          this.cancelTaskSelection();
          this.applyState(remaining, settings);
          this.toast(`已删除 ${removed} 项任务`);
        }
      }
    });
  }

  private confirmFactoryReset(): void {
    this.getUIContext().showAlertDialog({
      title: '恢复出厂设置',
      message: '这会清空本机全部任务、每日进度、筛选条件和学习通连接配置。操作不可撤销。建议先导出 JSON 备份。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '继续',
        fontColor: '#D56470',
        action: () => {
          this.getUIContext().showAlertDialog({
            title: '最终确认',
            message: '确定清空这台设备中的全部「差点忘了」数据并恢复默认设置吗？',
            primaryButton: {
              value: '保留数据',
              action: () => {
              }
            },
            secondaryButton: {
              value: '确认恢复',
              fontColor: '#D56470',
              action: () => {
                this.disconnectChaoxing();
                this.cancelTaskSelection();
                this.quickFilter = 'all';
                this.kindFilter = 'all';
                this.searchText = '';
                this.sortMode = 'due';
                            this.filterSemester = 'all';
                const reset: AppState = defaultState();
                this.applyState(reset.tasks, reset.settings);
                this.activeView = 0;
                this.toast('已恢复默认设置，本机数据已清空');
              }
            }
          });
        }
      }
    });
  }

  private clearIgnoredChaoxingTasks(): void {
    const settings: AppSettings = cloneSettings(this.state.settings);
    const count: number = settings.ignoredTaskIds.length;
    if (count === 0) {
      this.toast('当前没有被忽略的学习通任务');
      return;
    }
    settings.ignoredTaskIds = [];
    this.commitSettings(settings);
    this.toast(`已恢复 ${count} 个任务的导入权限，请重新同步`);
  }

  private deleteTaskById(id: string): void {
    const prevTasks: TaskItem[] = this.state.tasks.slice();
    const prevSettings: AppSettings = cloneSettings(this.state.settings);
    const tasks: TaskItem[] = [];
    let deleted: TaskItem | undefined = undefined;
    for (const item of this.state.tasks) {
      if (item.id !== id) {
        tasks.push(item);
      } else {
        deleted = item;
      }
    }
    const settings: AppSettings = cloneSettings(this.state.settings);
    if (deleted !== undefined && deleted.source === 'chaoxing') {
      for (const ignoredKey of ignoredKeysForTask(deleted)) {
        if (settings.ignoredTaskIds.indexOf(ignoredKey) < 0) {
          settings.ignoredTaskIds.push(ignoredKey);
        }
      }
      if (settings.ignoredTaskIds.length > 5000) {
        settings.ignoredTaskIds = settings.ignoredTaskIds.slice(settings.ignoredTaskIds.length - 5000);
      }
    }
    this.showEditor = false;
    this.applyState(tasks, settings);
    if (deleted !== undefined) {
      this.showUndoBanner(`已删除「${deleted.title}」`, prevTasks, prevSettings);
    }
  }
  private toggleTask(id: string): void {
    const prevTasks: TaskItem[] = this.state.tasks.slice();
    const prevSettings: AppSettings = cloneSettings(this.state.settings);
    const tasks: TaskItem[] = [];
    let doneNow: boolean = false;
    let toggledTitle: string = '';
    for (const item of this.state.tasks) {
      if (item.id === id) {
        const wasDone: boolean = isTaskDone(item);
        const next: TaskItem = {
          id: item.id,
          title: item.title,
          course: item.course,
          type: item.type,
          semester: item.semester,
          courseKey: item.courseKey,
          dueAt: item.dueAt,
          startAt: item.startAt,
          publishedAt: item.publishedAt,
          progress: !wasDone ? 100 : (item.progress >= 100 ? 60 : item.progress),
          done: !wasDone,
          note: item.note,
          source: item.source,
          sourceKind: item.sourceKind,
          sourceId: item.sourceId,
          sourceStatus: item.sourceStatus,
          sourceUrl: item.sourceUrl,
          webUrl: item.webUrl,
          appLink: item.appLink,
          manualOverride: item.source === 'chaoxing' ? true : item.manualOverride,
          createdAt: item.createdAt,
          updatedAt: new Date().toISOString()
        };
        doneNow = next.done;
        toggledTitle = next.title;
        tasks.push(next);
      } else {
        tasks.push(item);
      }
    }
    this.applyState(tasks, this.state.settings);
    this.showUndoBanner(doneNow ? `已完成「${toggledTitle}」` : `已恢复待办「${toggledTitle}」`, prevTasks, prevSettings);
  }
  private async exportBackup(): Promise<void> {
    if (this.hostContext === undefined || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const backupSettings: AppSettings = cloneSettings(this.state.settings);
      // Credentials live only in AssetStoreKit and are never portable in a JSON backup.
      backupSettings.rememberLoginForAutoSync = false;
      // Calendar export markers are device-local: a restored backup may target a different calendar.
      backupSettings.calendarExportedTaskKeys = [];
      const exportState: AppState = {
        version: APP_STATE_VERSION,
        tasks: this.state.tasks,
        settings: backupSettings,
        dailyLogs: this.state.dailyLogs,
        updatedAt: new Date().toISOString(),
        exportedAt: new Date().toISOString(),
        chaoxingRest: cloneRestMap(this.state.chaoxingRest),
        chaoxingNotices: cloneNotices(this.state.chaoxingNotices),
        chaoxingMailSeen: this.state.chaoxingMailSeen.slice()
      };
      const result: string = await BackupService.save(this.hostContext, exportState);
      if (result === 'saved') {
        this.toast('备份文件已保存');
      }
    } catch (error) {
      const message: string = (error as Error).message;
      this.toast(message.length > 0 ? message : '导出失败，请重试');
    }
    this.busy = false;
  }

  private async importBackup(): Promise<void> {
    if (this.hostContext === undefined || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const text: string = await BackupService.pick(this.hostContext);
      if (text.length === 0) {
        this.busy = false;
        return;
      }
      let imported: AppState = defaultState();
      try {
        imported = normalizeState(JSON.parse(text) as AppState);
      } catch (error) {
        this.toast('备份文件格式不正确');
        this.busy = false;
        return;
      }
      const taskCount: number = imported.tasks.length;
      const currentCount: number = this.state.tasks.length;
      const next: AppState = imported;
      this.getUIContext().showAlertDialog({
        title: '导入备份',
        message: '将用备份中的 ' + taskCount + ' 项任务替换本机现有的 ' + currentCount + ' 项任务，设置与提醒也会一并恢复。确定继续吗？',
        primaryButton: {
          value: '取消',
          action: () => {
          }
        },
        secondaryButton: {
          value: '导入',
          fontColor: Palette.accent,
          action: () => {
            this.applyImportedState(next);
          }
        }
      });
    } catch (error) {
      const message: string = (error as Error).message;
      this.toast(message.length > 0 ? message : '读取备份失败');
    }
    this.busy = false;
  }

  private applyImportedState(imported: AppState): void {
    // Backups intentionally exclude authentication cookies. Drop the current session
    // so imported institution metadata cannot appear connected to a different account.
    this.disconnectChaoxing();
    this.resetFilters();
    const importedSettings: AppSettings = cloneSettings(imported.settings);
    // An imported backup has no session secret; it must never enable a phantom background login.
    importedSettings.rememberLoginForAutoSync = false;
    importedSettings.calendarExportedTaskKeys = [];
    this.syncIntervalInput = String(importedSettings.syncIntervalMinutes);
    this.deadlineCustomInput = String(importedSettings.reminderLeadMinutes);
    this.calendarReminderInput = String(importedSettings.calendarReminderMinutes);
    this.state.chaoxingRest = cloneRestMap(imported.chaoxingRest);
    this.state.chaoxingNotices = cloneNotices(imported.chaoxingNotices);
    this.state.chaoxingMailSeen = imported.chaoxingMailSeen.slice();
    this.applyState(imported.tasks, importedSettings, false);
    AutoSyncScheduler.configure(importedSettings);
    this.scheduleRemindersSoon(false);
    this.toast('已导入 ' + imported.tasks.length + ' 项任务');
  }


  // ==================== Google Wallet Architecture & Interaction Helpers ====================

  private applyThemeMode(mode: string): void {
    if (this.hostContext === undefined) {
      return;
    }
    try {
      const appCtx = this.hostContext.getApplicationContext();
      if (mode === 'light') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else if (mode === 'dark') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
    } catch (error) {
      hilog.warn(0x0000, 'ChadianLocal', 'applyThemeMode failed: %{public}s', JSON.stringify(error));
    }
  }

  private setThemeMode(mode: string): void {
    const next: AppSettings = cloneSettings(this.state.settings);
    next.themeMode = mode;
    this.commitSettings(next);
    this.applyThemeMode(mode);
  }

  private clearUndoTimer(): void {
    if (this.undoTimer >= 0) {
      clearTimeout(this.undoTimer);
      this.undoTimer = -1;
    }
  }

  private showUndoBanner(message: string, prevTasks: TaskItem[], prevSettings: AppSettings): void {
    this.clearUndoTimer();
    this.undoPrevTasks = prevTasks;
    this.undoPrevSettings = prevSettings;
    this.undoMessage = message;
    this.undoVisible = true;
    this.undoTimer = setTimeout(() => {
      this.dismissUndoBanner();
    }, 5000);
  }

  private dismissUndoBanner(): void {
    this.clearUndoTimer();
    this.undoVisible = false;
    this.undoPrevTasks = undefined;
    this.undoPrevSettings = undefined;
  }

  private performUndo(): void {
    if (this.undoPrevTasks === undefined || this.undoPrevSettings === undefined) {
      this.dismissUndoBanner();
      return;
    }
    const restoreTasks: TaskItem[] = this.undoPrevTasks;
    const restoreSettings: AppSettings = this.undoPrevSettings;
    this.dismissUndoBanner();
    this.applyState(restoreTasks, restoreSettings);
    this.toast('已撤销操作');
  }

  private deferTaskById(id: string): void {
    const prevTasks: TaskItem[] = this.state.tasks.slice();
    const prevSettings: AppSettings = cloneSettings(this.state.settings);
    const tasks: TaskItem[] = [];
    let deferredTitle: string = '';
    for (const item of this.state.tasks) {
      if (item.id === id) {
        const next: TaskItem = deferTaskByDays(item, 1, this.nowMs);
        deferredTitle = next.title;
        tasks.push(next);
      } else {
        tasks.push(item);
      }
    }
    if (deferredTitle.length > 0) {
      this.applyState(tasks, this.state.settings);
      this.showUndoBanner(`已延后 1 天：「${deferredTitle}」`, prevTasks, prevSettings);
    }
  }

  private togglePinById(id: string): void {
    const prevTasks: TaskItem[] = this.state.tasks.slice();
    const prevSettings: AppSettings = cloneSettings(this.state.settings);
    const tasks: TaskItem[] = [];
    let pinnedNow: boolean = false;
    let title: string = '';
    for (const item of this.state.tasks) {
      if (item.id === id) {
        const next: TaskItem = toggleTaskPinned(item, this.nowMs);
        pinnedNow = next.pinned === true;
        title = next.title;
        tasks.push(next);
      } else {
        tasks.push(item);
      }
    }
    if (title.length > 0) {
      this.applyState(tasks, this.state.settings, false);
      this.showUndoBanner(pinnedNow ? `已置顶到首页卡包：「${title}」` : `已取消置顶：「${title}」`, prevTasks, prevSettings);
    }
  }

  private updateTaskProgressById(id: string, progress: number): void {
    const clamped: number = Math.min(100, Math.max(0, Math.round(progress)));
    const tasks: TaskItem[] = [];
    for (const item of this.state.tasks) {
      if (item.id === id) {
        const next: TaskItem = cloneTask(item);
        next.progress = clamped;
        next.done = clamped >= 100;
        if (next.source === 'chaoxing') {
          next.manualOverride = true;
        }
        next.updatedAt = new Date().toISOString();
        tasks.push(next);
      } else {
        tasks.push(item);
      }
    }
    this.applyState(tasks, this.state.settings);
    this.toast(clamped >= 100 ? '已完成任务' : `进度已更新至 ${clamped}%`);
  }

  private boostTaskProgressById(id: string): void {
    for (const item of this.state.tasks) {
      if (item.id === id) {
        const nextProgress: number = Math.min(100, item.progress + 25);
        this.updateTaskProgressById(id, nextProgress);
        return;
      }
    }
  }

  private clearCompletedTasks(): void {
    const prevTasks: TaskItem[] = this.state.tasks.slice();
    const prevSettings: AppSettings = cloneSettings(this.state.settings);
    const remaining: TaskItem[] = [];
    let removedCount: number = 0;
    for (const item of this.state.tasks) {
      if (isTaskDone(item)) {
        removedCount += 1;
      } else {
        remaining.push(item);
      }
    }
    if (removedCount > 0) {
      this.applyState(remaining, this.state.settings);
      this.showUndoBanner(`已清空 ${removedCount} 张已完成票卡`, prevTasks, prevSettings);
    }
  }

  private openPassDetail(task: TaskItem): void {
    this.detailTaskId = task.id;
    this.showPassDetail = true;
  }

  private currentDetailTask(): TaskItem | undefined {
    if (!this.showPassDetail || this.detailTaskId.length === 0) {
      return undefined;
    }
    for (const item of this.state.tasks) {
      if (item.id === this.detailTaskId) {
        return item;
      }
    }
    return undefined;
  }

  private openFocusTimer(task?: TaskItem): void {
    if (task !== undefined) {
      this.focusTaskId = task.id;
      this.focusTaskTitle = task.title;
    } else {
      this.focusTaskId = '';
      this.focusTaskTitle = '自由专注';
    }
    this.showPassDetail = false;
    this.showFocusTimer = true;
  }

  private deckTasks(): TaskItem[] {
    const base: TaskItem[] = this.coreFilteredTasks();
    const scoped: TaskItem[] = this.quickFilter === 'all'
      ? base
      : filterTasks(base, this.quickFilter, '', 'all', this.nowMs, this.state.settings);
    return buildWalletDeckTasks(scoped, this.nowMs, 24);
  }

  private quickFilterTitle(): string {
    if (this.quickFilter === 'today') {
      return '今日到期';
    }
    if (this.quickFilter === 'soon') {
      return '即将截止';
    }
    if (this.quickFilter === 'exam') {
      return '考试日程';
    }
    if (this.quickFilter === 'overdue') {
      return '已逾期';
    }
    if (this.quickFilter === 'pinned') {
      return '已置顶';
    }
    return '';
  }

  private walletFilterCounts(): WalletFilterCounts {
    const scoped: TaskItem[] = filterTasks(
      this.state.tasks,
      'all',
      this.searchText,
      this.effectiveSemester(),
      this.nowMs,
      this.state.settings
    );
    return countWalletFilters(scoped, this.nowMs);
  }

  private unexportedExamCount(): number {
    let count: number = 0;
    const exported: string[] = this.state.settings.calendarExportedTaskKeys;
    for (const task of this.state.tasks) {
      if (task.type === '考试' && (task.startAt.length > 0 || task.dueAt.length > 0)) {
        const key: string = calendarTaskKey(task);
        if (exported.indexOf(key) < 0) {
          count += 1;
        }
      }
    }
    return count;
  }

  private handleWebPrimaryAction(): void {
    if (this.webLoginTaskMode) {
      this.closeWebLogin();
    } else if (this.webLoginVerifyMode) {
      void this.confirmSecurityVerify();
    } else {
      // 仍停留在官方登录页（含滑块/验证码步骤）时，给出明确反馈，避免“点了没反应”。
      const stillOnLogin: boolean = /passport\d*\.(?:chaoxing|xuexitong)\.com\/(?:m?login|login)/i.test(this.webLoginUrl);
      if (stillOnLogin) {
        this.webLoginMessage = '仍停留在官方登录页：请先在上方页面完成登录（含滑块/短信/扫码），页面跳转后再点“我已登录”。';
        return;
      }
      void this.tryAdoptWebSession(this.webLoginUrl);
    }
  }

  private handleWebPageFinished(url: string): void {
    this.webLoginUrl = url;
    if (this.webLoginTaskMode) {
      void this.probeTaskPage();
    } else if (this.webLoginVerifyMode) {
      void this.probeWebVerifyPage();
    } else {
      void this.tryAdoptWebSession(url);
    }
  }

  private handleWebSheetAppear(): void {
    this.stopWebLoginWatch();
    this.webLoginCookiePoll = setInterval(() => {
      if (!this.showWebLoginPanel || this.webLoginBusy || this.webLoginAdopting || this.webLoginUrl.length === 0) {
        return;
      }
      if (this.webLoginTaskMode) {
        return;
      }
      if (this.webLoginVerifyMode) {
        void this.probeWebVerifyPage();
        return;
      }
      if (!this.webLoginUrl.includes('passport2.chaoxing.com/login') &&
        !this.webLoginUrl.includes('passport2.chaoxing.com/mlogin')) {
        void this.tryAdoptWebSession(this.webLoginUrl);
      }
    }, 1800);
  }

  private triggerTabSwitch(targetView: number): void {
    if (this.activeView === targetView) {
      return;
    }
    this.activeView = targetView;
  }

  // ==================== Minimalist Airy Top App Bar ====================

  /** 顶部状态胶囊文案：区分“未连接 / 连接中 / 需验证 / 连接失败”，不再把所有状态都笼统显示成“未连接”。 */
  private statusPillLabel(): string {
    if (this.chaoxingBusy) {
      return '同步中';
    }
    if (this.chaoxingStatus === '平台限制访问' ||
      (this.chaoxingService !== undefined && this.chaoxingService.hasSecurityBlock())) {
      return '需验证';
    }
    if (this.chaoxingStatus === '正在连接' || this.chaoxingStatus === '等待扫码' || this.chaoxingStatus === '已扫码' ||
      this.chaoxingStatus === '正在登录') {
      return '连接中';
    }
    if (this.chaoxingStatus === '连接失败' || this.chaoxingStatus === '需要重新登录' || this.chaoxingStatus === '同步失败') {
      return '重试连接';
    }
    if (this.chaoxingService !== undefined && this.chaoxingService.isConnected()) {
      return '已连接';
    }
    return '未连接';
  }

  private statusPillDotColor(): Resource {
    if (this.chaoxingStatus === '平台限制访问' ||
      (this.chaoxingService !== undefined && this.chaoxingService.hasSecurityBlock())) {
      return Palette.orange;
    }
    if (this.chaoxingStatus === '连接失败' || this.chaoxingStatus === '需要重新登录' || this.chaoxingStatus === '同步失败') {
      return Palette.danger;
    }
    if (this.chaoxingStatus === '正在连接' || this.chaoxingStatus === '等待扫码' || this.chaoxingStatus === '已扫码' ||
      this.chaoxingStatus === '正在登录') {
      return Palette.accent;
    }
    if (this.chaoxingService !== undefined && this.chaoxingService.isConnected()) {
      return Palette.textPrimary;
    }
    return Palette.textMuted;
  }

  private updateSyncProgress(msg: string): void {
    this.syncProgressText = msg;
    if (msg.indexOf('课程列表') >= 0) {
      this.syncProgressPct = 15;
    } else if (msg.indexOf('汇总考试') >= 0) {
      this.syncProgressPct = 28;
    } else if (msg.indexOf('收件箱') >= 0) {
      this.syncProgressPct = 40;
    } else if (msg.indexOf('核对任务') >= 0) {
      this.syncProgressPct = 95;
    } else {
      const m: RegExpMatchArray | null = msg.match(/\((\d+)\/(\d+)\)/);
      if (m !== null) {
        const cur: number = Number(m[1]);
        const total: number = Math.max(1, Number(m[2]));
        this.syncProgressPct = Math.min(92, 40 + Math.round((cur / total) * 52));
      }
    }
  }

  /** 右上角同步按钮点击：正常登录状态下始终直接触发更新同步，不跳转登录页；需安全验证时进验证页；未登录时打开设置页。 */
  private handleStatusPillClick(): void {
    if (this.chaoxingBusy) {
      const tip: string = this.syncProgressText.length > 0 ? this.syncProgressText : '正在同步学习通…';
      this.toast(this.syncProgressPct > 0 ? `${tip} (${this.syncProgressPct}%)` : tip);
      return;
    }
    if (this.chaoxingStatus === '平台限制访问' ||
      (this.chaoxingService !== undefined && this.chaoxingService.hasSecurityBlock())) {
      this.openSecurityVerifyPage();
      return;
    }
    if (this.chaoxingService !== undefined && this.chaoxingService.isConnected()) {
      void this.syncChaoxingTasks(false);
      return;
    }
    this.showSettingsSheet = true;
  }

  @Builder
  buildWalletTopBar() {
    Row({ space: 10 }) {
      // Left circular Liquid Glass orb: '<' Back when card detail is expanded, otherwise Gear Settings
      Stack({ alignContent: Alignment.Center }) {
        Row() {
          if (this.activeView === 0 && this.cardExpanded) {
            Image($r('app.media.ic_chevron_right'))
              .width(17)
              .height(17)
              .fillColor(Palette.textPrimary)
              .rotate({ angle: 180 })
              .transition(liquidIconSwapTransition())
          } else {
            Image($r('app.media.ic_gear'))
              .width(20)
              .height(20)
              .fillColor(Palette.textPrimary)
              .rotate({ angle: this.gearSpinAngle })
              .animation(iconAnim())
              .transition(liquidIconSwapTransition())
          }
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .clip(true)
        .backgroundEffect(GlassMaterial.pill())
        .border({ width: 0.9, color: Palette.glassBorderStrong })
        .shadow(Elevation.pill())
        .justifyContent(FlexAlign.Center)
      }
      .width(40)
      .height(40)
      .scale({ x: this.avatarPressed ? PressScale.icon : 1.0, y: this.avatarPressed ? PressScale.icon : 1.0 })
      .animation(pressAnim())
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.avatarPressed = true;
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.avatarPressed = false;
        }
      })
      .onClick(() => {
        if (this.activeView === 0 && this.cardExpanded) {
          this.cardCollapseSignal += 1;
        } else {
          this.gearSpinAngle += 90;
          this.showSettingsSheet = true;
        }
      })

      // Center Optical Title (negative tracking on bold header per apple-design §15)
      Column({ space: 2 }) {
        Text(this.activeView === 0 ? (this.cardExpanded ? '卡片详情' : '差点忘了') : '任务清单')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.textPrimary)
          .letterSpacing(-0.35)
          .maxLines(1)
        if (this.activeView === 0 && this.cardExpanded) {
          Text('向下轻拉卡片即可返回卡包')
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.textMuted)
            .maxLines(1)
        } else if (this.chaoxingStatus === '平台限制访问' ||
          this.chaoxingStatus === '连接失败' || this.chaoxingStatus === '需要重新登录' ||
          this.chaoxingStatus === '同步失败') {
          Text(this.statusPillLabel())
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.statusPillDotColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else if (this.quickFilter !== 'all' && !(this.activeView === 0 && this.cardExpanded)) {
          Text(`状态 · ${this.quickFilterTitle()}`)
            .fontSize(10.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.quickFilter === 'overdue' ? Palette.danger : (this.quickFilter === 'exam' ? Palette.passIndigo : (this.quickFilter === 'pinned' ? Palette.teal : Palette.orange)))
            .maxLines(1)
            .transition(liquidIconSwapTransition())
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Center)

      // Right circular Liquid Glass orb: Chaoxing Quick Sync & Progress Ring
      Stack({ alignContent: Alignment.TopEnd }) {
        Row() {
          Image($r('app.media.ic_sync'))
            .width(17)
            .height(17)
            .fillColor(Palette.textPrimary)
            .rotate({ angle: this.chaoxingBusy ? this.syncSpinAngle : 0 })
            .onAppear(() => {
              if (this.chaoxingBusy) {
                this.syncSpinAngle = 0;
                this.getUIContext().animateTo(
                  { duration: 720, curve: Curve.Linear, iterations: -1 },
                  () => {
                    this.syncSpinAngle = 360;
                  }
                );
              }
            })
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .clip(true)
        .backgroundEffect(GlassMaterial.pill())
        .border({ width: this.chaoxingBusy ? 0 : 0.9, color: Palette.glassBorderStrong })
        .shadow(Elevation.pill())
        .justifyContent(FlexAlign.Center)

        if (this.chaoxingBusy) {
          Progress({ value: Math.max(8, this.syncProgressPct), total: 100, type: ProgressType.Ring })
            .width(40)
            .height(40)
            .color(Palette.textPrimary)
            .backgroundColor(Palette.glassBorderStrong)
            .style({ strokeWidth: 2.4, shadow: false })
            .hitTestBehavior(HitTestMode.None)
        } else {
          Row()
            .width(9)
            .height(9)
            .borderRadius(4.5)
            .backgroundColor(this.statusPillDotColor())
            .border({ width: 1.5, color: Palette.background })
            .margin({ top: 1, right: 1 })
        }
      }
      .width(40)
      .height(40)
      .opacity(this.activeView === 0 && this.cardExpanded ? 0 : 1)
      .scale({
        x: this.activeView === 0 && this.cardExpanded ? 0.86 : (this.syncPressed ? PressScale.icon : 1.0),
        y: this.activeView === 0 && this.cardExpanded ? 0.86 : (this.syncPressed ? PressScale.icon : 1.0)
      })
      .enabled(!(this.activeView === 0 && this.cardExpanded))
      .hitTestBehavior(this.activeView === 0 && this.cardExpanded ? HitTestMode.None : HitTestMode.Default)
      .animation(pressAnim())
      .onTouch((event: TouchEvent) => {
        if (this.activeView === 0 && this.cardExpanded) {
          return;
        }
        if (event.type === TouchType.Down) {
          this.syncPressed = true;
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.syncPressed = false;
        }
      })
      .onClick(() => {
        if (this.activeView === 0 && this.cardExpanded) {
          return;
        }
        this.handleStatusPillClick();
      })
    }
    .width('100%')
    .constraintSize({ maxWidth: 920 })
    .alignItems(VerticalAlign.Center)
    .padding({ left: 20, right: 20, top: 12, bottom: 8 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // Single-page Google Wallet Canvas
      Column() {
        this.buildWalletTopBar()

        // Clean Stacked Tab Crossfade: Tab 0 persists underneath, Tab 1 mounts only when active (ZERO touch interception!)
        Stack({ alignContent: Alignment.Top }) {
          // Tab 0: Persistent Iridescent Card Carousel
          Column() {
            WalletCarouselView({
              stats: this.stats(),
              deckTasks: this.deckTasks(),
              nowMs: this.nowMs,
              notificationEnabled: this.notificationEnabled,
              chaoxingStatus: this.chaoxingStatus,
              chaoxingBusy: this.chaoxingBusy,
              calendarBusy: this.calendarBusy,
              activeFilterKey: this.quickFilter,
              collapseSignal: this.cardCollapseSignal,
              onOpenPassDetail: (task: TaskItem) => {
                this.openPassDetail(task);
              },
              onCompleteTask: (id: string) => {
                this.toggleTask(id);
              },
              onTogglePin: (id: string) => {
                this.togglePinById(id);
              },
              onUpdateProgress: (id: string, progress: number) => {
                this.updateTaskProgressById(id, progress);
              },
              onDeferTask: (id: string) => {
                this.deferTaskById(id);
              },
              onCalendarTask: (task: TaskItem) => {
                void this.exportExamTasksToCalendar([task]);
              },
              onOpenExternal: (task: TaskItem) => {
                this.openTaskPrimary(task);
              },
              onEditTask: (task: TaskItem) => {
                this.openEditTask(task);
              },
              onDeleteTask: (id: string) => {
                this.deleteTaskById(id);
              },
              onStartFocus: (task?: TaskItem) => {
                this.openFocusTimer(task);
              },
              onSyncChaoxing: () => {
                void this.syncChaoxingTasks(false);
              },
              onOpenSettings: () => {
                this.showSettingsSheet = true;
              },
              onOpenAllPasses: () => {
                this.cardExpanded = false;
                this.triggerTabSwitch(1);
              },
              onOpenStats: () => {
                this.showStatsSheet = true;
              },
              onEnableNotifications: () => {
                this.enableNotifications();
              },
              onQuickAdd: () => {
                this.showQuickAddSheet = true;
              },
              onExpandedChange: (expanded: boolean) => {
                this.cardExpanded = expanded;
              }
            })
          }
          .width('100%')
          .height('100%')
          .visibility(this.activeView === 0 ? Visibility.Visible : Visibility.Hidden)
          .enabled(this.activeView === 0)
          .opacity(this.activeView === 0 ? 1 : 0)
          .animation({ duration: 160, curve: Curve.EaseOut })

          // Tab 1: All Cards List (mounted ONLY when activeView === 1 so it NEVER intercepts Tab 0 touches!)
          if (this.activeView === 1) {
            Column() {
              WalletListView({
                tasks: this.visibleTasks(),
                counts: this.walletFilterCounts(),
                settings: this.state.settings,
                nowMs: this.nowMs,
                quickFilter: this.quickFilter,
                kindFilter: this.effectiveKindFilter(),
                kindCounts: this.kindFilterCounts(),
                searchText: this.searchText,
                semesterOptions: this.semesterOptions(),
                semesterSelectedIndex: this.semesterSelectedIndex(),
                semesterValueLabel: this.semesterValueLabel(),
                sortOptions: this.sortSelectOptions(),
                sortSelectedIndex: this.sortSelectedIndex(),
                sortValueLabel: this.sortValueLabel(),
                selectMode: this.selectMode,
                selectedTaskIds: this.selectedTaskIds,
                calendarBusy: this.calendarBusy,
                notices: this.state.chaoxingNotices,
                unreadNoticeCount: this.unreadNoticeCount(),
                chaoxingBusy: this.chaoxingBusy,
                lastSyncSummary: this.state.settings.lastSyncSummary,
                onQuickFilterChange: (key: string) => {
                  this.quickFilter = key;
                },
                onKindFilterChange: (key: string) => {
                  this.kindFilter = key;
                },
                onSearchChange: (text: string) => {
                  this.searchText = text;
                },
                onSemesterSelect: (index: number) => {
                  const keys: string[] = this.semesterFilterKeys();
                  if (index >= 0 && index < keys.length) {
                    this.filterSemester = keys[index];
                  }
                },
                onSortSelect: (index: number) => {
                  if (index >= 0 && index < SORT_OPTIONS.length) {
                    this.sortMode = SORT_OPTIONS[index].key;
                  }
                },
                onResetFilters: () => {
                  this.resetFilters();
                },
                onToggleSelectMode: () => {
                  if (this.selectMode) {
                    this.cancelTaskSelection();
                  } else {
                    this.selectMode = true;
                    this.selectedTaskIds = [];
                  }
                },
                onSelectTask: (id: string) => {
                  this.toggleSelectedTask(id);
                },
                onSelectAll: () => {
                  this.selectAllVisibleTasks();
                },
                onBatchDelete: () => {
                  this.confirmBatchDelete();
                },
                onBatchExportExams: () => {
                  this.exportSelectedExams();
                },
                onOpenPassDetail: (task: TaskItem) => {
                  this.openPassDetail(task);
                },
                onToggleTask: (id: string) => {
                  this.toggleTask(id);
                },
                onTogglePin: (id: string) => {
                  this.togglePinById(id);
                },
                onEditTask: (task: TaskItem) => {
                  this.openEditTask(task);
                },
                onCalendarTask: (task: TaskItem) => {
                  void this.exportExamTasksToCalendar([task]);
                },
                onDeferTask: (id: string) => {
                  this.deferTaskById(id);
                },
                onDeleteTask: (id: string) => {
                  this.deleteTaskById(id);
                },
                onClearCompleted: () => {
                  this.clearCompletedTasks();
                },
                onQuickAdd: () => {
                  this.showQuickAddSheet = true;
                },
                onCollapseTask: (id: string) => {
                  this.collapseTask(id);
                },
                onRefreshChaoxing: () => {
                  void this.syncChaoxingTasks(false);
                },
                onOpenNotice: (notice: ChaoxingNoticeItem) => {
                  this.openChaoxingNotice(notice);
                },
                onMarkNoticesSeen: () => {
                  this.markNoticesSeen();
                }
              })
            }
            .width('100%')
            .height('100%')
            .backgroundColor(Palette.background)
            .transition(liquidViewTransition())
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)

      // Tap-outside backdrop scrim ONLY while bottom floating Liquid Glass menu is unfolded (0 overhead when closed!)
      if (this.dockMenuOpen && !(this.activeView === 0 && this.cardExpanded) && !this.showSettingsSheet && !this.showPassDetail &&
        !this.showQuickAddSheet && !this.showFocusTimer && !this.showStatsSheet && !this.showEditor && !this.showWebLoginPanel && !this.showPwdPanel) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#140B1220')
          .transition(liquidBackdropTransition())
          .onClick(() => {
            this.dockMenuCloseSignal += 1;
          })
      }

      // Apple iOS 26 Liquid Glass Floating Capsule Dock (with origin-aware upward elastic staggered menus!)
      if (!(this.activeView === 0 && this.cardExpanded) && !this.showSettingsSheet && !this.showPassDetail &&
        !this.showQuickAddSheet && !this.showFocusTimer && !this.showStatsSheet && !this.showEditor && !this.showWebLoginPanel && !this.showPwdPanel) {
        Stack({ alignContent: Alignment.Bottom }) {
          LiquidGlassDock({
            activeView: this.activeView,
            quickFilter: this.quickFilter,
            filterCounts: this.walletFilterCounts(),
            unreadNoticeCount: this.unreadNoticeCount(),
            chaoxingBusy: this.chaoxingBusy,
            closeMenuSignal: this.dockMenuCloseSignal,
            onSelectTab: (tabIndex: number) => {
              if (tabIndex === 1) {
                this.cardExpanded = false;
              }
              this.triggerTabSwitch(tabIndex);
            },
            onQuickFilterChange: (key: string) => {
              this.quickFilter = key;
            },
            onOpenStats: () => {
              this.showStatsSheet = true;
            },
            onOpenFocus: () => {
              this.openFocusTimer();
            },
            onQuickAdd: () => {
              this.showQuickAddSheet = true;
            },
            onSyncChaoxing: () => {
              void this.syncChaoxingTasks(false);
            },
            onMenuOpenChange: (open: boolean) => {
              this.dockMenuOpen = open;
            }
          })
        }
        .clip(false)
        .transition(liquidToastTransition())
      }

      // Floating Undo Snackbar (positioned cleanly above Dark Pill Dock or bottom safe area)
      if (this.undoVisible && !this.showWebLoginPanel && !this.showPwdPanel) {
        Row() {
          UndoToastBar({
            message: this.undoMessage,
            showUndo: true,
            onUndo: () => {
              this.performUndo();
            },
            onDismiss: () => {
              this.dismissUndoBanner();
            }
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ bottom: this.activeView === 0 && this.cardExpanded ? 24 : 92 })
        .hitTestBehavior(HitTestMode.Transparent)
      }

      // Full-Screen Google Account & Wallet Settings Sheet (from Top-Right Avatar)
      if (this.showSettingsSheet) {
        Column() {
          SettingsPanel({
            settings: this.state.settings,
            totalTaskCount: this.state.tasks.length,
            unexportedExamCount: this.unexportedExamCount(),
            notificationEnabled: this.notificationEnabled,
            chaoxingStatus: this.chaoxingStatus,
            chaoxingMessage: this.chaoxingMessage,
            chaoxingBusy: this.chaoxingBusy,
            showQrPanel: this.showQrPanel,
            qrPixelMap: $qrPixelMap,
            calendarBusy: this.calendarBusy,
            busy: this.busy,
            leadOptions: this.leadOptions(),
            leadSelectedIndex: this.leadSelectedIndex(),
            syncIntervalInput: $syncIntervalInput,
            deadlineCustomInput: $deadlineCustomInput,
            calendarReminderInput: $calendarReminderInput,
            onClose: () => {
              this.showSettingsSheet = false;
            },
            onThemeModeChange: (mode: string) => {
              this.setThemeMode(mode);
            },
            onDailyEnabledChange: (val: boolean) => {
              this.setDailyEnabled(val);
            },
            onPickDailyTime: () => {
              this.pickDailyTime();
            },
            onDeadlineEnabledChange: (val: boolean) => {
              this.setDeadlineEnabled(val);
            },
            onLeadSelect: (index: number) => {
              const vals: number[] = this.leadValues();
              if (index >= 0 && index < vals.length) {
                this.setLeadMinutes(vals[index]);
              }
            },
            onApplyDeadlineCustom: () => {
              this.applyDeadlineCustomInput();
            },
            onEnableNotifications: () => {
              this.enableNotifications();
            },
            onApplyCalendarReminder: () => {
              this.applyCalendarReminderInput();
            },
            onExportAllExams: () => {
              this.exportAllUnexportedExams();
            },
            onResetCalendarMarkers: () => {
              this.resetCalendarExportMarkers();
            },
            onDateRangeEnabledChange: (val: boolean) => {
              this.setDateRangeEnabled(val);
            },
            onPickDateStart: () => {
              this.pickFilterDate(true);
            },
            onPickDateEnd: () => {
              this.pickFilterDate(false);
            },
            onChaoxingFilterChange: (kind: string, val: boolean) => {
              this.setChaoxingFilter(kind, val);
            },
            notices: this.state.chaoxingNotices,
            unreadNoticeCount: this.unreadNoticeCount(),
            onOpenNotice: (notice: ChaoxingNoticeItem) => {
              this.openChaoxingNotice(notice);
            },
            onMarkNoticesSeen: () => {
              this.markNoticesSeen();
            },
            onClearIgnoredTasks: () => {
              this.clearIgnoredChaoxingTasks();
            },
            onOpenWebLogin: () => {
              void this.openWebLogin();
            },
            onStartQrLogin: () => {
              void this.startChaoxingQr();
            },
            onCloseQrPanel: () => {
              this.closeQrPanel();
            },
            onOpenPasswordLogin: (mode: string) => {
              this.openPasswordLogin(mode);
            },
            onOpenSecurityVerify: () => {
              this.openSecurityVerifyPage();
            },
            onSyncNow: () => {
              void this.syncChaoxingTasks(false);
            },
            onDisconnectChaoxing: () => {
              this.disconnectChaoxing();
            },
            onAutoSyncChange: (val: boolean) => {
              this.setAutoSyncEnabled(val);
            },
            onApplySyncInterval: () => {
              this.applySyncIntervalInput();
            },
            onNotifyNewTasksChange: (val: boolean) => {
              this.setNotifyNewTasks(val);
            },
            onNotifyNewExamsChange: (val: boolean) => {
              this.setNotifyNewExams(val);
            },
            onRememberLoginChange: (val: boolean) => {
              void this.setRememberLogin(val);
            },
            onExportBackup: () => {
              void this.exportBackup();
            },
            onImportBackup: () => {
              void this.importBackup();
            },
            onFactoryReset: () => {
              this.confirmFactoryReset();
            },
            onOpenLegalDoc: (kind: string) => {
              this.openLegalDoc(kind);
            }
          })
        }
        .width('100%')
        .height('100%')
        .backgroundColor(Palette.background)
        .transition(liquidPageTransition())
      }

      // Pass Detail Sheet
      if (this.showPassDetail && this.currentDetailTask() !== undefined) {
        PassDetailSheet({
          task: this.currentDetailTask() as TaskItem,
          nowMs: this.nowMs,
          calendarBusy: this.calendarBusy,
          onClose: () => {
            this.showPassDetail = false;
          },
          onToggleDone: (id: string) => {
            this.toggleTask(id);
          },
          onTogglePin: (id: string) => {
            this.togglePinById(id);
          },
          onUpdateProgress: (id: string, progress: number) => {
            this.updateTaskProgressById(id, progress);
          },
          onStartFocus: (task: TaskItem) => {
            this.openFocusTimer(task);
          },
          onDefer: (id: string) => {
            this.deferTaskById(id);
          },
          onCalendar: (task: TaskItem) => {
            void this.exportExamTasksToCalendar([task]);
          },
          onOpenExternal: (task: TaskItem) => {
            this.showPassDetail = false;
            this.openTaskPrimary(task);
          },
          onEdit: (task: TaskItem) => {
            this.showPassDetail = false;
            this.openEditTask(task);
          },
          onDelete: (id: string) => {
            this.showPassDetail = false;
            this.deleteTaskById(id);
          }
        })
      }

      // Quick Add to Wallet Sheet
      if (this.showQuickAddSheet) {
        QuickAddSheet({
          isConnected: this.chaoxingStatus === '已连接',
          chaoxingBusy: this.chaoxingBusy,
          onClose: () => {
            this.showQuickAddSheet = false;
          },
          onCreateType: (taskType: string) => {
            this.showQuickAddSheet = false;
            this.openNewTask(taskType);
          },
          onSyncChaoxing: () => {
            void this.syncChaoxingTasks(false);
          },
          onOpenSettings: () => {
            this.showSettingsSheet = true;
          }
        })
      }

      // Editorial Data Stats & 7-Day Trend Sheet
      if (this.showStatsSheet) {
        StatsSheet({
          stats: this.stats(),
          weekBars: buildWeekBars(this.state.dailyLogs, this.nowMs),
          streakDays: computeStreakDays(this.state.dailyLogs, this.nowMs),
          categories: buildCategoryBreakdown(filterTasks(this.state.tasks, 'all', '', 'all', this.nowMs, this.state.settings)),
          onClose: () => {
            this.showStatsSheet = false;
          },
          onOpenAllPasses: () => {
            this.cardExpanded = false;
            this.triggerTabSwitch(1);
          },
          onStartFocus: () => {
            this.openFocusTimer();
          }
        })
      }

      // Built-in Focus Timer Sheet
      if (this.showFocusTimer) {
        FocusTimerSheet({
          taskId: this.focusTaskId,
          taskTitle: this.focusTaskTitle,
          onClose: () => {
            this.showFocusTimer = false;
          },
          onCompleteTask: (id: string) => {
            this.showFocusTimer = false;
            this.updateTaskProgressById(id, 100);
          },
          onBoostProgress: (id: string) => {
            this.boostTaskProgressById(id);
          }
        })
      }

      // Official Chaoxing WebView Sheet
      if (this.showWebLoginPanel) {
        WebLoginSheet({
          controller: this.webLoginController,
          webLoginUrl: this.webLoginUrl,
          webLoginTitle: this.webLoginTitle,
          webLoginProgress: this.webLoginProgress,
          webLoginBusy: this.webLoginBusy,
          webLoginMessage: this.webLoginMessage,
          webLoginVerifyMode: this.webLoginVerifyMode,
          webLoginTaskMode: this.webLoginTaskMode,
          onClose: () => {
            this.closeWebLogin();
          },
          onPrimaryAction: () => {
            this.handleWebPrimaryAction();
          },
          onProgressUpdate: (progress: number) => {
            this.webLoginProgress = progress;
          },
          onPageFinished: (url: string) => {
            this.handleWebPageFinished(url);
          },
          onSheetAppear: () => {
            this.handleWebSheetAppear();
          },
          onSheetDisappear: () => {
            this.stopWebLoginWatch();
          }
        })
      }

      // Password & SMS Login Sheet
      if (this.showPwdPanel) {
        PasswordLoginSheet({
          pwdMode: $pwdMode,
          pwdAccount: $pwdAccount,
          pwdPassword: $pwdPassword,
          smsCode: $smsCode,
          pwdAgreed: $pwdAgreed,
          pwdError: this.pwdError,
          pwdBusy: this.pwdBusy,
          smsBusy: this.smsBusy,
          smsCountdown: this.smsCountdown,
          onClose: () => {
            this.closePasswordLogin();
          },
          onSwitchMode: (mode: string) => {
            this.pwdMode = mode;
            this.pwdError = '';
          },
          onSendSms: () => {
            void this.sendChaoxingSmsCode();
          },
          onSubmitPassword: () => {
            void this.startChaoxingPasswordLogin();
          },
          onSubmitSms: () => {
            void this.startChaoxingSmsLogin();
          },
          onOpenWebLogin: () => {
            void this.openWebLogin();
          }
        })
      }

      // Task Editor Modal
      if (this.showEditor) {
        Stack({ alignContent: Alignment.Center }) {
          TaskEditor({
            initialTask: this.editorTask,
            isNew: this.editorIsNew,
            onClose: () => {
              this.showEditor = false;
            },
            onSave: (task: TaskItem) => {
              this.saveTaskFromEditor(task);
            },
            onDelete: (id: string) => {
              this.deleteTaskById(id);
            }
          })
        }
        .width('100%')
        .height('100%')
        .backgroundColor(Palette.overlay)
        .transition(liquidBackdropTransition())
        .onClick(() => {
          this.showEditor = false;
        })
      }
      // 应用内左缘侧滑返回手势区：仅当存在可返回目标（面板/二级视图）时启用。
      if (!this.privacyGate && !this.showLegalDoc && this.hasBackTarget()) {
        this.buildEdgeBackGesture()
      }

      // 完整法律文本页（隐私政策 / 用户协议）
      if (this.showLegalDoc) {
        LegalDocView({
          docKind: this.legalDocKind,
          onClose: () => {
            this.showLegalDoc = false;
          }
        })
      }

      // Hidden persistent same-kernel ArkWeb transport (1x1 transparent, shares WebCookieManager & TLS with verify WebView)
      Web({ src: 'about:blank', controller: this.bgWebController })
        .width(1)
        .height(1)
        .opacity(0)
        .hitTestBehavior(HitTestMode.None)
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .mixedMode(MixedMode.All)
        .onControllerAttached(() => {
          try {
            this.bgWebController.setCustomUserAgent(chaoxingUserAgent());
            this.bgWebReady = true;
          } catch (_err) {
            this.bgWebReady = false;
          }
        })
        .onPageBegin(() => {
          if (this.bgWebResolver !== undefined) {
            this.bgWebStatus = 200;
          }
          if (this.bgWebSettleTimer >= 0) {
            clearTimeout(this.bgWebSettleTimer);
            this.bgWebSettleTimer = -1;
          }
        })
        .onHttpErrorReceive((event) => {
          if (this.bgWebResolver !== undefined && event !== undefined) {
            const isMain: boolean = event.request !== undefined && event.request.isMainFrame();
            const code: number = event.response.getResponseCode();
            if (isMain && code >= 400) {
              this.bgWebStatus = code;
            }
          }
        })
        .onPageEnd((event) => {
          if (event !== undefined && event.url !== 'about:blank') {
            this.scheduleBgWebSettle(event.url);
          }
        })

      // 首次启动隐私政策同意弹窗：未同意前遮挡全部界面，不启动任何联网/权限/定时任务。
      if (this.privacyGate) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Palette.background)
        PrivacyConsentDialog({
          onAgree: () => {
            this.agreePrivacyPolicy();
          },
          onDisagree: () => {
            this.disagreePrivacyPolicy();
          },
          onOpenDoc: (kind: string) => {
            this.openLegalDoc(kind);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.background)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((oldValue: Area, newValue: Area) => {
      this.handleAreaChange(Number(newValue.width));
    })
  }

  /**
   * 应用内左缘侧滑返回手势区（iOS 风格）：
   * 仅当存在可返回目标时渲染；从左缘向右拖动超过阈值即触发一次返回。
   * 手势区只有 22vp 宽且 hitTestBehavior 限定自身，不遮挡卡包 Swiper 的横向滑动。
   */
  @Builder
  buildEdgeBackGesture() {
    Stack({ alignContent: Alignment.Start }) {
      // 跟手返回指示器：拖动时从左缘滑出，松手后回弹隐藏。
      if (this.edgeBackX > 0) {
        Row() {
          Image($r('app.media.ic_chevron_right'))
            .width(16)
            .height(16)
            .fillColor(this.edgeBackX >= 48 ? Palette.accent : Palette.textPrimary)
            .rotate({ angle: 180 })
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .clip(true)
        .backgroundEffect(GlassMaterial.pill())
        .border({ width: 0.9, color: Palette.glassBorderStrong })
        .shadow(Elevation.pill())
        .justifyContent(FlexAlign.Center)
        .position({ x: this.edgeBackX - 18, y: '45%' })
        .opacity(Math.min(1, this.edgeBackX / 36))
      }
    }
    .width(22)
    .height('100%')
    .position({ x: 0, y: 0 })
    .hitTestBehavior(HitTestMode.Default)
    .gesture(
      PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 8 })
        .onActionStart(() => {
          this.edgeBackX = 1;
        })
        .onActionUpdate((event: GestureEvent) => {
          this.edgeBackX = Math.max(1, Math.min(80, event.offsetX + 8));
        })
        .onActionEnd(() => {
          const triggered: boolean = this.edgeBackX >= 48;
          this.edgeBackX = 0;
          if (triggered) {
            this.handleBackNavigation();
          }
        })
        .onActionCancel(() => {
          this.edgeBackX = 0;
        })
    )
  }
}
