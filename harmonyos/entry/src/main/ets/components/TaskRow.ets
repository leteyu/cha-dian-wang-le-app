import { TaskItem } from '../model/AppModels';
import {
  Palette,
  Radius,
  Elevation,
  PressScale,
  TABULAR_NUMS,
  pressAnim,
  iconAnim,
  liquidIconSwapTransition,
} from '../common/AppTheme';
import { formatDateTime, parseDueMs } from '../common/DateUtils';
import { dueTone, isTaskDone, isTaskPinned, taskCountdownText, taskFactText, taskKindKey, taskScoreText } from '../common/TaskLogic';

@Component
export struct TaskRow {
  @Prop task: TaskItem;
  @Prop nowMs: number = Date.now();
  @Prop selectMode: boolean = false;
  @Prop selected: boolean = false;
  onSelect: (id: string) => void = (id: string) => {
  };
  onOpen: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onToggle: (id: string) => void = (id: string) => {
  };
  onEdit: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onCalendar: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onCollapse: (id: string) => void = (id: string) => {
  };

  @State private rowPressed: boolean = false;
  @State private emblemPressed: boolean = false;
  @State private pressedFooterAction: string = '';

  private typeFg(): Resource {
    if (this.task.type === '考试') {
      return Palette.tagExamFg;
    }
    if (this.task.type === '章节学习') {
      return Palette.tagChapterFg;
    }
    if (this.task.type === '作业') {
      return Palette.tagHomeworkFg;
    }
    return Palette.tagOtherFg;
  }

  private typeBg(): Resource {
    if (this.task.type === '考试') {
      return Palette.tagExamBg;
    }
    if (this.task.type === '章节学习') {
      return Palette.tagChapterBg;
    }
    if (this.task.type === '作业') {
      return Palette.tagHomeworkBg;
    }
    return Palette.tagOtherBg;
  }

  private emblemBg(done: boolean, tone: number): Resource {
    if (this.selectMode) {
      return this.selected ? Palette.accent : Palette.tonalSurface;
    }
    if (done) {
      return Palette.teal;
    }
    if (tone === 2) {
      return Palette.dangerSoft;
    }
    if (tone === 1) {
      return Palette.orangeSoft;
    }
    return this.typeBg();
  }

  private emblemFg(tone: number): Resource {
    if (tone === 2) {
      return Palette.danger;
    }
    if (tone === 1) {
      return Palette.orange;
    }
    return this.typeFg();
  }

  private emblemGlyph(): string {
    const key: string = taskKindKey(this.task);
    if (key === 'exam') {
      return '考';
    }
    if (key === 'chapter') {
      return '章';
    }
    if (key === 'homework') {
      return '作';
    }
    if (key === 'quiz') {
      return '练';
    }
    if (key === 'topic') {
      return '论';
    }
    if (key === 'sign') {
      return '签';
    }
    if (key === 'notice') {
      return '讯';
    }
    return '任';
  }

  private dueColor(tone: number): Resource {
    if (tone === 2) {
      return Palette.danger;
    }
    if (tone === 1) {
      return Palette.orange;
    }
    return Palette.textSecondary;
  }

  private dueBg(tone: number): Resource {
    if (tone === 2) {
      return Palette.dangerSoft;
    }
    if (tone === 1) {
      return Palette.orangeSoft;
    }
    return Palette.tonalSurface;
  }

  private kindLabel(): string {
    const key: string = taskKindKey(this.task);
    if (key === 'homework') {
      return '作业';
    }
    if (key === 'exam') {
      return '考试';
    }
    if (key === 'quiz') {
      return '练习';
    }
    if (key === 'sign') {
      return '签到';
    }
    if (key === 'topic') {
      return '讨论';
    }
    if (key === 'notice') {
      return '通知';
    }
    if (key === 'chapter') {
      return '章节';
    }
    return this.task.type.length > 0 ? this.task.type : '其他';
  }

  private fromMail(): boolean {
    return this.task.course === '消息' || this.task.note.indexOf('收件箱') >= 0 ||
      this.task.note.indexOf('课程名称') >= 0 || this.task.note.indexOf('试卷名称') >= 0 ||
      this.task.sourceStatus === '待核对';
  }

  private timeLabel(value: string): string {
    if (value.length === 0) {
      return '';
    }
    const ms: number = parseDueMs(value);
    return Number.isFinite(ms) ? formatDateTime(ms) : value;
  }

  private courseText(): string {
    if (this.task.course.length > 0 && this.task.course !== '消息') {
      return this.task.course;
    }
    return this.fromMail() ? '来自学习通收件箱' : (this.task.source === 'chaoxing' ? '学习通同步' : '本机任务');
  }

