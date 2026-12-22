import { AppSettings, ChaoxingNoticeItem, TaskItem } from '../model/AppModels';
import {
  Palette,
  Radius,
  Elevation,
  GlassMaterial,
  PressScale,
  TABULAR_NUMS,
  pressAnim,
  iconAnim,
  stateAnim,
  easeOutCurve,
  rubberband,
  liquidSnapSpring,
  liquidIconSwapTransition,
} from '../common/AppTheme';
import {
  liquidPopTransition,
  liquidAccordionTransition,
  liquidSheetTransition,
  liquidBackdropTransition,
} from '../common/LiquidMotion';
import { KindFilterCounts, WalletFilterCounts, WalletSplitResult, isTaskDone, isTaskPinned, splitActiveAndArchived } from '../common/TaskLogic';
import { TaskRow } from './TaskRow';

interface WalletChip {
  key: string;
  label: string;
}

const WALLET_CHIPS: WalletChip[] = [
  { key: 'all', label: '全部' },
  { key: 'today', label: '今日' },
  { key: 'soon', label: '即将截止' },
  { key: 'exam', label: '考试' },
  { key: 'overdue', label: '已逾期' },
  { key: 'pinned', label: '已置顶' }
];

const KIND_CHIPS: WalletChip[] = [
  { key: 'homework', label: '作业' },
  { key: 'exam', label: '考试' },
  { key: 'quiz', label: '练习' },
  { key: 'sign', label: '签到' },
  { key: 'topic', label: '讨论' },
  { key: 'notice', label: '通知' },
  { key: 'chapter', label: '章节' },
  { key: 'other', label: '其他' }
];

@Component
export struct WalletListView {
  @Prop tasks: TaskItem[] = [];
  @Prop counts: WalletFilterCounts = { all: 0, today: 0, soon: 0, exam: 0, overdue: 0, pinned: 0, archived: 0 };
  @Prop settings: AppSettings;
  @Prop nowMs: number = Date.now();
  @Prop quickFilter: string = 'all';
  @Prop kindFilter: string = 'all';
  @Prop kindCounts: KindFilterCounts = {
    all: 0, homework: 0, exam: 0, quiz: 0, sign: 0, topic: 0, notice: 0, chapter: 0, other: 0
  };
  @Prop searchText: string = '';
  @Prop semesterOptions: SelectOption[] = [];
  @Prop semesterSelectedIndex: number = 0;
  @Prop semesterValueLabel: string = '全部学期';
  @Prop sortOptions: SelectOption[] = [];
  @Prop sortSelectedIndex: number = 0;
  @Prop sortValueLabel: string = '截止时间';
  @Prop selectMode: boolean = false;
  @Prop selectedTaskIds: string[] = [];
  @Prop calendarBusy: boolean = false;
  @Prop notices: ChaoxingNoticeItem[] = [];
  @Prop unreadNoticeCount: number = 0;
  @Prop chaoxingBusy: boolean = false;
  @Prop lastSyncSummary: string = '';

  onQuickFilterChange: (key: string) => void = (key: string) => {
  };
  onKindFilterChange: (key: string) => void = (key: string) => {
  };
  onSearchChange: (text: string) => void = (text: string) => {
  };
  onSemesterSelect: (index: number) => void = (index: number) => {
  };
  onSortSelect: (index: number) => void = (index: number) => {
  };
  onResetFilters: () => void = () => {
  };
  onToggleSelectMode: () => void = () => {
  };
  onSelectTask: (id: string) => void = (id: string) => {
  };
  onSelectAll: () => void = () => {
  };
  onBatchDelete: () => void = () => {
  };
  onBatchExportExams: () => void = () => {
  };
  onOpenPassDetail: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onToggleTask: (id: string) => void = (id: string) => {
  };
  onTogglePin: (id: string) => void = (id: string) => {
  };
  onEditTask: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onCalendarTask: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onCollapseTask: (id: string) => void = (id: string) => {
  };
  onRefreshChaoxing: () => void = () => {
  };
  onOpenNotice: (notice: ChaoxingNoticeItem) => void = (notice: ChaoxingNoticeItem) => {
  };
  onMarkNoticesSeen: () => void = () => {
  };
  onDeferTask: (id: string) => void = (id: string) => {
  };
  onDeleteTask: (id: string) => void = (id: string) => {
  };
  onClearCompleted: () => void = () => {
  };
  onQuickAdd: () => void = () => {
  };

