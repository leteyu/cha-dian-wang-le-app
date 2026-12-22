import { TaskItem } from '../model/AppModels';
import { Palette, Radius, Elevation, GlassMaterial, PressScale, TABULAR_NUMS, pressAnim, iconAnim, stateAnim, rubberband, liquidSnapSpring, liquidIconSwapTransition } from '../common/AppTheme';
import { liquidSheetTransition, liquidBackdropTransition, liquidPopTransition } from '../common/LiquidMotion';
import { formatDueLabel, formatFullDateTime, parseDueMs } from '../common/DateUtils';
import { dueTone, isTaskDone, isTaskPinned, taskCountdownText, taskFactText, taskScoreText } from '../common/TaskLogic';

const PROGRESS_MILESTONES: number[] = [0, 25, 50, 75, 100];

@Component
export struct PassDetailSheet {
  @Prop task: TaskItem;
  @Prop nowMs: number = Date.now();
  @Prop calendarBusy: boolean = false;

  onClose: () => void = () => {
  };
  onToggleDone: (id: string) => void = (id: string) => {
  };
  onTogglePin: (id: string) => void = (id: string) => {
  };
  onUpdateProgress: (id: string, progress: number) => void = (id: string, progress: number) => {
  };
  onStartFocus: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onDefer: (id: string) => void = (id: string) => {
  };
  onCalendar: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onOpenExternal: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onEdit: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onDelete: (id: string) => void = (id: string) => {
  };

  @State private confirmDelete: boolean = false;
  @State private pressedMilestone: number = -1;
  @State private primaryBtnPressed: boolean = false;
  @State private focusBtnPressed: boolean = false;
  @State private pinBtnPressed: boolean = false;
  @State private closeBtnPressed: boolean = false;
  @State private pressedSecAction: string = '';
  @State private sheetDragY: number = 0;
  @State private isSheetDragging: boolean = false;
  private sheetScroller: Scroller = new Scroller();
  private pullStartedAtTop: boolean = false;
  private prevDragY: number = 0;
  private prevDragMs: number = 0;
  private instantVy: number = 0;

  private isSheetAtTop(): boolean {
    try {
      return this.sheetScroller.currentOffset().yOffset <= 2;
    } catch (_err) {
      return true;
    }
  }

  private meshStart(): string {
    if (isTaskDone(this.task)) {
      return '#E5F7EC';
    }
    const tone: number = dueTone(this.task, this.nowMs);
    if (tone === 2) {
      return '#FBF0F3';
    }
    if (this.task.type === '考试' || this.task.sourceKind === 'exam') {
      return '#F3F0FC';
    }
    if (tone === 1) {
      return '#EEF0F6';
    }
    if (this.task.type === '章节学习') {
      return '#E5F7EC';
    }
    return '#EFF1F7';
  }

  private meshMid(): string {
    if (isTaskDone(this.task)) {
      return '#9FE4B8';
    }
    const tone: number = dueTone(this.task, this.nowMs);
    if (tone === 2) {
      return '#F7C6D0';
    }
    if (this.task.type === '考试' || this.task.sourceKind === 'exam') {
      return '#D8CBFA';
    }
    if (tone === 1) {
      return '#E6EFEA';
    }
    if (this.task.type === '章节学习') {
      return '#9FE4B8';
    }
    return '#DDEBF9';
  }

  private meshEnd(): string {
    if (isTaskDone(this.task)) {
      return '#E7E08E';
    }
    const tone: number = dueTone(this.task, this.nowMs);
    if (tone === 2) {
      return '#F29A7E';
    }
    if (this.task.type === '考试' || this.task.sourceKind === 'exam') {
      return '#9EB6F9';
    }
    if (tone === 1) {
      return '#F4B86A';
    }
    if (this.task.type === '章节学习') {
      return '#E7E08E';
    }
    return '#88C2F8';
  }

  private timeOrRaw(value: string): string {
    if (value.length === 0) {
      return '未设置';
    }
    if (/^\d{4}-\d{2}-\d{2}$/.test(value)) {
      return value;
    }
    const ms: number = parseDueMs(value);
    return Number.isFinite(ms) ? formatFullDateTime(ms) : value;
  }

