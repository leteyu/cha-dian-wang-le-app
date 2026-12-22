import { TASK_TYPES, TaskItem, emptyTask, newTaskId } from '../model/AppModels';
import { Palette, Radius, Elevation, GlassMaterial, PressScale, TABULAR_NUMS, pressAnim, iconAnim, stateAnim } from '../common/AppTheme';
import { liquidDialogTransition } from '../common/LiquidMotion';
import { buildPresetDueIso, formatFullDateTime, parseDueMs } from '../common/DateUtils';

interface DuePreset {
  label: string;
  days: number;
  hour: number;
  minute: number;
}

const DUE_PRESETS: DuePreset[] = [
  { label: '今天 23:59', days: 0, hour: 23, minute: 59 },
  { label: '明天 23:59', days: 1, hour: 23, minute: 59 },
  { label: '3 天后', days: 3, hour: 23, minute: 59 },
  { label: '下周', days: 7, hour: 23, minute: 59 }
];

const PROGRESS_STOPS: number[] = [0, 25, 50, 75, 100];

@Component
export struct TaskEditor {
  @Prop initialTask: TaskItem = emptyTask();
  @Prop isNew: boolean = true;
  onClose: () => void = () => {
  };
  onSave: (task: TaskItem) => void = (task: TaskItem) => {
  };
  onDelete: (id: string) => void = (id: string) => {
  };

  @State private title: string = '';
  @State private course: string = '';
  @State private type: string = '作业';
  @State private semester: string = '';
  @State private dueAt: string = '';
  @State private progress: number = 0;
  @State private note: string = '';
  @State private errorText: string = '';
  @State private confirmDelete: boolean = false;
  @State private savePressed: boolean = false;
  @State private closePressed: boolean = false;
  @State private pressedType: string = '';

  aboutToAppear(): void {
    this.title = this.initialTask.title;
    this.course = this.initialTask.course;
    this.type = this.initialTask.type.length > 0 ? this.initialTask.type : '作业';
    this.semester = this.initialTask.semester;
    this.dueAt = this.initialTask.dueAt;
    this.progress = this.initialTask.done ? 100 : Math.min(100, Math.max(0, this.initialTask.progress));
    this.note = this.initialTask.note;
    this.errorText = '';
    this.confirmDelete = false;
  }

  private currentDueDate(): Date {
    const ms: number = parseDueMs(this.dueAt);
    if (Number.isFinite(ms)) {
      return new Date(ms);
    }
    const next: Date = new Date();
    next.setHours(23, 59, 0, 0);
    return next;
  }

  private pickDate(): void {
    const current: Date = this.currentDueDate();
    this.getUIContext().showDatePickerDialog({
      start: new Date('2020-01-01'),
      end: new Date('2035-12-31'),
      selected: current,
      onDateAccept: (value: Date) => {
        const next: Date = this.currentDueDate();
        next.setFullYear(value.getFullYear(), value.getMonth(), value.getDate());
        this.dueAt = next.toISOString();
      }
    });
  }

  private pickTime(): void {
    const current: Date = this.currentDueDate();
    this.getUIContext().showTimePickerDialog({
      useMilitaryTime: true,
      selected: current,
      onAccept: (value: TimePickerResult) => {
        const next: Date = this.currentDueDate();
        next.setHours(value.hour, value.minute, 0, 0);
        this.dueAt = next.toISOString();
      }
    });
  }

  private duePreview(): string {
    const ms: number = parseDueMs(this.dueAt);
    if (!Number.isFinite(ms)) {
      return '未设置截止时间';
    }
    return formatFullDateTime(ms);
  }