  @State private showArchived: boolean = false;
  @State private pressedChipKey: string = '';
  @State private archivePressed: boolean = false;
  @State private searchFocused: boolean = false;
  @State private selectBtnPressed: boolean = false;
  @State private addOrbPressed: boolean = false;
  @State private mailBtnPressed: boolean = false;
  @State private mailClosePressed: boolean = false;
  @State private emptyCtaPressed: boolean = false;
  @State private showMail: boolean = false;
  @State private mailDragY: number = 0;
  @State private isMailDragging: boolean = false;
  private mailPrevY: number = 0;
  private mailPrevMs: number = 0;
  private mailInstantVy: number = 0;

  private countForKind(key: string): number {
    if (key === 'homework') {
      return this.kindCounts.homework;
    }
    if (key === 'exam') {
      return this.kindCounts.exam;
    }
    if (key === 'quiz') {
      return this.kindCounts.quiz;
    }
    if (key === 'sign') {
      return this.kindCounts.sign;
    }
    if (key === 'topic') {
      return this.kindCounts.topic;
    }
    if (key === 'notice') {
      return this.kindCounts.notice;
    }
    if (key === 'chapter') {
      return this.kindCounts.chapter;
    }
    if (key === 'other') {
      return this.kindCounts.other;
    }
    return this.kindCounts.all;
  }

  private visibleKindChips(): WalletChip[] {
    const result: WalletChip[] = [];
    for (const chip of KIND_CHIPS) {
      if (this.countForKind(chip.key) > 0) {
        result.push(chip);
      }
    }
    return result;
  }

  private countForChip(key: string): number {
    if (key === 'today') {
      return this.counts.today;
    }
    if (key === 'soon') {
      return this.counts.soon;
    }
    if (key === 'exam') {
      return this.counts.exam;
    }
    if (key === 'overdue') {
      return this.counts.overdue;
    }
    if (key === 'pinned') {
      return this.counts.pinned;
    }
    return this.counts.all;
  }

  private hasActiveFilter(): boolean {
    return this.searchText.trim().length > 0 ||
      this.quickFilter !== 'all' ||
      this.kindFilter !== 'all' ||
      this.semesterSelectedIndex > 0 ||
      this.settings.dateRangeEnabled ||
      !this.settings.showChaoxingHomework ||
      !this.settings.showChaoxingExam ||
      !this.settings.showChaoxingChapter ||
      !this.settings.showChaoxingQuiz ||
      !this.settings.showChaoxingTopic ||
      !this.settings.showChaoxingSign ||
      !this.settings.showChaoxingNotice;
  }

  private splitTasks(): WalletSplitResult {
    return splitActiveAndArchived(this.tasks);
  }