  private deadlineDisplay(): string {
    return this.timeOrRaw(this.task.dueAt);
  }

  private hasExternalLink(): boolean {
    // 学习通任务一律提供“打开学习通”入口：有任务点 URL 时应用内直达，
    // 没有 URL 时退回学习通 App / 官网，保证任何学习通任务都能一键跳转。
    return this.task.source === 'chaoxing';
  }

  /** 是否带有可直达的学习通任务点页面（作业详情页 / 章节任务点页 / 考试详情页）。 */
  private hasDirectTaskUrl(): boolean {
    return /^https?:\/\/([a-z0-9-]+\.)*(chaoxing|xuexitong)\.com\//i.test(this.task.webUrl.trim()) ||
      /^https?:\/\/([a-z0-9-]+\.)*(chaoxing|xuexitong)\.com\//i.test(this.task.sourceUrl.trim());
  }

  /**
   * 旧版本同步的任务没有保存链接，但可按来源信息推导出该任务所在的学习通官方页面：
   * 考试 → 考试列表页；作业/章节 → 该课程页（courseid:clazzid 来自 courseKey）。
   * 与 Index.fallbackChaoxingUrl 的推导规则保持一致。
   */
  private hasDerivableTaskUrl(): boolean {
    if (this.task.source !== 'chaoxing') {
      return false;
    }
    if (this.task.sourceKind === 'exam' || this.task.type === '考试') {
      return true;
    }
    const parts: string[] = this.task.courseKey.split(':');
    return parts.length >= 2 && parts[0].length > 0 && parts[1].length > 0;
  }

  private canAddCalendar(): boolean {
    return (this.task.type === '考试' || this.task.sourceKind === 'exam') &&
      (this.task.startAt.length > 0 || this.task.dueAt.length > 0);
  }