  private saveTask(): void {
    const cleanTitle: string = this.title.trim();
    if (cleanTitle.length === 0) {
      this.errorText = '请先填写任务名称';
      return;
    }
    const nowIso: string = new Date().toISOString();
    const clampedProgress: number = Math.min(100, Math.max(0, Math.round(this.progress)));
    const done: boolean = clampedProgress >= 100;
    const isChaoxing: boolean = !this.isNew && this.initialTask.source === 'chaoxing';
    const task: TaskItem = {
      id: this.isNew || this.initialTask.id.length === 0 ? newTaskId() : this.initialTask.id,
      title: cleanTitle,
      course: this.course.trim(),
      type: this.type,
      semester: this.semester.trim(),
      courseKey: this.isNew ? '' : this.initialTask.courseKey,
      dueAt: this.dueAt,
      startAt: this.isNew ? '' : this.initialTask.startAt,
      publishedAt: this.isNew ? '' : this.initialTask.publishedAt,
      progress: done ? 100 : clampedProgress,
      done: done,
      note: this.note.trim(),
      source: isChaoxing ? 'chaoxing' : 'manual',
      sourceKind: isChaoxing ? this.initialTask.sourceKind : '',
      sourceId: isChaoxing ? this.initialTask.sourceId : '',
      sourceStatus: isChaoxing ? this.initialTask.sourceStatus : '',
      sourceUrl: isChaoxing ? this.initialTask.sourceUrl : '',
      webUrl: isChaoxing ? this.initialTask.webUrl : '',
      appLink: isChaoxing ? this.initialTask.appLink : '',
      manualOverride: isChaoxing ? true : false,
      createdAt: this.isNew || this.initialTask.createdAt.length === 0 ? nowIso : this.initialTask.createdAt,
      updatedAt: nowIso
    };
    this.onSave(task);
  }

  @Builder
  fieldLabel(label: string) {
    Text(label)
      .fontSize(12.5)
      .fontWeight(FontWeight.Bold)
      .fontColor(Palette.textSecondary)
      .width('100%')
  }