  private statusLabel(): string {
    if (isTaskDone(this.task)) {
      return '已完成';
    }
    if (this.task.sourceStatus === '待核对') {
      return '待核对';
    }
    return '未完成';
  }

  private metaText(): string {
    const parts: string[] = [];
    if (this.task.startAt.length > 0) {
      parts.push(`${this.task.type === '考试' ? '开考' : '开始'} ${this.timeLabel(this.task.startAt)}`);
    }
    if (this.task.dueAt.length > 0) {
      parts.push(`${this.task.type === '考试' ? '交卷' : '截止'} ${this.timeLabel(this.task.dueAt)}`);
    } else if (!isTaskDone(this.task)) {
      parts.push('未给出截止时间');
    }
    if (this.task.semester.length > 0) {
      parts.push(this.task.semester);
    }
    return parts.join(' · ');
  }

  private factText(): string {
    if (this.task.startAt.length > 0 || this.task.dueAt.length > 0) {
      const fact: string = taskFactText(this.task);
      const duration: RegExpMatchArray | null = fact.match(/\d+\s*分钟/);
      return duration !== null ? duration[0] : '';
    }
    return taskFactText(this.task);
  }

  private emblemGradStart(done: boolean, tone: number): string {
    if (done) {
      return '#E8FAF0';
    }
    if (tone === 2) {
      return '#FFF0F4';
    }
    if (this.task.type === '考试' || this.task.sourceKind === 'exam') {
      return '#F4F1FF';
    }
    if (tone === 1) {
      return '#FFF3E8';
    }
    return '#EFF5FF';
  }