  @Builder
  swipeStartAction(task: TaskItem) {
    Row() {
      Button() {
        Row({ space: 6 }) {
          Image($r('app.media.ic_check'))
            .width(15)
            .height(15)
            .fillColor(Palette.textOnAccent)
          Text(isTaskDone(task) ? '恢复' : '完成')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textOnAccent)
        }
      }
      .height('100%')
      .padding({ left: 18, right: 18 })
      .backgroundColor(isTaskDone(task) ? Palette.accent : Palette.teal)
      .borderRadius(Radius.card)
      .onClick(() => {
        this.onToggleTask(task.id);
      })
    }
    .padding({ right: 8 })
    .height('100%')
  }

  @Builder
  swipeEndActions(task: TaskItem) {
    Row({ space: 6 }) {
      if (!isTaskDone(task)) {
        Button() {
          Column({ space: 3 }) {
            Image($r('app.media.ic_pin'))
              .width(15)
              .height(15)
              .fillColor(Palette.textOnAccent)
            Text(isTaskPinned(task) ? '取消置顶' : '置顶')
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textOnAccent)
          }
        }
        .height('100%')
        .width(64)
        .backgroundColor(Palette.passIndigo)
        .borderRadius(Radius.card)
        .onClick(() => {
          this.onTogglePin(task.id);
        })

        Button() {
          Column({ space: 3 }) {
            Image($r('app.media.ic_clock'))
              .width(15)
              .height(15)
              .fillColor(Palette.textOnAccent)
            Text('延1天')
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textOnAccent)
          }
        }
        .height('100%')
        .width(60)
        .backgroundColor(Palette.orange)
        .borderRadius(Radius.card)
        .onClick(() => {
          this.onDeferTask(task.id);
        })
      }

      Button() {
        Column({ space: 3 }) {
          Image($r('app.media.ic_trash'))
            .width(15)
            .height(15)
            .fillColor(Palette.textOnAccent)
          Text('删除')
            .fontSize(10.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textOnAccent)
        }
      }
      .height('100%')
      .width(60)
      .backgroundColor(Palette.danger)
      .borderRadius(Radius.card)
      .onClick(() => {
        this.onDeleteTask(task.id);
      })
    }
    .padding({ left: 8 })
    .height('100%')
  }

  @Builder
  renderPassRow(task: TaskItem) {
    ListItem() {
      TaskRow({
        task: task,
        nowMs: this.nowMs,
        selectMode: this.selectMode,
        selected: this.selectedTaskIds.indexOf(task.id) >= 0,
        onSelect: (id: string) => {
          this.onSelectTask(id);
        },
        onOpen: (item: TaskItem) => {
          this.onOpenPassDetail(item);
        },
        onToggle: (id: string) => {
          this.onToggleTask(id);
        },
        onEdit: (item: TaskItem) => {
          this.onEditTask(item);
        },
        onCalendar: (item: TaskItem) => {
          this.onCalendarTask(item);
        },
        onCollapse: (id: string) => {
          this.onCollapseTask(id);
        }
      })
    }
    .swipeAction(
      this.selectMode
        ? {}
        : {
          start: {
            builder: () => {
              this.swipeStartAction(task);
            }
          },
          end: {
            builder: () => {
              this.swipeEndActions(task);
            }
          }
        }
    )
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
    Column({ space: 10 }) {
      // Spotlight-style Soft Search Bar + Multi-select + Quick-Add '+' Orb (keeps bottom dock stationary!)
      Row({ space: 8 }) {
        Row({ space: 10 }) {
          Image($r('app.media.ic_search'))
            .width(16)
            .height(16)
            .fillColor(this.searchFocused ? Palette.textPrimary : Palette.textMuted)
            .scale({ x: this.searchFocused ? 1.12 : 1.0, y: this.searchFocused ? 1.12 : 1.0 })
            .animation(iconAnim())
          TextInput({ text: this.searchText, placeholder: '搜索课程、任务或考试…' })
            .fontSize(14)
            .fontColor(Palette.textPrimary)
            .placeholderColor(Palette.textMuted)
            .backgroundColor(Color.Transparent)
            .layoutWeight(1)
            .height(42)
            .padding({ left: 0, right: 0 })
            .onEditChange((isEditing: boolean) => {
              this.searchFocused = isEditing;
            })
            .onChange((value: string) => {
              this.onSearchChange(value);
            })
          if (this.searchText.length > 0) {
            Row() {
              Image($r('app.media.ic_close'))
                .width(12)
                .height(12)
                .fillColor(Palette.textSecondary)
            }
            .width(24)
            .height(24)
            .borderRadius(12)
            .backgroundColor(Palette.surface)
            .justifyContent(FlexAlign.Center)
            .transition(liquidPopTransition())
            .onClick(() => {
              this.onSearchChange('');
            })
          }
        }
        .layoutWeight(1)
        .padding({ left: 15, right: 10 })
        .borderRadius(Radius.pill)
        .clip(true)
        .backgroundEffect(GlassMaterial.pill())
        .border({ width: this.searchFocused ? 1.1 : 0.8, color: this.searchFocused ? Palette.glassBorderStrong : Palette.glassBorder })
        .shadow(Elevation.pill())
        .animation(stateAnim())

        Button(this.selectMode ? '完成' : '多选')
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.selectMode ? Palette.inkBtnFg : Palette.textSecondary)
          .backgroundColor(this.selectMode ? Palette.inkBtnBg : Palette.glassSurface)
          .border({ width: 0.8, color: this.selectMode ? Palette.inkBtnBg : Palette.glassBorder })
          .height(42)
          .borderRadius(Radius.pill)
          .padding({ left: 14, right: 14 })
          .shadow(Elevation.pill())
          .scale({ x: this.selectBtnPressed ? PressScale.button : 1.0, y: this.selectBtnPressed ? PressScale.button : 1.0 })
          .animation(pressAnim())
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.selectBtnPressed = true;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.selectBtnPressed = false;
            }
          })
          .onClick(() => {
            this.onToggleSelectMode();
          })

        Row() {
          Image($r('app.media.ic_plus'))
            .width(17)
            .height(17)
            .fillColor(Palette.inkBtnFg)
            .rotate({ angle: this.addOrbPressed ? 45 : 0 })
            .animation(iconAnim())
        }
        .width(42)
        .height(42)
        .borderRadius(21)
        .backgroundColor(Palette.inkBtnBg)
        .justifyContent(FlexAlign.Center)
        .scale({ x: this.addOrbPressed ? PressScale.icon : 1.0, y: this.addOrbPressed ? PressScale.icon : 1.0 })
        .animation(pressAnim())
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.addOrbPressed = true;
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.addOrbPressed = false;
          }
        })
        .onClick(() => {
          this.onQuickAdd();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 4 })

      // Horizontal Filter Chips with tactile press & tabular counts
      Scroll() {
        Row({ space: 8 }) {
          ForEach(WALLET_CHIPS, (chip: WalletChip) => {
            Row({ space: 6 }) {
              if (this.quickFilter === chip.key) {
                Image($r('app.media.ic_check'))
                  .width(13)
                  .height(13)
                  .fillColor(Palette.inkBtnFg)
                  .transition(liquidIconSwapTransition())
              }
              Text(chip.label)
                .fontSize(13)
                .fontWeight(this.quickFilter === chip.key ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.quickFilter === chip.key ? Palette.inkBtnFg : Palette.textSecondary)
              if (this.countForChip(chip.key) > 0) {
                Text(`${this.countForChip(chip.key)}`)
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontFeature(TABULAR_NUMS)
                  .fontColor(
                    this.quickFilter === chip.key
                      ? Palette.inkBtnFg
                      : (chip.key === 'overdue' ? Palette.danger : Palette.textMuted)
                  )
              }
            }
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(this.quickFilter === chip.key ? Palette.inkBtnBg : Palette.surface)
            .borderRadius(Radius.pill)
            .border({
              width: 0.8,
              color: this.quickFilter === chip.key ? Palette.inkBtnBg : Palette.cardHairline,
            })
            .shadow(Elevation.pill())
            .scale({ x: this.pressedChipKey === chip.key ? PressScale.button : 1.0, y: this.pressedChipKey === chip.key ? PressScale.button : 1.0 })
            .animation(pressAnim())
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.pressedChipKey = chip.key;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.pressedChipKey = '';
              }
            })
            .onClick(() => {
              this.onQuickFilterChange(chip.key);
            })
          }, (chip: WalletChip) => chip.key)
        }
        .padding({ left: 16, right: 16 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      // 航院通「只看」分类：全部 / 作业 / 考试 / 练习 / 签到 / 讨论 / 通知 / 章节 / 其他
      Scroll() {
        Row({ space: 2 }) {
          Text('只看')
            .fontSize(11)
            .fontColor(Palette.textMuted)
            .padding({ right: 4 })
          Text('全部')
            .fontSize(12)
            .fontWeight(this.kindFilter === 'all' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.kindFilter === 'all' ? Palette.textPrimary : Palette.textSecondary)
            .backgroundColor(this.kindFilter === 'all' ? Palette.tonalSurface : Color.Transparent)
            .borderRadius(Radius.pill)
            .height(28)
            .padding({ left: 10, right: 10 })
            .animation(stateAnim())
            .onClick(() => {
              this.onKindFilterChange('all');
            })
          ForEach(this.visibleKindChips(), (chip: WalletChip) => {
            Text(chip.label)
              .fontSize(12)
              .fontWeight(this.kindFilter === chip.key ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.kindFilter === chip.key ? Palette.textPrimary : Palette.textSecondary)
              .backgroundColor(this.kindFilter === chip.key ? Palette.tonalSurface : Color.Transparent)
              .borderRadius(Radius.pill)
              .height(28)
              .padding({ left: 10, right: 10 })
              .animation(stateAnim())
              .onClick(() => {
                this.onKindFilterChange(chip.key);
              })
          }, (chip: WalletChip) => chip.key)
        }
        .padding({ left: 16, right: 16 })
        .alignItems(VerticalAlign.Center)
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .margin({ top: 4 })

      // Compact Unified Toolbar: Semester + Sort + Notices + Reset (saves vertical space for more cards!)
      Row({ space: 8 }) {
        Select(this.semesterOptions)
          .selected(this.semesterSelectedIndex)
          .value(this.semesterValueLabel)
          .font({ size: 12, weight: FontWeight.Medium })
          .fontColor(Palette.textPrimary)
          .backgroundColor(Palette.tonalSurface)
          .border({ width: 0.6, color: Palette.cardHairline })
          .borderRadius(Radius.pill)
          .height(32)
          .onSelect((index: number) => {
            this.onSemesterSelect(index);
          })

        Select(this.sortOptions)
          .selected(this.sortSelectedIndex)
          .value(this.sortValueLabel)
          .font({ size: 12, weight: FontWeight.Medium })
          .fontColor(Palette.textPrimary)
          .backgroundColor(Palette.tonalSurface)
          .border({ width: 0.6, color: Palette.cardHairline })
          .borderRadius(Radius.pill)
          .height(32)
          .onSelect((index: number) => {
            this.onSortSelect(index);
          })

        Blank()

        if (this.hasActiveFilter()) {
          Text('重置')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)
            .padding({ left: 6, right: 6, top: 5, bottom: 5 })
            .transition(liquidPopTransition())
            .onClick(() => {
              this.onResetFilters();
            })
        }

        Row({ space: 4 }) {
          Text('消息')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.textPrimary)
          if (this.unreadNoticeCount > 0) {
            Row()
              .width(6.5)
              .height(6.5)
              .borderRadius(3.5)
              .backgroundColor(Palette.danger)
          }
        }
        .height(32)
        .padding({ left: 11, right: 11 })
        .backgroundColor(Palette.tonalSurface)
        .border({ width: 0.6, color: Palette.cardHairline })
        .borderRadius(Radius.pill)
        .scale({ x: this.mailBtnPressed ? PressScale.button : 1.0, y: this.mailBtnPressed ? PressScale.button : 1.0 })
        .animation(pressAnim())
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.mailBtnPressed = true;
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.mailBtnPressed = false;
          }
        })
        .onClick(() => {
          this.showMail = true;
          this.onMarkNoticesSeen();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      // Batch selection bar with crisp accordion entrance
      if (this.selectMode) {
        Row({ space: 8 }) {
          Text(`已选 ${this.selectedTaskIds.length} 项`)
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.accentOnContainer)
            .fontFeature(TABULAR_NUMS)
          Blank()
          Button('全选')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.accentOnContainer)
            .backgroundColor(Palette.surface)
            .height(34)
            .borderRadius(Radius.pill)
            .padding({ left: 14, right: 14 })
            .onClick(() => {
              this.onSelectAll();
            })
          Button(this.calendarBusy ? '写入中…' : '考试入日历')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.orange)
            .backgroundColor(Palette.orangeSoft)
            .height(34)
            .borderRadius(Radius.pill)
            .padding({ left: 14, right: 14 })
            .enabled(!this.calendarBusy && this.selectedTaskIds.length > 0)
            .onClick(() => {
              this.onBatchExportExams();
            })
          Button('删除')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textOnAccent)
            .backgroundColor(Palette.danger)
            .height(34)
            .borderRadius(Radius.pill)
            .padding({ left: 14, right: 14 })
            .enabled(this.selectedTaskIds.length > 0)
            .onClick(() => {
              this.onBatchDelete();
            })
        }
        .width('100%')
        .padding({ left: 16, right: 14, top: 10, bottom: 10 })
        .backgroundColor(Palette.accentContainer)
        .borderRadius(Radius.card)
        .border({ width: 0.8, color: Palette.accentSoft })
        .margin({ left: 16, right: 16 })
        .transition(liquidAccordionTransition())
      }

      // Floating horizontal pass cards separated purely by negative space
      if (this.splitTasks().active.length === 0 && this.splitTasks().archived.length === 0) {
        Column({ space: 12 }) {
          Row() {
            Image($r('app.media.ic_wallet'))
              .width(26)
              .height(26)
              .fillColor(Palette.accentOnContainer)
          }
          .width(56)
          .height(56)
          .borderRadius(20)
          .backgroundColor(Palette.accentContainer)
          .border({ width: 0.8, color: Palette.glassBorder })
          .justifyContent(FlexAlign.Center)

          Text(this.hasActiveFilter() ? '没有匹配的票卡' : '票夹里还是空的')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)

          Text(this.hasActiveFilter() ? '清空搜索词或重置筛选条件试试' : '点底部 + 按钮新建卡片，或点右上角同步学习通')
            .fontSize(13)
            .fontColor(Palette.textMuted)
            .textAlign(TextAlign.Center)

          Button(this.hasActiveFilter() ? '重置筛选' : '添加到票夹')
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.inkBtnFg)
            .backgroundColor(Palette.inkBtnBg)
            .height(42)
            .borderRadius(Radius.pill)
            .padding({ left: 24, right: 24 })
            .margin({ top: 4 })
            .scale({ x: this.emptyCtaPressed ? PressScale.button : 1.0, y: this.emptyCtaPressed ? PressScale.button : 1.0 })
            .animation(pressAnim())
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.emptyCtaPressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.emptyCtaPressed = false;
              }
            })
            .onClick(() => {
              if (this.hasActiveFilter()) {
                this.onResetFilters();
              } else {
                this.onQuickAdd();
              }
            })
        }
        .width('92%')
        .padding({ left: 24, right: 24, top: 36, bottom: 36 })
        .backgroundColor(Palette.surface)
        .borderRadius(Radius.pass)
        .border({ width: 0.8, color: Palette.cardHairline })
        .shadow(Elevation.card())
        .margin({ top: 18 })
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 12 }) {
          ForEach(this.splitTasks().active, (task: TaskItem) => {
            this.renderPassRow(task)
          }, (task: TaskItem) => `act-${task.id}-${task.updatedAt}-${this.selectMode}-${this.selectedTaskIds.indexOf(task.id) >= 0}`)

          if (this.splitTasks().archived.length > 0) {
            ListItem() {
              Row({ space: 10 }) {
                Text('已归档票卡')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.textPrimary)
                Text(`${this.splitTasks().archived.length}`)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontFeature(TABULAR_NUMS)
                  .fontColor(Palette.teal)
                  .backgroundColor(Palette.tealSoft)
                  .padding({ left: 10, right: 10, top: 3, bottom: 3 })
                  .borderRadius(Radius.pill)
                Blank()
                if (this.showArchived) {
                  Text('清空')
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Palette.danger)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .onClick(() => {
                      this.onClearCompleted();
                    })
                }
                Image($r('app.media.ic_chevron_down'))
                  .width(16)
                  .height(16)
                  .fillColor(Palette.textSecondary)
                  .rotate({ angle: this.showArchived ? 180 : 0 })
                  .animation(stateAnim())
              }
              .width('100%')
              .padding({ left: 16, right: 14, top: 13, bottom: 13 })
              .backgroundColor(Palette.surface)
              .borderRadius(Radius.card)
              .border({ width: 0.8, color: Palette.cardHairline })
              .shadow(Elevation.card())
              .scale({ x: this.archivePressed ? PressScale.row : 1.0, y: this.archivePressed ? PressScale.row : 1.0 })
              .animation(pressAnim())
              .margin({ top: 6 })
              .onTouch((event: TouchEvent) => {
                if (event.type === TouchType.Down) {
                  this.archivePressed = true;
                } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                  this.archivePressed = false;
                }
              })
              .onClick(() => {
                this.getUIContext().animateTo({ duration: 220, curve: easeOutCurve() }, () => {
                  this.showArchived = !this.showArchived;
                });
              })
            }

            if (this.showArchived) {
              ForEach(this.splitTasks().archived, (task: TaskItem) => {
                this.renderPassRow(task)
              }, (task: TaskItem) => `arch-${task.id}-${task.updatedAt}-${this.selectMode}-${this.selectedTaskIds.indexOf(task.id) >= 0}`)
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 148 })
        .scrollBar(BarState.Off)
      }
    }
    .layoutWeight(1)
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: 920 })

      if (this.showMail) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Palette.overlay)
          .transition(liquidBackdropTransition())
          .onClick(() => {
            this.showMail = false;
          })
        Column({ space: 12 }) {
          // Interactive swipe-down handle for Notices Liquid Glass Sheet
          Row() {
            Row()
              .width(36)
              .height(4)
              .borderRadius(2)
              .backgroundColor(Palette.borderStrong)
          }
          .width('100%')
          .height(22)
          .justifyContent(FlexAlign.Center)
          .gesture(
            PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 6 })
              .onActionStart(() => {
                this.isMailDragging = true;
                this.mailPrevY = 0;
                this.mailPrevMs = Date.now();
                this.mailInstantVy = 0;
                this.mailDragY = 0;
              })
              .onActionUpdate((event: GestureEvent) => {
                const now: number = Date.now();
                const dt: number = Math.max(4, now - this.mailPrevMs);
                const sampleVy: number = (event.offsetY - this.mailPrevY) / dt;
                this.mailInstantVy = this.mailInstantVy * 0.4 + sampleVy * 0.6;
                this.mailPrevY = event.offsetY;
                this.mailPrevMs = now;
                this.mailDragY = event.offsetY < 0 ? rubberband(event.offsetY, 100, 0.28) : event.offsetY;
              })
              .onActionEnd(() => {
                const shouldClose: boolean = this.mailDragY >= 72 || (this.mailDragY > 28 && this.mailInstantVy > 0.42);
                this.isMailDragging = false;
                if (shouldClose) {
                  this.showMail = false;
                  this.mailDragY = 0;
                } else {
                  this.mailDragY = 0;
                }
              })
              .onActionCancel(() => {
                this.isMailDragging = false;
                this.mailDragY = 0;
              })
          )

          Row() {
            Text('学习通消息')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textPrimary)
              .layoutWeight(1)
            Row() {
              Image($r('app.media.ic_close'))
                .width(15)
                .height(15)
                .fillColor(Palette.textSecondary)
                .rotate({ angle: this.mailClosePressed ? 90 : 0 })
                .animation(iconAnim())
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(Palette.tonalSurface)
            .justifyContent(FlexAlign.Center)
            .scale({ x: this.mailClosePressed ? PressScale.icon : 1.0, y: this.mailClosePressed ? PressScale.icon : 1.0 })
            .animation(pressAnim())
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.mailClosePressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.mailClosePressed = false;
              }
            })
            .onClick(() => {
              this.showMail = false;
            })
          }
          .width('100%')
          if (this.notices.length === 0) {
            Text('同步后会显示学习通通知中心最近消息。应用只读取，不代为标记平台已读。')
              .fontSize(13)
              .fontColor(Palette.textMuted)
              .width('100%')
          } else {
            List({ space: 8 }) {
              ForEach(this.notices, (notice: ChaoxingNoticeItem) => {
                ListItem() {
                  Column({ space: 4 }) {
                    Text(notice.title)
                      .fontSize(14)
                      .fontWeight(notice.unread ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(Palette.textPrimary)
                      .width('100%')
                    if (notice.sender.length > 0 || notice.content.length > 0) {
                      Text((notice.sender.length > 0 ? notice.sender + ' · ' : '') + notice.content)
                        .fontSize(12)
                        .fontColor(Palette.textSecondary)
                        .maxLines(3)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor(Palette.tonalSurface)
                  .borderRadius(Radius.md)
                  .onClick(() => {
                    this.showMail = false;
                    this.onOpenNotice(notice);
                  })
                }
              }, (notice: ChaoxingNoticeItem) => notice.id.length > 0 ? notice.id : notice.title)
            }
            .width('100%')
            .layoutWeight(1)
            .scrollBar(BarState.Off)
          }
        }
        .width('100%')
        .height('72%')
        .padding({ left: 20, right: 20, top: 8, bottom: 20 })
        .borderRadius({ topLeft: Radius.sheet, topRight: Radius.sheet })
        .clip(true)
        .backgroundEffect(GlassMaterial.sheet())
        .border({ width: { top: 1.0, left: 0.8, right: 0.8 }, color: Palette.glassBorderStrong })
        .shadow(Elevation.sheet())
        .translate({ y: this.mailDragY })
        .animation(this.isMailDragging ? { duration: 0 } : { curve: liquidSnapSpring() })
        .transition(liquidSheetTransition())
      }
    }
    .layoutWeight(1)
    .width('100%')
  }
}