  build() {
    Column() {
      // Material 3 drag handle
      Row()
        .width(36)
        .height(4)
        .borderRadius(2)
        .backgroundColor(Palette.borderStrong)
        .margin({ top: 10, bottom: 6 })

      // Header
      Row() {
        Column({ space: 2 }) {
          Text(this.isNew ? '添加任务卡片' : '编辑任务卡片')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)
          Text(this.isNew ? '记录学习任务、截止时间与备注' : '调整任务信息与完成进度')
            .fontSize(12.5)
            .fontColor(Palette.textMuted)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row() {
          Image($r('app.media.ic_close'))
            .width(16)
            .height(16)
            .fillColor(Palette.textSecondary)
            .rotate({ angle: this.closePressed ? 90 : 0 })
            .animation(iconAnim())
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor(Palette.tonalSurface)
        .border({ width: 0.8, color: Palette.cardHairline })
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
      .padding({ left: 24, right: 20, top: 8, bottom: 14 })

      Divider().color(Palette.border)

      Scroll() {
        Column({ space: 18 }) {
          if (!this.isNew && this.initialTask.source === 'chaoxing') {
            Row({ space: 10 }) {
              Text('学习通')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.accentOnContainer)
                .backgroundColor(Palette.accentContainer)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(Radius.pill)
              Text(this.initialTask.sourceStatus.length > 0 ? `来源状态：${this.initialTask.sourceStatus}` : '来自学习通同步 · 修改后保留本机覆盖')
                .fontSize(12)
                .fontColor(Palette.textSecondary)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .backgroundColor(Palette.tonalSurface)
            .borderRadius(Radius.md)
          }

          // Title
          Column({ space: 8 }) {
            this.fieldLabel('任务名称 *')
            TextInput({ text: this.title, placeholder: '例如：高数第四章作业、操作系统期末复习' })
              .height(48)
              .fontSize(15)
              .fontColor(Palette.textPrimary)
              .placeholderColor(Palette.textMuted)
              .backgroundColor(Palette.input)
              .borderRadius(Radius.md)
              .padding({ left: 16, right: 16 })
              .onChange((value: string) => {
                this.title = value;
                if (this.errorText.length > 0) {
                  this.errorText = '';
                }
              })
            if (this.errorText.length > 0) {
              Text(this.errorText)
                .fontSize(12)
                .fontColor(Palette.danger)
                .width('100%')
            }
          }
          .width('100%')

          // Course & Semester
          Row({ space: 10 }) {
            Column({ space: 8 }) {
              this.fieldLabel('课程 / 分类')
              TextInput({ text: this.course, placeholder: '例如：数据结构' })
                .height(46)
                .fontSize(14)
                .fontColor(Palette.textPrimary)
                .placeholderColor(Palette.textMuted)
                .backgroundColor(Palette.input)
                .borderRadius(Radius.md)
                .padding({ left: 14, right: 14 })
                .onChange((value: string) => {
                  this.course = value;
                })
            }
            .layoutWeight(1)

            Column({ space: 8 }) {
              this.fieldLabel('学期（可选）')
              TextInput({ text: this.semester, placeholder: '2026 秋' })
                .height(46)
                .fontSize(14)
                .fontColor(Palette.textPrimary)
                .placeholderColor(Palette.textMuted)
                .backgroundColor(Palette.input)
                .borderRadius(Radius.md)
                .padding({ left: 14, right: 14 })
                .onChange((value: string) => {
                  this.semester = value;
                })
            }
            .width(126)
          }
          .width('100%')

          // Type M3 Filter Chips
          Column({ space: 8 }) {
            this.fieldLabel('任务类型')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(TASK_TYPES, (item: string) => {
                Text(item)
                  .fontSize(13)
                  .fontWeight(this.type === item ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.type === item ? Palette.inkBtnFg : Palette.textSecondary)
                  .backgroundColor(this.type === item ? Palette.inkBtnBg : Palette.tonalSurface)
                  .padding({ left: 16, right: 16, top: 9, bottom: 9 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Radius.pill)
                  .border({ width: 0.8, color: this.type === item ? Palette.inkBtnBg : Palette.cardHairline })
                  .scale({ x: this.pressedType === item ? PressScale.button : 1.0, y: this.pressedType === item ? PressScale.button : 1.0 })
                  .animation(stateAnim())
                  .onTouch((event: TouchEvent) => {
                    if (event.type === TouchType.Down) {
                      this.pressedType = item;
                    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                      this.pressedType = '';
                    }
                  })
                  .onClick(() => {
                    this.type = item;
                  })
              }, (item: string) => item)
            }
            .width('100%')
          }
          .width('100%')

          // Due date & quick presets
          Column({ space: 10 }) {
            Row() {
              Text('截止时间')
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textSecondary)
              Blank()
              Text(this.duePreview())
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.dueAt.length > 0 ? Palette.accent : Palette.textMuted)
            }
            .width('100%')

            Scroll() {
              Row({ space: 8 }) {
                ForEach(DUE_PRESETS, (preset: DuePreset) => {
                  Text(preset.label)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Palette.accentOnContainer)
                    .backgroundColor(Palette.accentContainer)
                    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                    .borderRadius(Radius.pill)
                    .onClick(() => {
                      this.dueAt = buildPresetDueIso(preset.days, preset.hour, preset.minute, Date.now());
                    })
                }, (preset: DuePreset) => preset.label)

                if (this.dueAt.length > 0) {
                  Text('清除')
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Palette.danger)
                    .backgroundColor(Palette.dangerSoft)
                    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                    .borderRadius(Radius.pill)
                    .onClick(() => {
                      this.dueAt = '';
                    })
                }
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')

            Row({ space: 10 }) {
              Button('选择日期')
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.textPrimary)
                .backgroundColor(Palette.tonalSurface)
                .height(42)
                .borderRadius(Radius.pill)
                .layoutWeight(1)
                .onClick(() => {
                  this.pickDate();
                })

              Button('选择时间')
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.textPrimary)
                .backgroundColor(Palette.tonalSurface)
                .height(42)
                .borderRadius(Radius.pill)
                .layoutWeight(1)
                .onClick(() => {
                  this.pickTime();
                })
            }
            .width('100%')
          }
          .width('100%')

          // Progress slider & M3 milestone pills
          Column({ space: 8 }) {
            Row() {
              Text('完成进度')
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textSecondary)
              Blank()
              Text(this.progress >= 100 ? '已完成 · 100%' : `${Math.round(this.progress)}%`)
                .fontFeature(TABULAR_NUMS)
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.progress >= 100 ? Palette.teal : Palette.accent)
            }
            .width('100%')

            Slider({
              value: this.progress,
              min: 0,
              max: 100,
              step: 5,
              style: SliderStyle.OutSet
            })
              .blockColor(this.progress >= 100 ? Palette.teal : Palette.accent)
              .selectedColor(this.progress >= 100 ? Palette.teal : Palette.accent)
              .trackColor(Palette.tonalSurface)
              .width('100%')
              .onChange((value: number) => {
                this.progress = Math.round(value);
              })

            Row({ space: 8 }) {
              ForEach(PROGRESS_STOPS, (stop: number) => {
                Text(`${stop}%`)
                  .fontSize(12)
                  .fontWeight(Math.round(this.progress) === stop ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(Math.round(this.progress) === stop ? Palette.textOnAccent : Palette.textSecondary)
                  .backgroundColor(Math.round(this.progress) === stop ? (stop === 100 ? Palette.teal : Palette.accent) : Palette.tonalSurface)
                  .padding({ top: 7, bottom: 7 })
                  .textAlign(TextAlign.Center)
                  .borderRadius(Radius.pill)
                  .layoutWeight(1)
                  .onClick(() => {
                    this.progress = stop;
                  })
              }, (stop: number) => `stop-${stop}`)
            }
            .width('100%')
          }
          .width('100%')

          // Notes
          Column({ space: 8 }) {
            this.fieldLabel('备注（可选）')
            TextArea({ text: this.note, placeholder: '记录提交要求、考场地点、重点章节或注意事项…' })
              .height(88)
              .fontSize(14)
              .fontColor(Palette.textPrimary)
              .placeholderColor(Palette.textMuted)
              .backgroundColor(Palette.input)
              .borderRadius(Radius.md)
              .padding(14)
              .onChange((value: string) => {
                this.note = value;
              })
          }
          .width('100%')

          // Delete section
          if (!this.isNew && this.initialTask.id.length > 0) {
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
                Button('确认删除')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.textOnAccent)
                  .backgroundColor(Palette.danger)
                  .height(42)
                  .borderRadius(Radius.pill)
                  .layoutWeight(1)
                  .onClick(() => {
                    this.onDelete(this.initialTask.id);
                  })
              }
              .width('100%')
            } else {
              Button('删除此任务')
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.danger)
                .backgroundColor(Palette.dangerSoft)
                .height(44)
                .borderRadius(Radius.pill)
                .width('100%')
                .onClick(() => {
                  this.confirmDelete = true;
                })
            }
          }
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 16, bottom: 20 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)

      Divider().color(Palette.border)

      // Full-pill M3 actions
      Row({ space: 12 }) {
        Button('取消')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.textSecondary)
          .backgroundColor(Palette.tonalSurface)
          .height(48)
          .borderRadius(Radius.pill)
          .layoutWeight(1)
          .onClick(() => {
            this.onClose();
          })

        Button(this.isNew ? '添加到卡堆' : '保存修改')
          .fontSize(14.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.inkBtnFg)
          .backgroundColor(Palette.inkBtnBg)
          .height(48)
          .borderRadius(Radius.pill)
          .layoutWeight(2)
          .scale({ x: this.savePressed ? PressScale.button : 1.0, y: this.savePressed ? PressScale.button : 1.0 })
          .animation(pressAnim())
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.savePressed = true;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.savePressed = false;
            }
          })
          .onClick(() => {
            this.saveTask();
          })
      }
      .width('100%')
      .padding({ left: 24, right: 24, top: 14, bottom: 20 })
    }
    .width('94%')
    .constraintSize({ maxWidth: 540, maxHeight: '88%' })
    .borderRadius(Radius.sheet)
    .clip(true)
    .backgroundEffect(GlassMaterial.dialog())
    .border({ width: 1.0, color: Palette.glassBorderStrong })
    .shadow(Elevation.dialog())
    .transition(liquidDialogTransition())
    .onClick(() => {
    })
  }
}
