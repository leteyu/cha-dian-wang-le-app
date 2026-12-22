import { TaskStats } from '../model/AppModels';
import { CategoryStat, DayBar } from '../common/TaskLogic';
import {
  Palette,
  Radius,
  Elevation,
  GlassMaterial,
  PressScale,
  TABULAR_NUMS,
  pressAnim,
  iconAnim,
  easeOutCurve,
  rubberband,
  liquidSpring,
  liquidSnapSpring,
} from '../common/AppTheme';
import { liquidSheetTransition, liquidBackdropTransition } from '../common/LiquidMotion';

/**
 * Editorial Data Statistics & 7-Day Trend Sheet (HarmonyOS NEXT API 24)
 * - Swipe-down-to-dismiss handle with Apple rubberband physics
 * - ProgressType.Ring completion ring + active streak pill
 * - 4 KPI summary tiles + 7-day progress bar chart + category breakdown bars
 * - Direct 1-tap launch to 25m Focus Timer & All Cards view
 */
@Component
export struct StatsSheet {
  @Prop stats: TaskStats = {
    total: 0,
    todo: 0,
    done: 0,
    overdue: 0,
    soon: 0,
    today: 0,
    rate: 0,
    progress: 0,
  };
  @Prop weekBars: DayBar[] = [];
  @Prop streakDays: number = 0;
  @Prop categories: CategoryStat[] = [];

  onClose: () => void = () => {
  };
  onOpenAllPasses: () => void = () => {
  };
  onStartFocus: () => void = () => {
  };

  @State private sheetDragY: number = 0;
  @State private isSheetDragging: boolean = false;
  @State private focusPressed: boolean = false;
  @State private listPressed: boolean = false;
  @State private closePressed: boolean = false;
  @State private chartRevealed: boolean = false;
  private prevDragY: number = 0;
  private prevDragTimeMs: number = 0;
  private instantVy: number = 0;

  aboutToAppear(): void {
    this.chartRevealed = false;
    setTimeout(() => {
      this.getUIContext().animateTo({ curve: liquidSpring() }, () => {
        this.chartRevealed = true;
      });
    }, 50);
  }

  private heroHeadline(): string {
    if (this.stats.total === 0) {
      return '还没有任务记录';
    }
    if (this.stats.overdue > 0) {
      return `有 ${this.stats.overdue} 项已逾期，建议优先专注清理`;
    }
    if (this.stats.todo === 0) {
      return '所有卡片已全部完成，节奏极佳';
    }
    return `本周推进平稳，还有 ${this.stats.todo} 项待办`;
  }

  private categoryColor(key: string): ResourceColor {
    if (key === 'homework') {
      return Palette.tagHomeworkFg;
    }
    if (key === 'exam') {
      return Palette.tagExamFg;
    }
    if (key === 'chapter') {
      return Palette.tagChapterFg;
    }
    if (key === 'quiz') {
      return Palette.orange;
    }
    if (key === 'sign') {
      return Palette.danger;
    }
    if (key === 'topic') {
      return Palette.teal;
    }
    return Palette.textSecondary;
  }

  private categoryPercent(cat: CategoryStat): number {
    if (cat.total <= 0) {
      return 0;
    }
    return Math.round((cat.done / cat.total) * 100);
  }

  @Builder
  buildKpiTile(value: number, label: string, tintColor: ResourceColor) {
    Column({ space: 3 }) {
      Text(`${value}`)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(tintColor)
        .fontFeature(TABULAR_NUMS)
      Text(label)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.textMuted)
    }
    .layoutWeight(1)
    .padding({ top: 12, bottom: 12, left: 4, right: 4 })
    .backgroundColor(Palette.tonalSurface)
    .borderRadius(Radius.md)
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        // 1:1 Swipe-Down Dismiss Handle Zone
        Column() {
          Row()
            .width(38)
            .height(4.5)
            .borderRadius(3)
            .backgroundColor(Palette.borderStrong)
        }
        .width('100%')
        .padding({ top: 10, bottom: 6 })
        .alignItems(HorizontalAlign.Center)
        .gesture(
          PanGesture({ direction: PanDirection.Vertical, distance: 4 })
            .onActionStart(() => {
              this.isSheetDragging = true;
              this.prevDragY = 0;
              this.prevDragTimeMs = Date.now();
              this.instantVy = 0;
            })
            .onActionUpdate((event: GestureEvent) => {
              const now: number = Date.now();
              const dt: number = Math.max(4, now - this.prevDragTimeMs);
              const sampleVy: number = (event.offsetY - this.prevDragY) / dt;
              this.instantVy = this.instantVy * 0.4 + sampleVy * 0.6;
              this.prevDragY = event.offsetY;
              this.prevDragTimeMs = now;
              const dy: number = event.offsetY;
              this.sheetDragY = dy < 0 ? rubberband(dy, 90, 0.25) : dy;
            })
            .onActionEnd(() => {
              this.isSheetDragging = false;
              if (this.sheetDragY >= 80 || this.instantVy > 0.45) {
                this.sheetDragY = 0;
                this.onClose();
              } else {
                this.getUIContext().animateTo({ curve: liquidSnapSpring() }, () => {
                  this.sheetDragY = 0;
                });
              }
            })
            .onActionCancel(() => {
              this.isSheetDragging = false;
              this.getUIContext().animateTo({ curve: liquidSnapSpring() }, () => {
                this.sheetDragY = 0;
              });
            })
        )

