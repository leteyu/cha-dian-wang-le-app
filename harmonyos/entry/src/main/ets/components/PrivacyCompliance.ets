import { APP_VERSION } from '../model/AppModels';
import { Palette, Radius, Elevation, GlassMaterial, PressScale, pressAnim } from '../common/AppTheme';
import { liquidDialogTransition, liquidBackdropTransition, liquidPageTransition } from '../common/LiquidMotion';
import {
  LegalSection,
  PRIVACY_CONTACT_EMAIL,
  legalDocIntro,
  legalDocSections,
  legalDocTitle
} from '../common/PrivacyDocs';

/**
 * 首次启动隐私政策同意弹窗（华为应用市场上架合规要求）：
 * - 用户未点击“同意并继续”前，应用不会申请任何权限、不会联网、不会读取或写入任何业务数据。
 * - 可在此处查看完整《隐私政策》与《用户协议》。
 * - 点击“不同意并退出”则退出应用（不写入同意记录）。
 */
@Component
export struct PrivacyConsentDialog {
  onAgree: () => void = () => {
  };
  onDisagree: () => void = () => {
  };
  onOpenDoc: (kind: string) => void = (kind: string) => {
  };

  @State private checked: boolean = false;
  @State private agreePressed: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 14 }) {
        Row({ space: 12 }) {
          Image($r('app.media.startIcon'))
            .width(46)
            .height(46)
            .borderRadius(14)
          Column({ space: 2 }) {
            Text('欢迎使用「差点忘了」')
              .fontSize(19)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textPrimary)
            Text('使用前请阅读并同意以下条款')
              .fontSize(12)
              .fontColor(Palette.textMuted)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')

        Scroll() {
          Column({ space: 10 }) {
            Text('我们非常重视你的隐私。本应用在本机运行，没有自建服务器，不会把你的任务、课程或账号信息上传给开发者或任何第三方。')
              .fontSize(13.5)
              .fontColor(Palette.textSecondary)
              .lineHeight(21)
              .width('100%')

            Text('为了向你提供完整功能，本应用会在你主动使用对应功能时申请以下权限：')
              .fontSize(13.5)
              .fontColor(Palette.textSecondary)
              .lineHeight(21)
              .width('100%')

            Column({ space: 8 }) {
              Row({ space: 8 }) {
                Text('•')
                  .fontSize(13.5)
                  .fontColor(Palette.accent)
                Text('网络权限：仅用于连接学习通官方 HTTPS 服务同步任务（可选功能，不登录则不联网）')
                  .fontSize(12.5)
                  .fontColor(Palette.textSecondary)
                  .lineHeight(19)
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              Row({ space: 8 }) {
                Text('•')
                  .fontSize(13.5)
                  .fontColor(Palette.accent)
                Text('提醒与通知：用于每日学习提醒、截止前提醒与新任务通知，全部在本机生成')
                  .fontSize(12.5)
                  .fontColor(Palette.textSecondary)
                  .lineHeight(19)
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              Row({ space: 8 }) {
                Text('•')
                  .fontSize(13.5)
                  .fontColor(Palette.accent)
                Text('日历读写：仅在你主动导出考试日程时申请，用于写入系统日历并去重')
                  .fontSize(12.5)
                  .fontColor(Palette.textSecondary)
                  .lineHeight(19)
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              Row({ space: 8 }) {
                Text('•')
                  .fontSize(13.5)
                  .fontColor(Palette.accent)
                Text('后台任务：仅在你主动开启“自动静默同步 + 记住登录”后由系统调度')
                  .fontSize(12.5)
                  .fontColor(Palette.textSecondary)
                  .lineHeight(19)
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(Palette.tonalSurface)
            .borderRadius(Radius.lg)

            Text('本应用不读取、不存储你的学习通账号密码；学习通登录与滑块验证均由你本人在官方页面完成。' +
              '你可以随时在“设置 → 备份与数据”中导出或清除全部本机数据。')
              .fontSize(12.5)
              .fontColor(Palette.textMuted)
              .lineHeight(19)
              .width('100%')

            Row({ space: 6 }) {
              Text('点击查看完整')
                .fontSize(12.5)
                .fontColor(Palette.textMuted)
              Text('《隐私政策》')
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.accent)
                .onClick(() => {
                  this.onOpenDoc('privacy');
                })
              Text('和')
                .fontSize(12.5)
                .fontColor(Palette.textMuted)
              Text('《用户协议》')
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.accent)
                .onClick(() => {
                  this.onOpenDoc('agreement');
                })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 2, bottom: 2 })
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 300 })
        .scrollBar(BarState.Off)
        .align(Alignment.Top)

        // 勾选同意
        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(22)
              .height(22)
              .borderRadius(11)
              .border({ width: 1.6, color: this.checked ? Palette.accent : Palette.borderStrong })
              .backgroundColor(this.checked ? Palette.accent : Palette.surface)
            if (this.checked) {
              Image($r('app.media.ic_check'))
                .width(13)
                .height(13)
                .fillColor(Palette.textOnAccent)
            }
          }
          .width(24)
          .height(24)
          .onClick(() => {
            this.checked = !this.checked;
          })

          Text() {
            Span('我已阅读并同意')
              .fontSize(13)
              .fontColor(Palette.textSecondary)
            Span('《隐私政策》')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.accent)
              .onClick(() => {
                this.onOpenDoc('privacy');
              })
            Span('和')
              .fontSize(13)
              .fontColor(Palette.textSecondary)
            Span('《用户协议》')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.accent)
              .onClick(() => {
                this.onOpenDoc('agreement');
              })
          }
          .layoutWeight(1)
          .lineHeight(20)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 操作按钮
        Column({ space: 10 }) {
          Button(this.checked ? '同意并继续' : '请先勾选同意后继续')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.checked ? Palette.inkBtnFg : Palette.textMuted)
            .backgroundColor(this.checked ? Palette.inkBtnBg : Palette.tonalSurface)
            .height(48)
            .borderRadius(Radius.pill)
            .width('100%')
            .enabled(this.checked)
            .scale({ x: this.agreePressed ? PressScale.button : 1.0, y: this.agreePressed ? PressScale.button : 1.0 })
            .animation(pressAnim())
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.agreePressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.agreePressed = false;
              }
            })
            .onClick(() => {
              if (this.checked) {
                this.onAgree();
              }
            })

          Button('不同意并退出')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.textSecondary)
            .backgroundColor(Palette.tonalSurface)
            .height(44)
            .borderRadius(Radius.pill)
            .width('100%')
            .onClick(() => {
              this.onDisagree();
            })
        }
        .width('100%')
      }
      .width('90%')
      .constraintSize({ maxWidth: 520 })
      .padding(20)
      .borderRadius(Radius.sheet)
      .clip(true)
      .backgroundEffect(GlassMaterial.dialog())
      .border({ width: 1.0, color: Palette.glassBorderStrong })
      .shadow(Elevation.dialog())
      .transition(liquidDialogTransition())
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.overlay)
    .transition(liquidBackdropTransition())
  }
}