  private emblemGradEnd(done: boolean, tone: number): string {
    if (done) {
      return '#B4EBCB';
    }
    if (tone === 2) {
      return '#F79A92';
    }
    if (this.task.type === '考试' || this.task.sourceKind === 'exam') {
      return '#A5B8FC';
    }
    if (tone === 1) {
      return '#F8A67C';
    }
    return '#8DC0FC';
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Row() {
          if (this.selectMode) {
            if (this.selected) {
              Image($r('app.media.ic_check'))
                .width(17)
                .height(17)
                .fillColor(Palette.textOnAccent)
                .transition(liquidIconSwapTransition())
            } else {
              Row()
                .width(18)
                .height(18)
                .borderRadius(9)
                .border({ width: 1.6, color: Palette.borderStrong })
            }
          } else if (isTaskDone(this.task)) {
            Image($r('app.media.ic_check'))
              .width(17)
              .height(17)
              .fillColor('#15803D')
              .transition(liquidIconSwapTransition())
          } else {
            Text(this.emblemGlyph())
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor('#1A1D24')
          }
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.selectMode ? (this.selected ? Palette.inkBtnBg : Palette.tonalSurface) : Color.Transparent)
        .linearGradient({
          angle: 135,
          colors: this.selectMode
            ? [[Color.Transparent, 0.0], [Color.Transparent, 1.0]]
            : [
              [this.emblemGradStart(isTaskDone(this.task), dueTone(this.task, this.nowMs)), 0.0],
              [this.emblemGradEnd(isTaskDone(this.task), dueTone(this.task, this.nowMs)), 1.0]
            ]
        })
        .border({ width: 0.8, color: Palette.cardHairline })
        .scale({ x: this.emblemPressed ? PressScale.icon : 1.0, y: this.emblemPressed ? PressScale.icon : 1.0 })
        .animation(iconAnim())
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.emblemPressed = true;
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.emblemPressed = false;
          }
        })
        .onClick(() => {
          if (this.selectMode) {
            this.onSelect(this.task.id);
          } else {
            // Prevent accidental 1-tap completion in list view: open card detail first (matches Android v5.0.1)
            this.onOpen(this.task);
          }
        })

        Column({ space: 7 }) {
          Row({ space: 6 }) {
            Text(this.kindLabel())
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.typeFg())
              .padding({ left: 7, right: 7, top: 3, bottom: 3 })
              .backgroundColor(this.typeBg())
              .borderRadius(Radius.pill)
            if (this.fromMail()) {
              Text('消息')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.textSecondary)
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .backgroundColor(Palette.tonalSurface)
                .borderRadius(Radius.pill)
            }
            if (isTaskDone(this.task)) {
              Text('已完成')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.teal)
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .backgroundColor(Palette.tonalSurface)
                .borderRadius(Radius.pill)
            } else {
              Text(this.statusLabel())
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.textSecondary)
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .backgroundColor(Palette.tonalSurface)
                .borderRadius(Radius.pill)
            }
            if (taskScoreText(this.task).length > 0) {
              Text(taskScoreText(this.task))
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.teal)
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .backgroundColor(Palette.tonalSurface)
                .borderRadius(Radius.pill)
            }
            if (isTaskPinned(this.task) && !isTaskDone(this.task)) {
              Image($r('app.media.ic_pin'))
                .width(12.5)
                .height(12.5)
                .fillColor(Palette.accent)
                .transition(liquidIconSwapTransition())
            }
            Blank().layoutWeight(1)
            if (!this.selectMode && !isTaskDone(this.task) && taskCountdownText(this.task, this.nowMs).length > 0) {
              Text(taskCountdownText(this.task, this.nowMs))
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.dueColor(dueTone(this.task, this.nowMs)))
                .backgroundColor(this.dueBg(dueTone(this.task, this.nowMs)))
                .fontFeature(TABULAR_NUMS)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(Radius.pill)
            }
          }
          .width('100%')

          Text(this.task.title)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(isTaskDone(this.task) ? Palette.textMuted : Palette.textPrimary)
            .decoration({ type: isTaskDone(this.task) ? TextDecorationType.LineThrough : TextDecorationType.None })
            .maxLines(4)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Text(this.courseText())
            .fontSize(12.5)
            .fontColor(Palette.textSecondary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Text(this.metaText())
            .fontSize(12)
            .fontColor(dueTone(this.task, this.nowMs) === 2 && !isTaskDone(this.task) ? Palette.danger : Palette.textMuted)
            .fontFeature(TABULAR_NUMS)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          if (this.factText().length > 0) {
            Text(this.factText())
              .fontSize(12)
              .fontColor(Palette.textSecondary)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (!this.selectMode) {
        Row({ space: 10 }) {
          Text(this.task.source === 'chaoxing' ? '打开学习通' : '查看详情')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.accent)
          Blank().layoutWeight(1)
          if (this.fromMail()) {
            Text('收起')
              .fontSize(12)
              .fontColor(Palette.textSecondary)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor(Palette.tonalSurface)
              .borderRadius(Radius.pill)
              .scale({ x: this.pressedFooterAction === 'collapse' ? PressScale.button : 1.0, y: this.pressedFooterAction === 'collapse' ? PressScale.button : 1.0 })
              .animation(pressAnim())
              .onTouch((event: TouchEvent) => {
                this.pressedFooterAction = event.type === TouchType.Down ? 'collapse' : '';
              })
              .onClick(() => {
                this.onCollapse(this.task.id);
              })
          }
          Text('编辑')
            .fontSize(12)
            .fontColor(Palette.textSecondary)
            .scale({ x: this.pressedFooterAction === 'edit' ? PressScale.button : 1.0, y: this.pressedFooterAction === 'edit' ? PressScale.button : 1.0 })
            .animation(pressAnim())
            .onTouch((event: TouchEvent) => {
              this.pressedFooterAction = event.type === TouchType.Down ? 'edit' : '';
            })
            .onClick(() => {
              this.onEdit(this.task);
            })
          if (this.task.type === '考试') {
            Text('日历')
              .fontSize(12)
              .fontColor(Palette.textSecondary)
              .scale({ x: this.pressedFooterAction === 'cal' ? PressScale.button : 1.0, y: this.pressedFooterAction === 'cal' ? PressScale.button : 1.0 })
              .animation(pressAnim())
              .onTouch((event: TouchEvent) => {
                this.pressedFooterAction = event.type === TouchType.Down ? 'cal' : '';
              })
              .onClick(() => {
                this.onCalendar(this.task);
              })
          }
        }
        .width('100%')
        .padding({ left: 56 })
      }

      if (!isTaskDone(this.task) && this.task.progress > 0 && this.task.progress < 100) {
        Progress({ value: this.task.progress, total: 100, type: ProgressType.Linear })
          .color(Palette.inkBtnBg)
          .backgroundColor(Palette.tonalSurface)
          .style({ strokeWidth: 4, enableSmoothEffect: true })
          .width('100%')
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 14, bottom: 13 })
    .backgroundColor(this.selectMode && this.selected ? Palette.accentContainer : Palette.surface)
    .borderRadius(Radius.card)
    .border({
      width: 0.9,
      color: this.selectMode && this.selected ? Palette.glassBorderStrong : Palette.glassBorder,
    })
    .shadow(Elevation.card())
    .opacity(isTaskDone(this.task) && !this.selectMode ? 0.78 : 1.0)
    .scale({ x: this.rowPressed ? PressScale.card : 1.0, y: this.rowPressed ? PressScale.card : 1.0 })
    .animation(pressAnim())
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.rowPressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.rowPressed = false;
      }
    })
    .onClick(() => {
      if (this.selectMode) {
        this.onSelect(this.task.id);
      } else {
        this.onOpen(this.task);
      }
    })
  }
}