        // Sheet Header
        Row() {
          Text('学习数据与 7 日趋势')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)
            .letterSpacing(-0.2)
          Blank()
          Row() {
            Image($r('app.media.ic_close'))
              .width(15)
              .height(15)
              .fillColor(Palette.textSecondary)
              .rotate({ angle: this.closePressed ? 90 : 0 })
              .animation(iconAnim())
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(Palette.glassSurface)
          .border({ width: 0.9, color: Palette.glassBorderStrong })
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
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 2, bottom: 12 })

        Divider().color(Palette.border)

        // Scrollable Analytics Content
        Scroll() {
          Column({ space: 14 }) {
            // Hero Ring + Streak Card
            Row({ space: 16 }) {
              Stack({ alignContent: Alignment.Center }) {
                Progress({ value: this.chartRevealed ? Math.max(0, Math.min(100, this.stats.progress)) : 0, total: 100, type: ProgressType.Ring })
                  .width(82)
                  .height(82)
                  .color(Palette.inkBtnBg)
                  .backgroundColor(Palette.border)
                  .style({ strokeWidth: 7.5, enableSmoothEffect: true })
                Column({ space: 1 }) {
                  Text(`${this.stats.progress}%`)
                    .fontSize(18)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Palette.textPrimary)
                    .fontFeature(TABULAR_NUMS)
                  Text('总进度')
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Palette.textMuted)
                }
                .alignItems(HorizontalAlign.Center)
              }
              .width(82)
              .height(82)

              Column({ space: 6 }) {
                Row({ space: 5 }) {
                  Image($r('app.media.ic_flame'))
                    .width(13)
                    .height(13)
                    .fillColor(Palette.orange)
                  Text(`连续推进 ${this.streakDays} 天`)
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Palette.orange)
                    .fontFeature(TABULAR_NUMS)
                }
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .backgroundColor(Palette.orangeSoft)
                .borderRadius(Radius.pill)

                Text(this.heroHeadline())
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.textPrimary)
                  .lineHeight(21)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                Text(`已完成 ${this.stats.done} / ${this.stats.total} 项 · 完成率 ${this.stats.rate}%`)
                  .fontSize(12)
                  .fontColor(Palette.textMuted)
                  .fontFeature(TABULAR_NUMS)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .padding(16)
            .backgroundColor(Palette.glassSurface)
            .borderRadius(Radius.lg)
            .border({ width: 0.8, color: Palette.glassBorder })

            // 4 KPI Tiles
            Row({ space: 8 }) {
              this.buildKpiTile(this.stats.todo, '待办', Palette.textPrimary)
              this.buildKpiTile(this.stats.done, '已完成', Palette.teal)
              this.buildKpiTile(this.stats.today, '今日到期', Palette.orange)
              this.buildKpiTile(this.stats.overdue, '已逾期', Palette.danger)
            }
            .width('100%')

            // 7-Day Progress Trend Chart
            Column({ space: 12 }) {
              Row() {
                Text('近 7 天平均完成进度')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.textPrimary)
                Blank()
                Text('本机保留 90 天')
                  .fontSize(11.5)
                  .fontColor(Palette.textMuted)
              }
              .width('100%')

              Row({ space: 8 }) {
                ForEach(this.weekBars, (bar: DayBar) => {
                  Column({ space: 6 }) {
                    Text(bar.progress > 0 ? `${bar.progress}%` : '—')
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(bar.isToday ? Palette.textPrimary : Palette.textMuted)
                      .fontFeature(TABULAR_NUMS)

                    Stack({ alignContent: Alignment.Bottom }) {
                      Row()
                        .width(22)
                        .height(74)
                        .borderRadius(Radius.pill)
                        .backgroundColor(Palette.border)
                      Row()
                        .width(22)
                        .height(Math.max(6, Math.round((Math.max(0, Math.min(100, bar.progress)) / 100) * 74)))
                        .borderRadius(Radius.pill)
                        .backgroundColor(bar.isToday ? Palette.inkBtnBg : Palette.textMuted)
                        .scale({
                          x: 1.0,
                          y: this.chartRevealed ? 1.0 : 0.14,
                          centerY: '100%'
                        })
                    }
                    .width(22)
                    .height(74)

                    Text(bar.isToday ? '今' : bar.label)
                      .fontSize(11)
                      .fontWeight(bar.isToday ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(bar.isToday ? Palette.textPrimary : Palette.textSecondary)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Center)
                }, (bar: DayBar) => `week-${bar.key}-${bar.progress}`)
              }
              .width('100%')
              .padding({ left: 6, right: 6, top: 10, bottom: 6 })
              .backgroundColor(Palette.tonalSurface)
              .borderRadius(Radius.md)
            }
            .width('100%')
            .padding(16)
            .backgroundColor(Palette.glassSurface)
            .borderRadius(Radius.lg)
            .border({ width: 0.8, color: Palette.glassBorder })

            // Category Breakdown
            Column({ space: 10 }) {
              Text('分类进度分布')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textPrimary)
                .width('100%')

              if (this.categories.length === 0) {
                Text('新建任务或同步学习通后，将按作业、考试、章节等类型自动汇总进度。')
                  .fontSize(12.5)
                  .fontColor(Palette.textMuted)
                  .lineHeight(19)
                  .width('100%')
              } else {
                ForEach(this.categories, (cat: CategoryStat) => {
                  Column({ space: 5 }) {
                    Row() {
                      Text(cat.label)
                        .fontSize(13)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Palette.textPrimary)
                      Blank()
                      Text(`${cat.done} / ${cat.total} (${this.categoryPercent(cat)}%)`)
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Palette.textMuted)
                        .fontFeature(TABULAR_NUMS)
                    }
                    .width('100%')

                    Stack({ alignContent: Alignment.Start }) {
                      Row()
                        .width('100%')
                        .height(7)
                        .borderRadius(Radius.pill)
                        .backgroundColor(Palette.tonalSurface)
                      Row()
                        .width(`${Math.max(cat.done > 0 ? 6 : 0, this.categoryPercent(cat))}%`)
                        .height(7)
                        .borderRadius(Radius.pill)
                        .backgroundColor(this.categoryColor(cat.key))
                        .scale({
                          x: this.chartRevealed ? 1.0 : 0.08,
                          y: 1.0,
                          centerX: '0%'
                        })
                    }
                    .width('100%')
                    .height(7)
                  }
                  .width('100%')
                }, (cat: CategoryStat) => `cat-${cat.key}-${cat.done}-${cat.total}`)
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor(Palette.glassSurface)
            .borderRadius(Radius.lg)
            .border({ width: 0.8, color: Palette.glassBorder })
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 14, bottom: 18 })
        }
        .width('100%')
        .constraintSize({ maxHeight: '70%' })
        .scrollBar(BarState.Off)
        .align(Alignment.Top)

        Divider().color(Palette.border)

        // Bottom CTA Footer
        Row({ space: 10 }) {
          Button('全部卡片')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)
            .backgroundColor(Palette.tonalSurface)
            .height(46)
            .borderRadius(Radius.pill)
            .padding({ left: 18, right: 18 })
            .scale({ x: this.listPressed ? PressScale.button : 1.0, y: this.listPressed ? PressScale.button : 1.0 })
            .animation(pressAnim())
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.listPressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.listPressed = false;
              }
            })
            .onClick(() => {
              this.onClose();
              this.onOpenAllPasses();
            })

          Button('开始 25m 专注')
            .fontSize(14.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.inkBtnFg)
            .backgroundColor(Palette.inkBtnBg)
            .height(46)
            .borderRadius(Radius.pill)
            .layoutWeight(1)
            .scale({ x: this.focusPressed ? PressScale.button : 1.0, y: this.focusPressed ? PressScale.button : 1.0 })
            .animation(pressAnim())
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.focusPressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.focusPressed = false;
              }
            })
            .onClick(() => {
              this.onClose();
              this.onStartFocus();
            })
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 12, bottom: 20 })
      }
      .width('100%')
      .constraintSize({ maxWidth: 560 })
      .borderRadius({ topLeft: Radius.sheet, topRight: Radius.sheet })
      .clip(true)
      .backgroundEffect(GlassMaterial.sheet())
      .border({ width: 1.0, color: Palette.glassBorderStrong })
      .shadow(Elevation.sheet())
      .translate({ y: this.sheetDragY })
      .transition(liquidSheetTransition())
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.overlay)
    .transition(liquidBackdropTransition())
    .onClick(() => {
      if (!this.isSheetDragging) {
        this.onClose();
      }
    })
  }
}