  @Builder
  infoRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontColor(Palette.textMuted)
      Blank()
      Text(value)
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.textPrimary)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: '68%' })
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        // Interactive drag handle zone for swipe-down-to-dismiss
        Row() {
          Row()
            .width(36)
            .height(4)
            .borderRadius(2)
            .backgroundColor(Palette.borderStrong)
        }
        .width('100%')
        .height(24)
        .justifyContent(FlexAlign.Center)
        .gesture(
          PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 6 })
            .onActionStart(() => {
              this.isSheetDragging = true;
              this.prevDragMs = Date.now();
              this.prevDragY = 0;
              this.instantVy = 0;
              this.sheetDragY = 0;
            })
            .onActionUpdate((event: GestureEvent) => {
              const now: number = Date.now();
              const dt: number = Math.max(4, now - this.prevDragMs);
              const sampleVy: number = (event.offsetY - this.prevDragY) / dt;
              this.instantVy = this.instantVy * 0.4 + sampleVy * 0.6;
              this.prevDragY = event.offsetY;
              this.prevDragMs = now;
              if (event.offsetY < 0) {
                this.sheetDragY = rubberband(event.offsetY, 120, 0.28);
              } else {
                this.sheetDragY = event.offsetY;
              }
            })
            .onActionEnd(() => {
              const shouldClose: boolean = this.sheetDragY >= 72 || (this.sheetDragY > 30 && this.instantVy > 0.42);
              this.isSheetDragging = false;
              if (shouldClose) {
                this.onClose();
              } else {
                this.sheetDragY = 0;
              }
            })
            .onActionCancel(() => {
              this.isSheetDragging = false;
              this.sheetDragY = 0;
            })
        )

        Scroll(this.sheetScroller) {
          Column({ space: 18 }) {
            // Iridescent Landscape Mesh Card Header (matching Carousel & Expanded Detail DNA)
            Stack({ alignContent: Alignment.Center }) {
              Row()
                .width(172)
                .height(172)
                .borderRadius(86)
                .backgroundColor('#52FFFFFF')
                .position({ x: '52%', y: -38 })

              Row()
                .width(126)
                .height(126)
                .borderRadius(63)
                .backgroundColor('#40FFFFFF')
                .position({ x: -24, y: '48%' })

              Column({ space: 12 }) {
                Row({ space: 8 }) {
                  Text(this.task.type)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#1A1D24')
                    .backgroundColor('#4DFFFFFF')
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .borderRadius(Radius.pill)

                  if (isTaskPinned(this.task)) {
                    Text('已置顶')
                      .fontSize(11)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#1A1D24')
                      .backgroundColor('#80FFFFFF')
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .borderRadius(Radius.pill)
                      .transition(liquidIconSwapTransition())
                  }

                  Blank()

                  Row() {
                    Image($r('app.media.ic_pin'))
                      .width(15)
                      .height(15)
                      .fillColor(isTaskPinned(this.task) ? '#D97706' : '#1A1D24')
                      .rotate({ angle: isTaskPinned(this.task) ? 0 : -35 })
                      .animation(iconAnim())
                  }
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .backgroundColor('#4DFFFFFF')
                  .justifyContent(FlexAlign.Center)
                  .scale({ x: this.pinBtnPressed ? PressScale.icon : 1.0, y: this.pinBtnPressed ? PressScale.icon : 1.0 })
                  .animation(iconAnim())
                  .onTouch((event: TouchEvent) => {
                    if (event.type === TouchType.Down) {
                      this.pinBtnPressed = true;
                    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                      this.pinBtnPressed = false;
                    }
                  })
                  .onClick(() => {
                    this.onTogglePin(this.task.id);
                  })

                  Row() {
                    Image($r('app.media.ic_close'))
                      .width(14)
                      .height(14)
                      .fillColor('#1A1D24')
                      .rotate({ angle: this.closeBtnPressed ? 90 : 0 })
                      .animation(iconAnim())
                  }
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .backgroundColor('#4DFFFFFF')
                  .justifyContent(FlexAlign.Center)
                  .scale({ x: this.closeBtnPressed ? PressScale.icon : 1.0, y: this.closeBtnPressed ? PressScale.icon : 1.0 })
                  .animation(pressAnim())
                  .onTouch((event: TouchEvent) => {
                    if (event.type === TouchType.Down) {
                      this.closeBtnPressed = true;
                    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                      this.closeBtnPressed = false;
                    }
                  })
                  .onClick(() => {
                    this.onClose();
                  })
                }
                .width('100%')

                Column({ space: 4 }) {
                  if (this.task.course.length > 0) {
                    Text(this.task.course)
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#4E5563')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  Text(this.task.title)
                    .fontSize(20)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#1A1D24')
                    .lineHeight(27)
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')

                Row() {
                  Text(
                    isTaskDone(this.task)
                      ? '已完成归档'
                      : (taskCountdownText(this.task, this.nowMs).length > 0
                        ? taskCountdownText(this.task, this.nowMs)
                        : (formatDueLabel(this.task.dueAt, this.nowMs) || '无截止限制'))
                  )
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#1A1D24')
                    .backgroundColor('#55FFFFFF')
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .borderRadius(Radius.pill)
                  Blank()
                  Row() {
                    Image($r('app.media.ic_spark'))
                      .width(13)
                      .height(13)
                      .fillColor('#1A1D24')
                      .opacity(0.78)
                  }
                  .width(26)
                  .height(26)
                  .borderRadius(13)
                  .backgroundColor('#52FFFFFF')
                  .border({ width: 0.8, color: '#70FFFFFF' })
                  .justifyContent(FlexAlign.Center)
                }
                .width('100%')

                Progress({ value: this.task.progress, total: 100, type: ProgressType.Linear })
                  .color('#1A1D24')
                  .backgroundColor('#4DFFFFFF')
                  .style({ strokeWidth: 4.5, enableSmoothEffect: true })
                  .width('100%')
              }
              .width('100%')
              .padding(20)
            }
            .width('100%')
            .borderRadius(22)
            .clip(true)
            .linearGradient({
              angle: 135,
              colors: [[this.meshStart(), 0.0], [this.meshMid(), 0.48], [this.meshEnd(), 1.0]]
            })
            .border({ width: 1, color: '#55FFFFFF' })
            .shadow(Elevation.card())

            // Quick Progress Milestone Strip
            Column({ space: 8 }) {
              Text('快速更新进度')
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textSecondary)
                .width('100%')

              Row({ space: 8 }) {
                ForEach(PROGRESS_MILESTONES, (stop: number) => {
                  Text(`${stop}%`)
                    .fontSize(12.5)
                    .fontWeight(this.task.progress === stop ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.task.progress === stop ? Palette.textOnAccent : Palette.textSecondary)
                    .backgroundColor(
                      this.task.progress === stop
                        ? (stop === 100 ? Palette.teal : Palette.accent)
                        : Palette.tonalSurface
                    )
                    .padding({ top: 9, bottom: 9 })
                    .textAlign(TextAlign.Center)
                    .fontFeature(TABULAR_NUMS)
                    .borderRadius(Radius.pill)
                    .border({ width: 0.8, color: this.task.progress === stop ? Color.Transparent : Palette.cardHairline })
                    .layoutWeight(1)
                    .scale({ x: this.pressedMilestone === stop ? PressScale.button : 1.0, y: this.pressedMilestone === stop ? PressScale.button : 1.0 })
                    .animation(stateAnim())
                    .onTouch((event: TouchEvent) => {
                      if (event.type === TouchType.Down) {
                        this.pressedMilestone = stop;
                      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                        this.pressedMilestone = -1;
                      }
                    })
                    .onClick(() => {
                      this.onUpdateProgress(this.task.id, stop);
                    })
                }, (stop: number) => `detail-stop-${stop}`)
              }
              .width('100%')
            }
            .width('100%')

            // Primary M3 Pill Actions
            Row({ space: 10 }) {
              Button(isTaskDone(this.task) ? '恢复为待办' : '标记已完成')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textOnAccent)
                .backgroundColor(isTaskDone(this.task) ? Palette.accent : Palette.teal)
                .height(46)
                .borderRadius(Radius.pill)
                .layoutWeight(1)
                .scale({ x: this.primaryBtnPressed ? PressScale.button : 1.0, y: this.primaryBtnPressed ? PressScale.button : 1.0 })
                .animation(pressAnim())
                .onTouch((event: TouchEvent) => {
                  if (event.type === TouchType.Down) {
                    this.primaryBtnPressed = true;
                  } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                    this.primaryBtnPressed = false;
                  }
                })
                .onClick(() => {
                  this.onToggleDone(this.task.id);
                })

              if (!isTaskDone(this.task)) {
                Button() {
                  Row({ space: 6 }) {
                    Image($r('app.media.ic_timer'))
                      .width(16)
                      .height(16)
                      .fillColor(Palette.accentOnContainer)
                      .rotate({ angle: this.focusBtnPressed ? -14 : 0 })
                      .animation(iconAnim())
                    Text('专注 25m')
                      .fontSize(14)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Palette.accentOnContainer)
                  }
                }
                .height(46)
                .backgroundColor(Palette.accentContainer)
                .borderRadius(Radius.pill)
                .layoutWeight(1)
                .scale({ x: this.focusBtnPressed ? PressScale.button : 1.0, y: this.focusBtnPressed ? PressScale.button : 1.0 })
                .animation(pressAnim())
                .onTouch((event: TouchEvent) => {
                  if (event.type === TouchType.Down) {
                    this.focusBtnPressed = true;
                  } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                    this.focusBtnPressed = false;
                  }
                })
                .onClick(() => {
                  this.onStartFocus(this.task);
                })
              }
            }
            .width('100%')

            // Secondary Action Pills
            Row({ space: 8 }) {
              if (!isTaskDone(this.task)) {
                Button('延后 1 天')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Palette.textPrimary)
                  .backgroundColor(Palette.tonalSurface)
                  .height(40)
                  .borderRadius(Radius.pill)
                  .layoutWeight(1)
                  .scale({ x: this.pressedSecAction === 'defer' ? PressScale.button : 1.0, y: this.pressedSecAction === 'defer' ? PressScale.button : 1.0 })
                  .animation(pressAnim())
                  .onTouch((event: TouchEvent) => {
                    this.pressedSecAction = event.type === TouchType.Down ? 'defer' : '';
                  })
                  .onClick(() => {
                    this.onDefer(this.task.id);
                  })
              }

              if (this.canAddCalendar()) {
                Button(this.calendarBusy ? '写入中…' : '加入日历')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.orange)
                  .backgroundColor(Palette.orangeSoft)
                  .height(40)
                  .borderRadius(Radius.pill)
                  .layoutWeight(1)
                  .enabled(!this.calendarBusy)
                  .scale({ x: this.pressedSecAction === 'cal' ? PressScale.button : 1.0, y: this.pressedSecAction === 'cal' ? PressScale.button : 1.0 })
                  .animation(pressAnim())
                  .onTouch((event: TouchEvent) => {
                    this.pressedSecAction = event.type === TouchType.Down ? 'cal' : '';
                  })
                  .onClick(() => {
                    this.onCalendar(this.task);
                  })
              }

              if (this.hasExternalLink()) {
                Button(this.hasDirectTaskUrl() || this.hasDerivableTaskUrl() ? '打开任务点' : '打开学习通')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.accent)
                  .backgroundColor(Palette.accentSoft)
                  .height(40)
                  .borderRadius(Radius.pill)
                  .layoutWeight(1)
                  .scale({ x: this.pressedSecAction === 'ext' ? PressScale.button : 1.0, y: this.pressedSecAction === 'ext' ? PressScale.button : 1.0 })
                  .animation(pressAnim())
                  .onTouch((event: TouchEvent) => {
                    this.pressedSecAction = event.type === TouchType.Down ? 'ext' : '';
                  })
                  .onClick(() => {
                    this.onOpenExternal(this.task);
                  })
              }

              Button('编辑')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.textPrimary)
                .backgroundColor(Palette.tonalSurface)
                .height(40)
                .borderRadius(Radius.pill)
                .layoutWeight(1)
                .scale({ x: this.pressedSecAction === 'edit' ? PressScale.button : 1.0, y: this.pressedSecAction === 'edit' ? PressScale.button : 1.0 })
                .animation(pressAnim())
                .onTouch((event: TouchEvent) => {
                  this.pressedSecAction = event.type === TouchType.Down ? 'edit' : '';
                })
                .onClick(() => {
                  this.onEdit(this.task);
                })
            }
            .width('100%')

            // Structured Pass Metadata Card
            Column({ space: 4 }) {
              this.infoRow('完成状态', isTaskDone(this.task) ? '已完成' : (this.task.sourceStatus === '待核对' ? '待核对' : '未完成'))
              if (this.task.sourceStatus.length > 0) {
                Divider().color(Palette.border)
                this.infoRow('平台状态', this.task.sourceStatus)
              }
              if (taskScoreText(this.task).length > 0) {
                Divider().color(Palette.border)
                this.infoRow('成绩', taskScoreText(this.task))
              }
              if (this.task.startAt.length > 0) {
                Divider().color(Palette.border)
                this.infoRow(this.task.type === '考试' ? '开考时间' : '开始时间', this.timeOrRaw(this.task.startAt))
              }
              Divider().color(Palette.border)
              this.infoRow(this.task.type === '考试' ? '交卷时间' : '截止时间', this.deadlineDisplay())
              if (this.task.course.length > 0) {
                Divider().color(Palette.border)
                this.infoRow('所属课程', this.task.course)
              }
              if (this.task.semester.length > 0) {
                Divider().color(Palette.border)
                this.infoRow('学期', this.task.semester)
              }
              if (taskFactText(this.task).length > 0) {
                Divider().color(Palette.border)
                this.infoRow('详细信息', taskFactText(this.task))
              }
              Divider().color(Palette.border)
              this.infoRow('任务来源', this.task.source === 'chaoxing'
                ? (this.task.sourceStatus.length > 0 ? `学习通 · ${this.task.sourceStatus}` : '学习通直连同步')
                : '本机手工创建')
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .backgroundColor(Palette.surface)
            .borderRadius(Radius.card)
            .border({ width: 0.8, color: Palette.cardHairline })
            .shadow(Elevation.pill())

            if (this.task.note.length > 0) {
              Column({ space: 6 }) {
                Text('备注说明')
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.textSecondary)
                Text(this.task.note)
                  .fontSize(13.5)
                  .fontColor(Palette.textPrimary)
                  .lineHeight(20)
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(16)
              .backgroundColor(Palette.surface)
              .borderRadius(Radius.card)
              .border({ width: 0.8, color: Palette.cardHairline })
              .shadow(Elevation.pill())
            }

            // Delete confirmation
            if (this.confirmDelete) {
              Row({ space: 10 }) {
                Button('取消')
                  .fontSize(13.5)
                  .fontColor(Palette.textSecondary)
                  .backgroundColor(Palette.tonalSurface)
                  .height(42)
                  .borderRadius(Radius.pill)
                  .layoutWeight(1)
                  .onClick(() => {
                    this.confirmDelete = false;
                  })
                Button('确认删除票卡')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.textOnAccent)
                  .backgroundColor(Palette.danger)
                  .height(42)
                  .borderRadius(Radius.pill)
                  .layoutWeight(1)
                  .onClick(() => {
                    this.onDelete(this.task.id);
                  })
              }
              .width('100%')
              .transition(liquidPopTransition())
            } else {
              Button('删除此票卡')
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.danger)
                .backgroundColor(Palette.dangerSoft)
                .height(42)
                .borderRadius(Radius.pill)
                .width('100%')
                .onClick(() => {
                  this.confirmDelete = true;
                })
            }
          }
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 26 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .parallelGesture(
          PanGesture({ fingers: 1, direction: PanDirection.Down, distance: 8 })
            .onActionStart(() => {
              this.pullStartedAtTop = this.isSheetAtTop();
              if (!this.pullStartedAtTop) {
                return;
              }
              this.isSheetDragging = true;
              this.prevDragMs = Date.now();
              this.prevDragY = 0;
              this.instantVy = 0;
              this.sheetDragY = 0;
            })
            .onActionUpdate((event: GestureEvent) => {
              if (!this.pullStartedAtTop || !this.isSheetDragging) {
                return;
              }
              if (event.offsetY <= 0) {
                this.sheetDragY = 0;
                return;
              }
              const now: number = Date.now();
              const dt: number = Math.max(4, now - this.prevDragMs);
              const sampleVy: number = (event.offsetY - this.prevDragY) / dt;
              this.instantVy = this.instantVy * 0.4 + sampleVy * 0.6;
              this.prevDragY = event.offsetY;
              this.prevDragMs = now;
              this.sheetDragY = event.offsetY;
              try {
                this.sheetScroller.scrollEdge(Edge.Top);
              } catch (_err) {
                // Ignore if not attached
              }
            })
            .onActionEnd(() => {
              if (!this.pullStartedAtTop || !this.isSheetDragging) {
                return;
              }
              const shouldClose: boolean = this.sheetDragY >= 76 || (this.sheetDragY > 34 && this.instantVy > 0.42);
              this.pullStartedAtTop = false;
              this.isSheetDragging = false;
              if (shouldClose) {
                this.onClose();
              } else {
                this.sheetDragY = 0;
              }
            })
            .onActionCancel(() => {
              if (this.isSheetDragging) {
                this.pullStartedAtTop = false;
                this.isSheetDragging = false;
                this.sheetDragY = 0;
              }
            })
        )
      }
      .width('100%')
      .constraintSize({ maxWidth: 560, maxHeight: '90%' })
      .borderRadius({ topLeft: Radius.sheet, topRight: Radius.sheet })
      .clip(true)
      .backgroundEffect(GlassMaterial.sheet())
      .border({ width: { top: 1.0, left: 0.8, right: 0.8 }, color: Palette.glassBorderStrong })
      .shadow(Elevation.sheet())
      .translate({ y: this.sheetDragY })
      .animation(this.isSheetDragging ? { duration: 0 } : { curve: liquidSnapSpring() })
      .transition(liquidSheetTransition())
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.overlay)
    .transition(liquidBackdropTransition())
    .onClick(() => {
      this.onClose();
    })
  }
}
