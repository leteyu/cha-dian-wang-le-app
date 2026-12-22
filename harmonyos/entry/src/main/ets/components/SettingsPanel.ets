import { image } from '@kit.ImageKit';
import { APP_VERSION, AppSettings, ChaoxingNoticeItem } from '../model/AppModels';
import { Palette, Radius, Elevation, GlassMaterial, PressScale, pressAnim, iconAnim, stateAnim } from '../common/AppTheme';
import { formatDateTime, parseDueMs, timeStringLabel } from '../common/DateUtils';

interface ThemeOption {
  key: string;
  label: string;
}

const THEME_OPTIONS: ThemeOption[] = [
  { key: 'system', label: '跟随系统' },
  { key: 'light', label: '浅色' },
  { key: 'dark', label: '深色' }
];

@Component
export struct SettingsPanel {
  @State private pressedThemeKey: string = '';
  @State private closePressed: boolean = false;
  @State private syncIconSpinAngle: number = 0;
  @Prop settings: AppSettings;
  @Prop totalTaskCount: number = 0;
  @Prop unexportedExamCount: number = 0;
  @Prop notificationEnabled: boolean = false;
  @Prop chaoxingStatus: string = '未连接';
  @Prop chaoxingMessage: string = '';
  @Prop chaoxingBusy: boolean = false;
  @Prop showQrPanel: boolean = false;
  @Link qrPixelMap: image.PixelMap | undefined;
  @Prop calendarBusy: boolean = false;
  @Prop busy: boolean = false;
  @Prop leadOptions: SelectOption[] = [];
  @Prop leadSelectedIndex: number = 2;
  @Link syncIntervalInput: string;
  @Link deadlineCustomInput: string;
  @Link calendarReminderInput: string;
  @Prop notices: ChaoxingNoticeItem[] = [];
  @Prop unreadNoticeCount: number = 0;

  onClose: () => void = () => {
  };
  onThemeModeChange: (mode: string) => void = (mode: string) => {
  };
  onDailyEnabledChange: (value: boolean) => void = (value: boolean) => {
  };
  onPickDailyTime: () => void = () => {
  };
  onDeadlineEnabledChange: (value: boolean) => void = (value: boolean) => {
  };
  onLeadSelect: (index: number) => void = (index: number) => {
  };
  onApplyDeadlineCustom: () => void = () => {
  };
  onEnableNotifications: () => void = () => {
  };
  onApplyCalendarReminder: () => void = () => {
  };
  onExportAllExams: () => void = () => {
  };
  onResetCalendarMarkers: () => void = () => {
  };
  onDateRangeEnabledChange: (value: boolean) => void = (value: boolean) => {
  };
  onPickDateStart: () => void = () => {
  };
  onPickDateEnd: () => void = () => {
  };
  onChaoxingFilterChange: (kind: string, value: boolean) => void = (kind: string, value: boolean) => {
  };
  onOpenNotice: (notice: ChaoxingNoticeItem) => void = (notice: ChaoxingNoticeItem) => {
  };
  onMarkNoticesSeen: () => void = () => {
  };
  onClearIgnoredTasks: () => void = () => {
  };
  onOpenWebLogin: () => void = () => {
  };
  onStartQrLogin: () => void = () => {
  };
  onCloseQrPanel: () => void = () => {
  };
  onOpenPasswordLogin: (mode: string) => void = (mode: string) => {
  };
  onOpenSecurityVerify: () => void = () => {
  };
  onSyncNow: () => void = () => {
  };
  onDisconnectChaoxing: () => void = () => {
  };
  onAutoSyncChange: (value: boolean) => void = (value: boolean) => {
  };
  onApplySyncInterval: () => void = () => {
  };
  onNotifyNewTasksChange: (value: boolean) => void = (value: boolean) => {
  };
  onNotifyNewExamsChange: (value: boolean) => void = (value: boolean) => {
  };
  onRememberLoginChange: (value: boolean) => void = (value: boolean) => {
  };
  onExportBackup: () => void = () => {
  };
  onImportBackup: () => void = () => {
  };
  onFactoryReset: () => void = () => {
  };
  onOpenLegalDoc: (kind: string) => void = (kind: string) => {
  };