/**
 * 应用内完整法律文本页（隐私政策 / 用户协议）。
 */
@Component
export struct LegalDocView {
  @Prop docKind: string = 'privacy';
  onClose: () => void = () => {
  };

  build() {
    Column() {
      Row({ space: 12 }) {
        Row() {
          Image($r('app.media.ic_close'))
            .width(16)
            .height(16)
            .fillColor(Palette.textPrimary)
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .clip(true)
        .backgroundEffect(GlassMaterial.pill())
        .border({ width: 0.9, color: Palette.glassBorderStrong })
        .shadow(Elevation.pill())
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.onClose();
        })

        Column({ space: 2 }) {
          Text(legalDocTitle(this.docKind))
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)
          Text(`差点忘了 · 版本 ${APP_VERSION}`)
            .fontSize(12)
            .fontColor(Palette.textMuted)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 12, bottom: 8 })

      Scroll() {
        Column({ space: 14 }) {
          Text(legalDocIntro(this.docKind))
            .fontSize(12.5)
            .fontColor(Palette.textMuted)
            .lineHeight(20)
            .width('100%')
            .padding(14)
            .backgroundColor(Palette.tonalSurface)
            .borderRadius(Radius.md)

          ForEach(legalDocSections(this.docKind), (section: LegalSection) => {
            Column({ space: 6 }) {
              Text(section.heading)
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textPrimary)
                .width('100%')
              Text(section.body)
                .fontSize(13)
                .fontColor(Palette.textSecondary)
                .lineHeight(21)
                .width('100%')
            }
            .width('100%')
          }, (section: LegalSection) => section.heading)

          Text(`如对本政策或协议有任何疑问，请联系：${PRIVACY_CONTACT_EMAIL}`)
            .fontSize(12)
            .fontColor(Palette.textMuted)
            .lineHeight(19)
            .width('100%')
            .padding({ top: 6, bottom: 24 })
        }
        .width('100%')
        .constraintSize({ maxWidth: 720 })
        .padding({ left: 18, right: 18, top: 6 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.background)
    .transition(liquidPageTransition())
  }
}
