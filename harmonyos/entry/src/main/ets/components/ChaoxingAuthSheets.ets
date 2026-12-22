import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Palette, Radius, Elevation, GlassMaterial, TABULAR_NUMS } from '../common/AppTheme';
import { liquidDialogTransition, liquidBackdropTransition, liquidPageTransition } from '../common/LiquidMotion';
import { chaoxingUserAgent } from '../services/ChaoxingService';

@Component
export struct WebLoginSheet {
  controller: webview.WebviewController = new webview.WebviewController();
  @Prop webLoginUrl: string = '';
  @Prop webLoginTitle: string = '学习通官方登录页';
  @Prop webLoginProgress: number = 0;
  @Prop webLoginBusy: boolean = false;
  @Prop webLoginMessage: string = '';
  @Prop webLoginVerifyMode: boolean = false;
  @Prop webLoginTaskMode: boolean = false;

  onClose: () => void = () => {
  };
  onPrimaryAction: () => void = () => {
  };
  onProgressUpdate: (progress: number) => void = (progress: number) => {
  };
  onPageFinished: (url: string) => void = (url: string) => {
  };
  onSheetAppear: () => void = () => {
  };
  onSheetDisappear: () => void = () => {
  };

  private headerTitle(): string {
    if (this.webLoginTaskMode) {
      return '学习通任务';
    }
    if (this.webLoginVerifyMode) {
      return '学习通安全验证';
    }
    return '学习通官方登录';
  }

  private actionText(): string {
    if (this.webLoginBusy) {
      return '确认中…';
    }
    if (this.webLoginTaskMode) {
      return '关闭';
    }
    if (this.webLoginVerifyMode) {
      return '验证完成';
    }
    return '我已登录';
  }

  private footerHint(): string {
    if (this.webLoginMessage.length > 0) {
      return this.webLoginMessage;
    }
    if (this.webLoginTaskMode) {
      return '在官方页面完成任务后，点右上角“关闭”返回。';
    }
    if (this.webLoginVerifyMode) {
      return '完成官方页面上的安全验证后，点右上角“验证完成”。';
    }
    return '在官方页面完成登录（含滑块验证）后，离开登录页会自动确认并连接。';
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Button('返回')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.textPrimary)
          .backgroundColor(Palette.tonalSurface)
          .height(36)
          .borderRadius(Radius.pill)
          .padding({ left: 16, right: 16 })
          .onClick(() => {
            this.onClose();
          })

        Column({ space: 2 }) {
          Text(this.headerTitle())
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)
            .maxLines(1)
          Text(this.webLoginTitle)
            .fontSize(11)
            .fontColor(Palette.textMuted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        Button(this.actionText())
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.textOnAccent)
          .backgroundColor(Palette.accent)
          .height(36)
          .borderRadius(Radius.pill)
          .padding({ left: 16, right: 16 })
          .enabled(!this.webLoginBusy)
          .onClick(() => {
            this.onPrimaryAction();
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 10 })
      .backgroundEffect(GlassMaterial.toolbar())

      if (this.webLoginProgress > 0 && this.webLoginProgress < 100) {
        Progress({ value: this.webLoginProgress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(3)
          .color(Palette.accent)
          .backgroundColor(Palette.tonalSurface)
      } else {
        Divider().color(Palette.border)
      }

      Web({ src: this.webLoginUrl, controller: this.controller })
        .width('100%')
        .layoutWeight(1)
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .fileAccess(false)
        .onlineImageAccess(true)
        .mixedMode(MixedMode.Compatible)
        .zoomAccess(true)
        .overviewModeAccess(true)
        .onControllerAttached(() => {
          try {
            this.controller.setCustomUserAgent(chaoxingUserAgent());
          } catch (error) {
            hilog.warn(0x0000, 'ChadianLocal', 'web login set UA failed: %{public}s', JSON.stringify(error));
          }
          try {
            this.controller.loadUrl(this.webLoginUrl);
          } catch (error) {
            hilog.warn(0x0000, 'ChadianLocal', 'web login loadUrl failed: %{public}s', JSON.stringify(error));
          }
        })
        .onProgressChange((event: OnProgressChangeEvent) => {
          this.onProgressUpdate(event.newProgress);
        })
        .onPageEnd((event: OnPageEndEvent) => {
          this.onPageFinished(event.url);
        })
        .onErrorReceive((event: OnErrorReceiveEvent) => {
          if (event.error !== undefined && event.error.getErrorInfo() !== undefined &&
            event.error.getErrorInfo().length > 0) {
            hilog.warn(0x0000, 'ChadianLocal', 'web login error: %{public}s', event.error.getErrorInfo());
          }
        })

      Row() {
        Text(this.footerHint())
          .fontSize(12)
          .fontColor(Palette.textSecondary)
          .lineHeight(18)
          .width('100%')
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 12 })
      .backgroundEffect(GlassMaterial.toolbar())
      .border({ width: { top: 0.8 }, color: Palette.glassBorder })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.surface)
    .transition(liquidPageTransition())
    .onAppear(() => {
      this.onSheetAppear();
    })
    .onDisAppear(() => {
      this.onSheetDisappear();
    })
  }
}