  private isConnected(): boolean {
    return this.chaoxingStatus === '已连接';
  }

  private formattedLastSync(): string {
    if (this.settings.lastSyncAt.length === 0) {
      return '尚未同步';
    }
    const ms: number = parseDueMs(this.settings.lastSyncAt);
    return Number.isFinite(ms) ? formatDateTime(ms) : this.settings.lastSyncAt;
  }

  @Builder
  sectionHeader(title: string, icon: Resource, tintBg: Resource, tintFg: Resource, badge: string = '', spin: boolean = false) {
    Row({ space: 10 }) {
      Row() {
        Image(icon)
          .width(17)
          .height(17)
          .fillColor(tintFg)
          .rotate({ angle: spin ? this.syncIconSpinAngle : 0 })
          .onAppear(() => {
            if (spin) {
              this.syncIconSpinAngle = 0;
              this.getUIContext().animateTo(
                { duration: 760, curve: Curve.Linear, iterations: -1 },
                () => {
                  this.syncIconSpinAngle = 360;
                }
              );
            }
          })
      }
      .width(32)
      .height(32)
      .borderRadius(16)
      .backgroundColor(tintBg)
      .justifyContent(FlexAlign.Center)

      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.textPrimary)

      if (badge.length > 0) {
        Text(badge)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(tintFg)
          .backgroundColor(tintBg)
          .padding({ left: 10, right: 10, top: 3, bottom: 3 })
          .borderRadius(Radius.pill)
      }
      Blank()
    }
    .width('100%')
    .padding({ left: 2, top: 4 })
  }

  @Builder
  toggleRow(title: string, subtitle: string, isOn: boolean, onChange: (val: boolean) => void) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(title)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.textPrimary)
        Text(subtitle)
          .fontSize(12)
          .fontColor(Palette.textMuted)
          .lineHeight(17)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: isOn })
        .selectedColor(Palette.accent)
        .onChange((checked: boolean) => {
          onChange(checked);
        })
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Scroll() {
        Column({ space: 16 }) {

        // 1. Appearance / Material You Theme
        this.sectionHeader('外观与主题', $r('app.media.ic_spark'), Palette.accentContainer, Palette.accentOnContainer)
        Column({ space: 12 }) {
          Text('选择应用外观模式，默认跟随系统深浅色自动切换')
            .fontSize(12.5)
            .fontColor(Palette.textSecondary)
            .width('100%')

          Row({ space: 8 }) {
            ForEach(THEME_OPTIONS, (opt: ThemeOption) => {
              Button(opt.label)
                .fontSize(13)
                .fontWeight(this.settings.themeMode === opt.key ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.settings.themeMode === opt.key ? Palette.inkBtnFg : Palette.textSecondary)
                .backgroundColor(this.settings.themeMode === opt.key ? Palette.inkBtnBg : Palette.tonalSurface)
                .height(40)
                .borderRadius(Radius.pill)
                .layoutWeight(1)
                .border({ width: 0.8, color: this.settings.themeMode === opt.key ? Palette.inkBtnBg : Palette.cardHairline })
                .scale({ x: this.pressedThemeKey === opt.key ? PressScale.button : 1.0, y: this.pressedThemeKey === opt.key ? PressScale.button : 1.0 })
                .animation(stateAnim())
                .onTouch((event: TouchEvent) => {
                  if (event.type === TouchType.Down) {
                    this.pressedThemeKey = opt.key;
                  } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                    this.pressedThemeKey = '';
                  }
                })
                .onClick(() => {
                  this.onThemeModeChange(opt.key);
                })
            }, (opt: ThemeOption) => opt.key)
          }
          .width('100%')
        }
        .width('100%')
        .padding(18)
        .backgroundColor(Palette.surface)
        .borderRadius(Radius.card)
        .border({ width: 0.8, color: Palette.cardHairline })
        .shadow(Elevation.card())

        // 2. Chaoxing Direct Sync
        this.sectionHeader('学习通直连同步', $r('app.media.ic_sync'), Palette.accentContainer, Palette.accentOnContainer, this.chaoxingStatus, this.chaoxingBusy)
        Column({ space: 14 }) {
          Row({ space: 12 }) {
            Row()
              .width(10)
              .height(10)
              .borderRadius(5)
              .backgroundColor(this.isConnected() ? Palette.teal : Palette.textMuted)
            Column({ space: 2 }) {
              Text(this.isConnected() ? '已直连学习通官方 HTTPS' : '未连接学习通账号')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textPrimary)
              Text(`上次同步：${this.formattedLastSync()}`)
                .fontSize(12)
                .fontColor(Palette.textMuted)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            if (this.isConnected()) {
              Button(this.chaoxingBusy ? '同步中…' : '立即同步')
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textOnAccent)
                .backgroundColor(Palette.accent)
                .height(36)
                .borderRadius(Radius.pill)
                .padding({ left: 16, right: 16 })
                .enabled(!this.chaoxingBusy)
                .onClick(() => {
                  this.onSyncNow();
                })
            }
          }
          .width('100%')

          if (this.chaoxingMessage.length > 0) {
            Text(this.chaoxingMessage)
              .fontSize(12.5)
              .fontColor(Palette.textSecondary)
              .lineHeight(18)
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .backgroundColor(Palette.tonalSurface)
              .borderRadius(Radius.md)
          }

          if (this.settings.lastSyncSummary.length > 0) {
            Text(this.settings.lastSyncSummary)
              .fontSize(12)
              .fontColor(Palette.textMuted)
              .lineHeight(17)
              .width('100%')
          }

          Button('官方登录页直连（推荐 · 支持滑块与短信）')
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textOnAccent)
            .backgroundColor(Palette.accent)
            .height(44)
            .borderRadius(Radius.pill)
            .width('100%')
            .enabled(!this.chaoxingBusy)
            .onClick(() => {
              this.onOpenWebLogin();
            })

          Row({ space: 8 }) {
            Button('扫码登录')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textPrimary)
              .backgroundColor(Palette.tonalSurface)
              .height(40)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .enabled(!this.chaoxingBusy)
              .onClick(() => {
                this.onStartQrLogin();
              })

            Button('密码 / 短信')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textPrimary)
              .backgroundColor(Palette.tonalSurface)
              .height(40)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .enabled(!this.chaoxingBusy)
              .onClick(() => {
                this.onOpenPasswordLogin('password');
              })

            if (this.isConnected()) {
              Button('断开')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.danger)
                .backgroundColor(Palette.dangerSoft)
                .height(40)
                .borderRadius(Radius.pill)
                .padding({ left: 16, right: 16 })
                .onClick(() => {
                  this.onDisconnectChaoxing();
                })
            }
          }
          .width('100%')

          Button(this.isConnected() ? '遇到 9010 安全验证？点此完成官方验证' : '遇到安全验证 / 滑块？点此打开官方页面')
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.orange)
            .backgroundColor(Palette.orangeSoft)
            .height(38)
            .borderRadius(Radius.pill)
            .width('100%')
            .onClick(() => {
              this.onOpenSecurityVerify();
            })

          if (this.showQrPanel) {
            Column({ space: 12 }) {
              if (this.qrPixelMap !== undefined) {
                Image(this.qrPixelMap)
                  .width(184)
                  .height(184)
                  .borderRadius(Radius.md)
                  .backgroundColor('#FFFFFF')
                  .padding(8)
              } else {
                Text('正在生成学习通二维码…')
                  .fontSize(12.5)
                  .fontColor(Palette.textMuted)
                  .padding(24)
              }
              Row({ space: 10 }) {
                Button('刷新二维码')
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.accentOnContainer)
                  .backgroundColor(Palette.accentContainer)
                  .height(36)
                  .borderRadius(Radius.pill)
                  .padding({ left: 16, right: 16 })
                  .onClick(() => {
                    this.onStartQrLogin();
                  })
                Button('关闭')
                  .fontSize(12.5)
                  .fontColor(Palette.textSecondary)
                  .backgroundColor(Palette.surface)
                  .height(36)
                  .borderRadius(Radius.pill)
                  .padding({ left: 16, right: 16 })
                  .onClick(() => {
                    this.onCloseQrPanel();
                  })
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor(Palette.tonalSurface)
            .borderRadius(Radius.lg)
            .alignItems(HorizontalAlign.Center)
          }

          Divider().color(Palette.border)

          this.toggleRow(
            '自动静默同步',
            '前台按设定间隔同步；后台由鸿蒙 WorkScheduler 延迟补偿',
            this.settings.autoSyncEnabled,
            (checked: boolean) => {
              this.onAutoSyncChange(checked);
            }
          )

          Row({ space: 10 }) {
            Text('同步间隔（分钟）')
              .fontSize(14)
              .fontColor(Palette.textPrimary)
              .layoutWeight(1)
            TextInput({ text: this.syncIntervalInput, placeholder: '60' })
              .type(InputType.Number)
              .width(74)
              .height(38)
              .fontSize(13.5)
              .textAlign(TextAlign.Center)
              .fontColor(Palette.textPrimary)
              .backgroundColor(Palette.input)
              .borderRadius(Radius.md)
              .onChange((val: string) => {
                this.syncIntervalInput = val;
              })
            Button('应用')
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.accentOnContainer)
              .backgroundColor(Palette.accentContainer)
              .height(38)
              .borderRadius(Radius.pill)
              .padding({ left: 16, right: 16 })
              .onClick(() => {
                this.onApplySyncInterval();
              })
          }
          .width('100%')

          this.toggleRow(
            '发现新任务时通知',
            '同步检测到新增作业或章节任务时推送本机提醒',
            this.settings.notifyNewTasksEnabled,
            (checked: boolean) => {
              this.onNotifyNewTasksChange(checked);
            }
          )

          this.toggleRow(
            '发现新考试时通知',
            '同步检测到新考试安排时优先提醒',
            this.settings.notifyNewExamsEnabled,
            (checked: boolean) => {
              this.onNotifyNewExamsChange(checked);
            }
          )

          this.toggleRow(
            '记住登录用于后台同步',
            'Cookie 存入 HarmonyOS 系统安全资产库（Asset Store），不进入普通备份',
            this.settings.rememberLoginForAutoSync,
            (checked: boolean) => {
              this.onRememberLoginChange(checked);
            }
          )
        }
        .width('100%')
        .padding(18)
        .backgroundColor(Palette.surface)
        .borderRadius(Radius.card)
        .border({ width: 0.8, color: Palette.cardHairline })
        .shadow(Elevation.card())

        // 3. Reminders
        this.sectionHeader('提醒设置', $r('app.media.ic_bell'), Palette.orangeSoft, Palette.orange)
        Column({ space: 12 }) {
          this.toggleRow(
            '每日学习提醒',
            '每天固定时间提醒复盘未完成任务',
            this.settings.dailyReminderEnabled,
            (checked: boolean) => {
              this.onDailyEnabledChange(checked);
            }
          )

          Row() {
            Text('每日提醒时间')
              .fontSize(14)
              .fontColor(Palette.textPrimary)
            Blank()
            Button(timeStringLabel(this.settings.dailyReminderTime))
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.accentOnContainer)
              .backgroundColor(Palette.accentContainer)
              .height(36)
              .borderRadius(Radius.pill)
              .padding({ left: 16, right: 16 })
              .onClick(() => {
                this.onPickDailyTime();
              })
          }
          .width('100%')

          Divider().color(Palette.border)

          this.toggleRow(
            '截止前提醒',
            '未完成任务在截止前自动提前通知',
            this.settings.deadlineReminderEnabled,
            (checked: boolean) => {
              this.onDeadlineEnabledChange(checked);
            }
          )

          Row({ space: 8 }) {
            Text('提前提醒时间')
              .fontSize(14)
              .fontColor(Palette.textPrimary)
              .layoutWeight(1)
            Select(this.leadOptions)
              .selected(this.leadSelectedIndex)
              .value(`${this.settings.reminderLeadMinutes} 分钟`)
              .font({ size: 13, weight: FontWeight.Medium })
              .fontColor(Palette.textPrimary)
              .backgroundColor(Palette.input)
              .borderRadius(Radius.pill)
              .height(38)
              .onSelect((index: number) => {
                this.onLeadSelect(index);
              })
          }
          .width('100%')

          Row({ space: 8 }) {
            Text('自定义提前（分钟）')
              .fontSize(13.5)
              .fontColor(Palette.textSecondary)
              .layoutWeight(1)
            TextInput({ text: this.deadlineCustomInput, placeholder: '60' })
              .type(InputType.Number)
              .width(74)
              .height(38)
              .fontSize(13.5)
              .textAlign(TextAlign.Center)
              .fontColor(Palette.textPrimary)
              .backgroundColor(Palette.input)
              .borderRadius(Radius.md)
              .onChange((val: string) => {
                this.deadlineCustomInput = val;
              })
            Button('设定')
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.accentOnContainer)
              .backgroundColor(Palette.accentContainer)
              .height(38)
              .borderRadius(Radius.pill)
              .padding({ left: 16, right: 16 })
              .onClick(() => {
                this.onApplyDeadlineCustom();
              })
          }
          .width('100%')

          Divider().color(Palette.border)

          Row() {
            Column({ space: 2 }) {
              Text('系统通知权限')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.textPrimary)
              Text(this.notificationEnabled ? '已授权本机代理提醒' : '未开启，提醒将无法弹出')
                .fontSize(12)
                .fontColor(this.notificationEnabled ? Palette.teal : Palette.orange)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            if (this.notificationEnabled) {
              Text('已开启')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.teal)
                .backgroundColor(Palette.tealSoft)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(Radius.pill)
            } else {
              Button('立即开启')
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textOnAccent)
                .backgroundColor(Palette.orange)
                .height(36)
                .borderRadius(Radius.pill)
                .padding({ left: 16, right: 16 })
                .onClick(() => {
                  this.onEnableNotifications();
                })
            }
          }
          .width('100%')
        }
        .width('100%')
        .padding(18)
        .backgroundColor(Palette.surface)
        .borderRadius(Radius.card)
        .border({ width: 0.8, color: Palette.cardHairline })
        .shadow(Elevation.card())

        // 4. Exam Calendar
        this.sectionHeader('考试日历', $r('app.media.ic_calendar'), Palette.tagExamBg, Palette.tagExamFg, 'Calendar Kit')
        Column({ space: 12 }) {
          Text('将学习通考试写入独立的「差点忘了 · 考试安排」系统日历，支持单条或批量导出并自动去重。')
            .fontSize(12.5)
            .fontColor(Palette.textSecondary)
            .lineHeight(18)
            .width('100%')

          Row({ space: 8 }) {
            Text('考前日历提醒（分钟）')
              .fontSize(14)
              .fontColor(Palette.textPrimary)
              .layoutWeight(1)
            TextInput({ text: this.calendarReminderInput, placeholder: '60' })
              .type(InputType.Number)
              .width(74)
              .height(38)
              .fontSize(13.5)
              .textAlign(TextAlign.Center)
              .fontColor(Palette.textPrimary)
              .backgroundColor(Palette.input)
              .borderRadius(Radius.md)
              .onChange((val: string) => {
                this.calendarReminderInput = val;
              })
            Button('保存')
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.accentOnContainer)
              .backgroundColor(Palette.accentContainer)
              .height(38)
              .borderRadius(Radius.pill)
              .padding({ left: 16, right: 16 })
              .onClick(() => {
                this.onApplyCalendarReminder();
              })
          }
          .width('100%')

          Row({ space: 10 }) {
            Button(this.calendarBusy ? '写入中…' : `导出未导出考试（${this.unexportedExamCount}）`)
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textOnAccent)
              .backgroundColor(Palette.orange)
              .height(42)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .enabled(!this.calendarBusy && this.unexportedExamCount > 0)
              .onClick(() => {
                this.onExportAllExams();
              })

            Button('重置记录')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textSecondary)
              .backgroundColor(Palette.tonalSurface)
              .height(42)
              .borderRadius(Radius.pill)
              .padding({ left: 16, right: 16 })
              .onClick(() => {
                this.onResetCalendarMarkers();
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding(18)
        .backgroundColor(Palette.surface)
        .borderRadius(Radius.card)
        .border({ width: 0.8, color: Palette.cardHairline })
        .shadow(Elevation.card())

        // 5. Task Filters
        this.sectionHeader('任务筛选', $r('app.media.ic_tasks'), Palette.tealSoft, Palette.teal)
        Column({ space: 12 }) {
          this.toggleRow(
            '按日期范围筛选',
            '起止日期均包含当天；无有效日期的任务将暂时隐藏',
            this.settings.dateRangeEnabled,
            (checked: boolean) => {
              this.onDateRangeEnabledChange(checked);
            }
          )

          if (this.settings.dateRangeEnabled) {
            Row({ space: 10 }) {
              Button(this.settings.dateStart.length > 0 ? `起：${this.settings.dateStart}` : '选择开始日期')
                .fontSize(12.5)
                .fontColor(Palette.textPrimary)
                .backgroundColor(Palette.tonalSurface)
                .height(40)
                .borderRadius(Radius.pill)
                .layoutWeight(1)
                .onClick(() => {
                  this.onPickDateStart();
                })
              Button(this.settings.dateEnd.length > 0 ? `止：${this.settings.dateEnd}` : '选择结束日期')
                .fontSize(12.5)
                .fontColor(Palette.textPrimary)
                .backgroundColor(Palette.tonalSurface)
                .height(40)
                .borderRadius(Radius.pill)
                .layoutWeight(1)
                .onClick(() => {
                  this.onPickDateEnd();
                })
            }
            .width('100%')
          }

          Divider().color(Palette.border)

          Text('学习通任务类型显示（手工任务始终保留）')
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.textSecondary)
            .width('100%')

          Row({ space: 8 }) {
            Button('作业')
              .fontSize(13)
              .fontWeight(this.settings.showChaoxingHomework ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.settings.showChaoxingHomework ? Palette.textOnAccent : Palette.textSecondary)
              .backgroundColor(this.settings.showChaoxingHomework ? Palette.accent : Palette.tonalSurface)
              .height(38)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.onChaoxingFilterChange('homework', !this.settings.showChaoxingHomework);
              })

            Button('考试')
              .fontSize(13)
              .fontWeight(this.settings.showChaoxingExam ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.settings.showChaoxingExam ? Palette.textOnAccent : Palette.textSecondary)
              .backgroundColor(this.settings.showChaoxingExam ? Palette.passIndigo : Palette.tonalSurface)
              .height(38)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.onChaoxingFilterChange('exam', !this.settings.showChaoxingExam);
              })

            Button('章节任务')
              .fontSize(13)
              .fontWeight(this.settings.showChaoxingChapter ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.settings.showChaoxingChapter ? Palette.textOnAccent : Palette.textSecondary)
              .backgroundColor(this.settings.showChaoxingChapter ? Palette.teal : Palette.tonalSurface)
              .height(38)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.onChaoxingFilterChange('chapter', !this.settings.showChaoxingChapter);
              })
          }
          .width('100%')

          Row({ space: 8 }) {
            Button('测验')
              .fontSize(13)
              .fontWeight(this.settings.showChaoxingQuiz ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.settings.showChaoxingQuiz ? Palette.textOnAccent : Palette.textSecondary)
              .backgroundColor(this.settings.showChaoxingQuiz ? Palette.accent : Palette.tonalSurface)
              .height(38)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.onChaoxingFilterChange('quiz', !this.settings.showChaoxingQuiz);
              })
            Button('讨论')
              .fontSize(13)
              .fontWeight(this.settings.showChaoxingTopic ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.settings.showChaoxingTopic ? Palette.textOnAccent : Palette.textSecondary)
              .backgroundColor(this.settings.showChaoxingTopic ? Palette.passIndigo : Palette.tonalSurface)
              .height(38)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.onChaoxingFilterChange('topic', !this.settings.showChaoxingTopic);
              })
            Button('签到')
              .fontSize(13)
              .fontWeight(this.settings.showChaoxingSign ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.settings.showChaoxingSign ? Palette.textOnAccent : Palette.textSecondary)
              .backgroundColor(this.settings.showChaoxingSign ? Palette.teal : Palette.tonalSurface)
              .height(38)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.onChaoxingFilterChange('sign', !this.settings.showChaoxingSign);
              })
            Button('通知')
              .fontSize(13)
              .fontWeight(this.settings.showChaoxingNotice ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.settings.showChaoxingNotice ? Palette.textOnAccent : Palette.textSecondary)
              .backgroundColor(this.settings.showChaoxingNotice ? Palette.orange : Palette.tonalSurface)
              .height(38)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.onChaoxingFilterChange('notice', !this.settings.showChaoxingNotice);
              })
          }
          .width('100%')

          Row() {
            Text(this.unreadNoticeCount > 0 ? `学习通收件箱 · ${this.unreadNoticeCount} 条未读` : '学习通收件箱')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textPrimary)
              .layoutWeight(1)
            if (this.unreadNoticeCount > 0) {
              Text('标为已看')
                .fontSize(12)
                .fontColor(Palette.accent)
                .onClick(() => {
                  this.onMarkNoticesSeen();
                })
            }
          }
          .width('100%')

          if (this.notices.length === 0) {
            Text('同步后会显示学习通通知中心最近消息。应用只读取，不代为标记平台已读。')
              .fontSize(12)
              .fontColor(Palette.textMuted)
              .width('100%')
          } else {
            ForEach(this.notices, (notice: ChaoxingNoticeItem) => {
              Column({ space: 4 }) {
                Text(notice.title)
                  .fontSize(13)
                  .fontWeight(notice.unread ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(Palette.textPrimary)
                  .width('100%')
                if (notice.sender.length > 0 || notice.content.length > 0) {
                  Text((notice.sender.length > 0 ? notice.sender + ' · ' : '') + notice.content)
                    .fontSize(12)
                    .fontColor(Palette.textSecondary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .width('100%')
              .padding(10)
              .backgroundColor(Palette.tonalSurface)
              .borderRadius(Radius.card)
              .onClick(() => {
                this.onOpenNotice(notice);
              })
            }, (notice: ChaoxingNoticeItem) => notice.id.length > 0 ? notice.id : notice.title)
          }

          if (this.settings.ignoredTaskIds.length > 0) {
            Button(`恢复已忽略的学习通任务（${this.settings.ignoredTaskIds.length} 条记录）`)
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.accentOnContainer)
              .backgroundColor(Palette.accentContainer)
              .height(40)
              .borderRadius(Radius.pill)
              .width('100%')
              .onClick(() => {
                this.onClearIgnoredTasks();
              })
          }
        }
        .width('100%')
        .padding(18)
        .backgroundColor(Palette.surface)
        .borderRadius(Radius.card)
        .border({ width: 0.8, color: Palette.cardHairline })
        .shadow(Elevation.card())

        // 6. Backup & Data
        this.sectionHeader('备份与数据', $r('app.media.ic_download'), Palette.tonalSurface, Palette.textPrimary)
        Column({ space: 12 }) {
          Row({ space: 10 }) {
            Button() {
              Row({ space: 6 }) {
                Image($r('app.media.ic_download'))
                  .width(15)
                  .height(15)
                  .fillColor(Palette.textPrimary)
                Text('导出备份')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Palette.textPrimary)
              }
            }
            .height(44)
            .backgroundColor(Palette.tonalSurface)
            .borderRadius(Radius.pill)
            .layoutWeight(1)
            .enabled(!this.busy)
            .onClick(() => {
              this.onExportBackup();
            })

            Button() {
              Row({ space: 6 }) {
                Image($r('app.media.ic_upload'))
                  .width(15)
                  .height(15)
                  .fillColor(Palette.textPrimary)
                Text('导入备份')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Palette.textPrimary)
              }
            }
            .height(44)
            .backgroundColor(Palette.tonalSurface)
            .borderRadius(Radius.pill)
            .layoutWeight(1)
            .enabled(!this.busy)
            .onClick(() => {
              this.onImportBackup();
            })
          }
          .width('100%')

          Text(`本机共 ${this.totalTaskCount} 项任务。数据仅保存在设备本机，不会上传第三方服务器。`)
            .fontSize(12)
            .fontColor(Palette.textMuted)
            .lineHeight(18)
            .width('100%')

          Button('恢复出厂设置')
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.danger)
            .backgroundColor(Palette.dangerSoft)
            .height(44)
            .borderRadius(Radius.pill)
            .width('100%')
            .onClick(() => {
              this.onFactoryReset();
            })
        }
        .width('100%')
        .padding(18)
        .backgroundColor(Palette.surface)
        .borderRadius(Radius.card)
        .border({ width: 0.8, color: Palette.cardHairline })
        .shadow(Elevation.card())

        // 6.5 隐私与协议
        this.sectionHeader('隐私与协议', $r('app.media.ic_user'), Palette.accentContainer, Palette.accentOnContainer)
        Column({ space: 12 }) {
          Row({ space: 10 }) {
            Button('查看《隐私政策》')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textPrimary)
              .backgroundColor(Palette.tonalSurface)
              .height(42)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.onOpenLegalDoc('privacy');
              })
            Button('查看《用户协议》')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textPrimary)
              .backgroundColor(Palette.tonalSurface)
              .height(42)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.onOpenLegalDoc('agreement');
              })
          }
          .width('100%')

          Text('本应用在本机运行，不收集、不上传你的任务与账号信息。点击可随时查阅完整政策文本。')
            .fontSize(12)
            .fontColor(Palette.textMuted)
            .lineHeight(18)
            .width('100%')
        }
        .width('100%')
        .padding(18)
        .backgroundColor(Palette.surface)
        .borderRadius(Radius.card)
        .border({ width: 0.8, color: Palette.cardHairline })
        .shadow(Elevation.card())

        // 7. About
        Row({ space: 14 }) {
          Image($r('app.media.startIcon'))
            .width(46)
            .height(46)
            .borderRadius(14)
          Column({ space: 3 }) {
            Text(`差点忘了 · v${APP_VERSION}`)
              .fontSize(15.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textPrimary)
            Text('Apple Liquid Glass 液态玻璃设计 · HarmonyOS NEXT 本机版')
              .fontSize(12)
              .fontColor(Palette.textMuted)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding(18)
        .backgroundColor(Palette.tonalSurface)
        .borderRadius(Radius.card)
      }
      .width('100%')
      .constraintSize({ maxWidth: 820 })
      .padding({ left: 18, right: 18, top: 82, bottom: 112 })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)

      // Floating Sticky Apple Liquid Glass Header (cards scroll smoothly under translucent frosted glass)
      Row({ space: 12 }) {
        Row() {
          Image($r('app.media.ic_close'))
            .width(16)
            .height(16)
            .fillColor(Palette.textPrimary)
            .rotate({ angle: this.closePressed ? 90 : 0 })
            .animation(iconAnim())
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .clip(true)
        .backgroundEffect(GlassMaterial.pill())
        .border({ width: 0.9, color: Palette.glassBorderStrong })
        .shadow(Elevation.pill())
        .justifyContent(FlexAlign.Center)
        .scale({ x: this.closePressed ? PressScale.icon : 1.0, y: this.closePressed ? PressScale.icon : 1.0 })
        .animation(pressAnim())
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.closePressed = true;
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.closePressed = false;
          }
        })
        .onClick(() => {
          this.onClose();
        })

        Column({ space: 2 }) {
          Text('设置与账号')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)
            .letterSpacing(-0.3)
          Text(`差点忘了 v${APP_VERSION} · 所有数据与提醒均在本机运行`)
            .fontSize(11.5)
            .fontColor(Palette.textMuted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .constraintSize({ maxWidth: 820 })
      .padding({ left: 18, right: 18, top: 14, bottom: 12 })
      .backgroundEffect(GlassMaterial.toolbar())
      .border({ width: { bottom: 0.8 }, color: Palette.glassBorder })
    }
    .layoutWeight(1)
    .width('100%')
    .height('100%')
  }
}