@Component
export struct PasswordLoginSheet {
  @Link pwdMode: string;
  @Link pwdAccount: string;
  @Link pwdPassword: string;
  @Link smsCode: string;
  @Link pwdAgreed: boolean;
  @Prop pwdError: string = '';
  @Prop pwdBusy: boolean = false;
  @Prop smsBusy: boolean = false;
  @Prop smsCountdown: number = 0;

  onClose: () => void = () => {
  };
  onSwitchMode: (mode: string) => void = (mode: string) => {
  };
  onSendSms: () => void = () => {
  };
  onSubmitPassword: () => void = () => {
  };
  onSubmitSms: () => void = () => {
  };
  onOpenWebLogin: () => void = () => {
  };

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 16 }) {
        // M3 drag handle
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(Palette.borderStrong)

        Row() {
          Column({ space: 3 }) {
            Text('连接学习通账号')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textPrimary)
            Text('凭据仅在内存中用于本次 HTTPS 登录，不持久化保存')
              .fontSize(12)
              .fontColor(Palette.textMuted)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row() {
            Image($r('app.media.ic_close'))
              .width(15)
              .height(15)
              .fillColor(Palette.textSecondary)
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(Palette.tonalSurface)
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.onClose();
          })
        }
        .width('100%')

        // M3 segmented pill tabs
        Row({ space: 6 }) {
          Button('账号密码')
            .fontSize(13)
            .fontWeight(this.pwdMode === 'password' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.pwdMode === 'password' ? Palette.accentOnContainer : Palette.textSecondary)
            .backgroundColor(this.pwdMode === 'password' ? Palette.accentContainer : Color.Transparent)
            .height(38)
            .borderRadius(Radius.pill)
            .layoutWeight(1)
            .onClick(() => {
              this.onSwitchMode('password');
            })

          Button('短信验证码')
            .fontSize(13)
            .fontWeight(this.pwdMode === 'sms' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.pwdMode === 'sms' ? Palette.accentOnContainer : Palette.textSecondary)
            .backgroundColor(this.pwdMode === 'sms' ? Palette.accentContainer : Color.Transparent)
            .height(38)
            .borderRadius(Radius.pill)
            .layoutWeight(1)
            .onClick(() => {
              this.onSwitchMode('sms');
            })
        }
        .width('100%')
        .padding(4)
        .backgroundColor(Palette.tonalSurface)
        .borderRadius(Radius.pill)

        Column({ space: 6 }) {
          Text(this.pwdMode === 'sms' ? '手机号' : '手机号 / 学习通账号')
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textSecondary)
            .width('100%')
          TextInput({ text: this.pwdAccount, placeholder: this.pwdMode === 'sms' ? '请输入 11 位手机号' : '请输入手机号或学习通账号' })
            .height(46)
            .fontSize(14.5)
            .fontColor(Palette.textPrimary)
            .placeholderColor(Palette.textMuted)
            .backgroundColor(Palette.input)
            .borderRadius(Radius.md)
            .padding({ left: 16, right: 16 })
            .onChange((value: string) => {
              this.pwdAccount = value;
            })
        }
        .width('100%')

        if (this.pwdMode === 'password') {
          Column({ space: 6 }) {
            Text('登录密码')
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textSecondary)
              .width('100%')
            TextInput({ text: this.pwdPassword, placeholder: '请输入学习通密码' })
              .type(InputType.Password)
              .height(46)
              .fontSize(14.5)
              .fontColor(Palette.textPrimary)
              .placeholderColor(Palette.textMuted)
              .backgroundColor(Palette.input)
              .borderRadius(Radius.md)
              .padding({ left: 16, right: 16 })
              .onChange((value: string) => {
                this.pwdPassword = value;
              })
          }
          .width('100%')
        } else {
          Column({ space: 6 }) {
            Text('短信验证码')
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textSecondary)
              .width('100%')
            Row({ space: 8 }) {
              TextInput({ text: this.smsCode, placeholder: '请输入验证码' })
                .type(InputType.Number)
                .height(46)
                .fontSize(14.5)
                .fontColor(Palette.textPrimary)
                .placeholderColor(Palette.textMuted)
                .backgroundColor(Palette.input)
                .borderRadius(Radius.md)
                .padding({ left: 16, right: 16 })
                .layoutWeight(1)
                .onChange((value: string) => {
                  this.smsCode = value;
                })
              Button(this.smsBusy ? '发送中…' : (this.smsCountdown > 0 ? `${this.smsCountdown}s` : '获取验证码'))
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.accentOnContainer)
                .backgroundColor(Palette.accentContainer)
                .height(46)
                .borderRadius(Radius.pill)
                .padding({ left: 16, right: 16 })
                .enabled(!this.smsBusy && this.smsCountdown <= 0)
                .onClick(() => {
                  this.onSendSms();
                })
            }
            .width('100%')
          }
          .width('100%')
        }

        Row({ space: 8 }) {
          Checkbox({ name: 'pwd_agree' })
            .select(this.pwdAgreed)
            .selectedColor(Palette.accent)
            .width(18)
            .height(18)
            .onChange((checked: boolean) => {
              this.pwdAgreed = checked;
            })
          Text('我已了解：本应用仅在本机直连学习通官方 HTTPS，不保存密码或验证码，同步仅只读课程任务。')
            .fontSize(12)
            .fontColor(Palette.textSecondary)
            .lineHeight(18)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        if (this.pwdError.length > 0) {
          Text(this.pwdError)
            .fontSize(12)
            .fontColor(Palette.danger)
            .lineHeight(18)
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .backgroundColor(Palette.dangerSoft)
            .borderRadius(Radius.md)
          if (this.pwdError.indexOf('安全验证') >= 0 || this.pwdError.indexOf('9010') >= 0 ||
            this.pwdError.indexOf('滑块') >= 0 || this.pwdError.indexOf('限制访问') >= 0) {
            Button('去官方登录页完成验证 ›')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.orange)
              .backgroundColor(Palette.orangeSoft)
              .height(40)
              .borderRadius(Radius.pill)
              .width('100%')
              .onClick(() => {
                this.onClose();
                this.onOpenWebLogin();
              })
          }
        }

        Button(this.pwdBusy ? '登录中…' : (this.pwdMode === 'sms' ? '短信登录并同步' : '登录并同步'))
          .fontSize(14.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.textOnAccent)
          .backgroundColor(Palette.accent)
          .height(48)
          .borderRadius(Radius.pill)
          .width('100%')
          .enabled(!this.pwdBusy)
          .onClick(() => {
            if (this.pwdMode === 'sms') {
              this.onSubmitSms();
            } else {
              this.onSubmitPassword();
            }
          })

        Row() {
          Text('遇到滑块或人机验证？')
            .fontSize(12.5)
            .fontColor(Palette.textMuted)
          Text(' 改用官方登录页 ›')
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.accent)
            .onClick(() => {
              this.onClose();
              this.onOpenWebLogin();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
      .width('92%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 24, right: 24, top: 12, bottom: 22 })
      .borderRadius(Radius.sheet)
      .clip(true)
      .backgroundEffect(GlassMaterial.dialog())
      .border({ width: 1.0, color: Palette.glassBorderStrong })
      .shadow(Elevation.dialog())
      .transition(liquidDialogTransition())
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.overlay)
    .transition(liquidBackdropTransition())
    .onClick(() => {
      if (!this.pwdBusy) {
        this.onClose();
      }
    })
  }
}
