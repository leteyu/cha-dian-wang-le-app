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
  liquidBounceSpring,
} from '../common/AppTheme';
import {
  liquidDockMenuTransition,
  liquidStatusMorphTransition,
  liquidIconSwapTransition,
} from '../common/LiquidMotion';
import { WalletFilterCounts } from '../common/TaskLogic';
import { Haptics } from '../common/HapticFeedback';

interface StatusMenuItem {
  key: string;
  shortLabel: string;
  menuLabel: string;
  subtitle: string;
  icon: Resource;
  /** Bottom-to-top non-uniform shrinking stagger delay (nearest thumb enters first at 0ms) */
  delayMs: number;
}

interface ToolMenuItem {
  key: string;
  label: string;
  subtitle: string;
  icon: Resource;
  /** Bottom-to-top non-uniform shrinking stagger delay (nearest thumb enters first at 0ms) */
  delayMs: number;
}

// Ordered top-to-bottom visually; stagger ripples UPWARD from bottom capsule (0 -> 26 -> 48 -> 66 -> 80 -> 92ms)
const STATUS_MENU_ITEMS: StatusMenuItem[] = [
  {
    key: 'pinned',
    shortLabel: '置顶',
    menuLabel: '已置顶',
    subtitle: '优先关注的重要票卡',
    icon: $r('app.media.ic_pin'),
    delayMs: 92,
  },
  {
    key: 'overdue',
    shortLabel: '逾期',
    menuLabel: '已逾期',
    subtitle: '急需立即处理的事项',
    icon: $r('app.media.ic_bell'),
    delayMs: 80,
  },
  {
    key: 'exam',
    shortLabel: '考试',
    menuLabel: '考试日程',
    subtitle: '近期测验与考场安排',
    icon: $r('app.media.ic_calendar'),
    delayMs: 66,
  },
  {
    key: 'soon',
    shortLabel: '临近',
    menuLabel: '即将截止',
    subtitle: '24 小时内到期的任务',
    icon: $r('app.media.ic_flame'),
    delayMs: 48,
  },
  {
    key: 'today',
    shortLabel: '今日',
    menuLabel: '今日到期',
    subtitle: '今天必须完成的清单',
    icon: $r('app.media.ic_clock'),
    delayMs: 26,
  },
  {
    key: 'all',
    shortLabel: '全部',
    menuLabel: '全部状态',
    subtitle: '显示全部进行中票卡',
    icon: $r('app.media.ic_spark'),
    delayMs: 0,
  },
];

// Compact one-handed tools menu anchored to Slot 3 (0 -> 26 -> 48 -> 66ms bottom-to-top)
const TOOL_MENU_ITEMS: ToolMenuItem[] = [
  {
    key: 'sync',
    label: '同步学习通',
    subtitle: '拉取最新课程任务与通知',
    icon: $r('app.media.ic_sync'),
    delayMs: 66,
  },
  {
    key: 'add',
    label: '新建卡片',
    subtitle: '添加作业、考试或自定义提醒',
    icon: $r('app.media.ic_plus'),
    delayMs: 48,
  },
  {
    key: 'stats',
    label: '7 日趋势',
    subtitle: '查看完成率与分类统计',
    icon: $r('app.media.ic_flame'),
    delayMs: 26,
  },
  {
    key: 'focus',
    label: '25m 专注',
    subtitle: '开启沉浸番茄倒计时',
    icon: $r('app.media.ic_timer'),
    delayMs: 0,
  },
];

/**
 * Apple iOS 26 Liquid Glass Floating Capsule Dock with Origin-Aware Elastic Menus (HarmonyOS NEXT API 24)
 * - Floating frosted glass capsule pinned to bottom of screen (single-handed thumb ergonomics)
 * - Tapping the Current Status icon (Slot 2) elastically unfolds a vertical Liquid Glass status menu
 *   UPWARD directly from that icon; items stagger in one-by-one from bottom to top (shrinking delays)
 * - Selecting an option briskly retracts the menu back into the capsule (simultaneous exit, zero reverse stagger)
 *   and smoothly morphs the trigger icon & label into the newly chosen status in-place
 * - Interactive magnifying Liquid Glass Droplet lens supports 1:1 horizontal slide-to-switch with velocity stretch
 *   and Apple rubber-banding; fully interruptible at every frame
 */
@Component
export struct LiquidGlassDock {
  @Watch('onActiveViewChanged') @Prop activeView: number = 0;
  @Watch('onQuickFilterChanged') @Prop quickFilter: string = 'all';
  @Prop filterCounts: WalletFilterCounts = {
    all: 0,
    today: 0,
    soon: 0,
    exam: 0,
    overdue: 0,
    pinned: 0,
    archived: 0,
  };
  @Prop unreadNoticeCount: number = 0;
  @Prop chaoxingBusy: boolean = false;
  @Watch('onCloseMenuSignal') @Prop closeMenuSignal: number = 0;

  onSelectTab: (tabIndex: number) => void = (_idx: number) => {
  };
  onQuickFilterChange: (key: string) => void = (_key: string) => {
  };
  onOpenStats: () => void = () => {
  };
  onOpenFocus: () => void = () => {
  };
  onQuickAdd: () => void = () => {
  };
  onSyncChaoxing: () => void = () => {
  };
  onMenuOpenChange: (open: boolean) => void = (_open: boolean) => {
  };

  private readonly slotWidth: number = 64;
  private readonly slotGap: number = 4;
  private readonly slotStep: number = 68; // 64 + 4
  private readonly slotCount: number = 4;
  private readonly dockWidth: number = 280; // 64*4 + 4*3 + 12

  // Liquid glass droplet lens position & deformation state (isolated to dock: 0 parent re-renders at 120Hz)
  @State private lensX: number = 0;
  @State private isSliding: boolean = false;
  @State private hoverIndex: number = 0;
  @State private lensStretchX: number = 1.0;
  @State private dockRubberX: number = 0;
  @State private tappedIndex: number = -1;

  // Origin-aware upward elastic menu state ('none' | 'status' | 'tools')
  @State private activeMenu: string = 'none';
  @State private statusRevealed: boolean = false;
  @State private toolsRevealed: boolean = false;
  @State private pressedMenuKey: string = '';
  @State private statusMorphPulse: boolean = false;

  private dragStartLensX: number = 0;
  private prevOffsetX: number = 0;
  private prevTimeMs: number = 0;
  private instantVx: number = 0;
  private statusRevealTimer: number = -1;
  private toolsRevealTimer: number = -1;
  private pulseTimer: number = -1;
  private reportedMenuOpen: boolean = false;

  aboutToAppear(): void {
    const clamped: number = this.activeView === 1 ? 1 : 0;
    this.lensX = clamped * this.slotStep;
    this.hoverIndex = clamped;
  }

  aboutToDisappear(): void {
    this.clearTimers();
    if (this.activeMenu !== 'none') {
      this.activeMenu = 'none';
    }
    this.notifyMenuOpenState(false);
  }

  private clearTimers(): void {
    if (this.statusRevealTimer >= 0) {
      clearTimeout(this.statusRevealTimer);
      this.statusRevealTimer = -1;
    }
    if (this.toolsRevealTimer >= 0) {
      clearTimeout(this.toolsRevealTimer);
      this.toolsRevealTimer = -1;
    }
    if (this.pulseTimer >= 0) {
      clearTimeout(this.pulseTimer);
      this.pulseTimer = -1;
    }
  }

  private notifyMenuOpenState(open: boolean): void {
    if (this.reportedMenuOpen !== open) {
      this.reportedMenuOpen = open;
      this.onMenuOpenChange(open);
    }
  }

  private onActiveViewChanged(): void {
    if (this.isSliding) {
      return;
    }
    this.closeMenu(true);
    this.animateLensToSlot(this.restTabIndex(), false);
  }

  private onQuickFilterChanged(): void {
    if (this.pulseTimer >= 0) {
      clearTimeout(this.pulseTimer);
      this.pulseTimer = -1;
    }
    this.statusMorphPulse = true;
    this.pulseTimer = setTimeout(() => {
      this.statusMorphPulse = false;
      this.pulseTimer = -1;
    }, 240);
  }

  private onCloseMenuSignal(): void {
    this.closeMenu(true);
  }

  private animateLensToSlot(slotIdx: number, bouncy: boolean = false): void {
    const clamped: number = Math.max(0, Math.min(this.slotCount - 1, slotIdx));
    this.hoverIndex = clamped;
    this.getUIContext().animateTo({ curve: bouncy ? liquidBounceSpring() : liquidSpring() }, () => {
      this.lensX = clamped * this.slotStep;
      this.lensStretchX = 1.0;
      this.dockRubberX = 0;
    });
  }

  private openMenu(kind: string, notifyParent: boolean = true): void {
    this.pressedMenuKey = '';
    if (this.activeMenu === kind) {
      if (notifyParent) {
        this.notifyMenuOpenState(true);
      }
      if (!this.isSliding) {
        this.animateLensToSlot(kind === 'tools' ? 3 : 2, false);
      }
      return;
    }
    if (kind === 'status') {
      if (this.statusRevealTimer >= 0) {
        clearTimeout(this.statusRevealTimer);
        this.statusRevealTimer = -1;
      }
      this.statusRevealed = false;
      this.activeMenu = 'status';
      this.statusRevealTimer = setTimeout(() => {
        this.statusRevealed = true;
        this.statusRevealTimer = -1;
      }, 18);
      if (!this.isSliding) {
        this.animateLensToSlot(2, false);
      }
    } else if (kind === 'tools') {
      if (this.toolsRevealTimer >= 0) {
        clearTimeout(this.toolsRevealTimer);
        this.toolsRevealTimer = -1;
      }
      this.toolsRevealed = false;
      this.activeMenu = 'tools';
      this.toolsRevealTimer = setTimeout(() => {
        this.toolsRevealed = true;
        this.toolsRevealTimer = -1;
      }, 18);
      if (!this.isSliding) {
        this.animateLensToSlot(3, false);
      }
    }
    if (notifyParent) {
      this.notifyMenuOpenState(true);
    }
  }

  private closeMenu(notifyParent: boolean = true, restoreLens: boolean = true): void {
    if (this.statusRevealTimer >= 0) {
      clearTimeout(this.statusRevealTimer);
      this.statusRevealTimer = -1;
    }
    if (this.toolsRevealTimer >= 0) {
      clearTimeout(this.toolsRevealTimer);
      this.toolsRevealTimer = -1;
    }
    this.pressedMenuKey = '';
    const wasOpen: boolean = this.activeMenu !== 'none';
    if (wasOpen) {
      // Keep statusRevealed/toolsRevealed intact during container exit so ALL items retract together (zero reverse stagger!)
      this.activeMenu = 'none';
    }
    if (restoreLens && !this.isSliding && wasOpen) {
      this.animateLensToSlot(this.restTabIndex(), false);
    }
    if (notifyParent) {
      this.notifyMenuOpenState(false);
    }
  }

  private toggleMenu(kind: string): void {
    Haptics.light();
    if (this.activeMenu === kind) {
      this.closeMenu(true, true);
    } else {
      this.openMenu(kind, true);
    }
  }

  /**
   * Live scrub-peek choreography while finger slides across the bottom Liquid Glass capsule:
   * - Entering Slot 2 range -> immediately spring Status menu upward
   * - Entering Slot 3 range -> immediately retract Status & spring Tools menu upward
   * - Sliding past onto Slot 0 or Slot 1 -> immediately retract any open menu back into the capsule
   * Parent notification is deferred until release so 120Hz sliding triggers ZERO Index re-renders!
   */
  private syncMenuForHoverSlot(slotIndex: number): void {
    if (slotIndex === 2) {
      this.openMenu('status', false);
    } else if (slotIndex === 3) {
      this.openMenu('tools', false);
    } else {
      this.closeMenu(false, false);
    }
  }

  /** Settle action when finger lifts after sliding (single droplet parks cleanly on active tab or open menu slot) */
  private settleSlideTarget(idx: number): void {
    if (idx === 0 || idx === 1) {
      this.closeMenu(true, false);
      this.animateLensToSlot(idx, false);
      this.onSelectTab(idx);
      return;
    }
    if (idx === 2) {
      this.openMenu('status', true);
      this.animateLensToSlot(2, true);
    } else if (idx === 3) {
      this.openMenu('tools', true);
      this.animateLensToSlot(3, true);
    }
  }

  private restTabIndex(): number {
    return this.activeView === 1 ? 1 : 0;
  }

  /** Unified single active slot index for the ONE magnifying Liquid Glass droplet */
  private highlightedIndex(): number {
    if (this.isSliding) {
      return this.hoverIndex;
    }
    if (this.activeMenu === 'status') {
      return 2;
    }
    if (this.activeMenu === 'tools') {
      return 3;
    }
    return this.restTabIndex();
  }

  private maxLensX(): number {
    return (this.slotCount - 1) * this.slotStep;
  }

  private currentStatusMeta(): StatusMenuItem {
    for (const item of STATUS_MENU_ITEMS) {
      if (item.key === this.quickFilter) {
        return item;
      }
    }
    return STATUS_MENU_ITEMS[STATUS_MENU_ITEMS.length - 1];
  }

  private statusAccentColor(key: string): Resource {
    if (key === 'overdue') {
      return Palette.danger;
    }
    if (key === 'today' || key === 'soon') {
      return Palette.orange;
    }
    if (key === 'exam') {
      return Palette.passIndigo;
    }
    if (key === 'pinned') {
      return Palette.teal;
    }
    return Palette.textPrimary;
  }

  private statusSoftBg(key: string): Resource {
    if (key === 'overdue') {
      return Palette.dangerSoft;
    }
    if (key === 'today' || key === 'soon') {
      return Palette.orangeSoft;
    }
    if (key === 'exam') {
      return Palette.tagExamBg;
    }
    if (key === 'pinned') {
      return Palette.tealSoft;
    }
    return Palette.tonalSurface;
  }

  private toolAccentColor(key: string): Resource {
    if (key === 'focus') {
      return Palette.passIndigo;
    }
    if (key === 'stats') {
      return Palette.orange;
    }
    if (key === 'add') {
      return Palette.accent;
    }
    return Palette.teal;
  }

  private toolSoftBg(key: string): Resource {
    if (key === 'focus') {
      return Palette.tagExamBg;
    }
    if (key === 'stats') {
      return Palette.orangeSoft;
    }
    if (key === 'add') {
      return Palette.accentSoft;
    }
    return Palette.tealSoft;
  }

  private countForStatus(key: string): number {
    if (key === 'today') {
      return this.filterCounts.today;
    }
    if (key === 'soon') {
      return this.filterCounts.soon;
    }
    if (key === 'exam') {
      return this.filterCounts.exam;
    }
    if (key === 'overdue') {
      return this.filterCounts.overdue;
    }
    if (key === 'pinned') {
      return this.filterCounts.pinned;
    }
    return this.filterCounts.all;
  }

  private triggerSlotAction(idx: number): void {
    if (idx === 0 || idx === 1) {
      this.closeMenu(true, false);
      this.animateLensToSlot(idx, false);
      this.onSelectTab(idx);
      return;
    }

    if (idx === 2) {
      this.toggleMenu('status');
    } else if (idx === 3) {
      this.toggleMenu('tools');
    }
  }

  private handleSelectStatus(key: string): void {
    this.closeMenu(true, true);
    this.onQuickFilterChange(key);
  }

  private handleSelectTool(key: string): void {
    this.closeMenu(true, true);
    if (key === 'focus') {
      this.onOpenFocus();
    } else if (key === 'stats') {
      this.onOpenStats();
    } else if (key === 'add') {
      this.onQuickAdd();
    } else if (key === 'sync') {
      this.onSyncChaoxing();
    }
  }

  @Builder
  buildTabSlot(index: number, icon: Resource, label: string, showDot: boolean) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column({ space: 2 }) {
        Image(icon)
          .width(18.5)
          .height(18.5)
          .fillColor(this.highlightedIndex() === index ? Palette.textPrimary : Palette.textSecondary)
          .scale({
            x: this.highlightedIndex() === index ? (this.isSliding ? 1.16 : 1.06) : 0.96,
            y: this.highlightedIndex() === index ? (this.isSliding ? 1.16 : 1.06) : 0.96,
          })
          .animation(iconAnim())

        Text(label)
          .fontSize(10)
          .fontWeight(this.highlightedIndex() === index ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.highlightedIndex() === index ? Palette.textPrimary : Palette.textSecondary)
          .maxLines(1)
      }
      .width(this.slotWidth)
      .height(48)
      .borderRadius(24)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .scale({
        x: this.tappedIndex === index ? PressScale.icon : 1.0,
        y: this.tappedIndex === index ? PressScale.icon : 1.0,
      })
      .animation(pressAnim())

      if (showDot) {
        Row()
          .width(7.5)
          .height(7.5)
          .borderRadius(4)
          .backgroundColor(Palette.danger)
          .border({ width: 1.2, color: Palette.surface })
          .margin({ top: 7, right: 15 })
      }
    }
    .width(this.slotWidth)
    .height(48)
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.tappedIndex = index;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.tappedIndex = -1;
      }
    })
    .onClick(() => {
      if (!this.isSliding) {
        this.triggerSlotAction(index);
      }
    })
  }

  /**
   * Slot 2: Morphing Current Status Trigger Icon
   * - Shows the active status icon & short label right inside the floating bottom capsule
   * - Smoothly morphs in-place via liquidStatusMorphTransition() when a new status is selected
   * - Displays subtle active tether glow while the upward status menu is open
   */
  @Builder
  buildStatusMorphSlot() {
    Stack({ alignContent: Alignment.TopEnd }) {
      // Keyed morph container: NO extra white pill here — the single Layer 1 Liquid Glass droplet glides cleanly under Slot 2!
      Stack({ alignContent: Alignment.Center }) {
        ForEach([this.quickFilter], (activeKey: string) => {
          Column({ space: 2 }) {
            Image(this.currentStatusMeta().icon)
              .width(18.5)
              .height(18.5)
              .fillColor(
                activeKey !== 'all'
                  ? this.statusAccentColor(activeKey)
                  : (this.highlightedIndex() === 2 ? Palette.textPrimary : Palette.textSecondary)
              )
              .translate({ y: this.activeMenu === 'status' ? -1.0 : 0 })
              .scale({
                x: this.statusMorphPulse
                  ? 1.15
                  : (this.highlightedIndex() === 2 ? (this.isSliding ? 1.14 : 1.06) : 0.96),
                y: this.statusMorphPulse
                  ? 1.15
                  : (this.highlightedIndex() === 2 ? (this.isSliding ? 1.14 : 1.06) : 0.96),
              })
              .animation(iconAnim())

            Text(this.currentStatusMeta().shortLabel)
              .fontSize(10)
              .fontWeight(activeKey !== 'all' || this.highlightedIndex() === 2 ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(
                activeKey !== 'all'
                  ? this.statusAccentColor(activeKey)
                  : (this.highlightedIndex() === 2 ? Palette.textPrimary : Palette.textSecondary)
              )
              .maxLines(1)
          }
          .width(this.slotWidth)
          .height(48)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .transition(liquidStatusMorphTransition())
        }, (activeKey: string) => `dock-status-${activeKey}`)
      }
      .width(this.slotWidth)
      .height(48)
      .scale({
        x: this.tappedIndex === 2 ? PressScale.icon : 1.0,
        y: this.tappedIndex === 2 ? PressScale.icon : 1.0,
      })
      .animation(pressAnim())

      // Subtle semantic dot when a non-all status filter is active
      if (this.quickFilter !== 'all') {
        Row()
          .width(6.5)
          .height(6.5)
          .borderRadius(3.5)
          .backgroundColor(this.statusAccentColor(this.quickFilter))
          .border({ width: 1.2, color: Palette.surface })
          .margin({ top: 7, right: 14 })
          .transition(liquidIconSwapTransition())
      }
    }
    .width(this.slotWidth)
    .height(48)
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.tappedIndex = 2;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.tappedIndex = -1;
      }
    })
    .onClick(() => {
      if (!this.isSliding) {
        this.triggerSlotAction(2);
      }
    })
  }

  /** Slot 3: Quick One-Handed Tools Menu Trigger (shares the single Layer 1 Liquid Glass droplet!) */
  @Builder
  buildToolsSlot() {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 2 }) {
        if (this.activeMenu === 'tools') {
          Image($r('app.media.ic_close'))
            .width(15.5)
            .height(15.5)
            .fillColor(Palette.textPrimary)
            .transition(liquidIconSwapTransition())
        } else {
          Image($r('app.media.ic_timer'))
            .width(18.5)
            .height(18.5)
            .fillColor(this.highlightedIndex() === 3 ? Palette.textPrimary : Palette.textSecondary)
            .scale({
              x: this.highlightedIndex() === 3 ? (this.isSliding ? 1.14 : 1.06) : 0.96,
              y: this.highlightedIndex() === 3 ? (this.isSliding ? 1.14 : 1.06) : 0.96,
            })
            .animation(iconAnim())
            .transition(liquidIconSwapTransition())
        }

        Text(this.activeMenu === 'tools' ? '收起' : '工具')
          .fontSize(10)
          .fontWeight(this.highlightedIndex() === 3 ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.highlightedIndex() === 3 ? Palette.textPrimary : Palette.textSecondary)
          .maxLines(1)
      }
      .width(this.slotWidth)
      .height(48)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .scale({
        x: this.tappedIndex === 3 ? PressScale.icon : 1.0,
        y: this.tappedIndex === 3 ? PressScale.icon : 1.0,
      })
      .animation(pressAnim())
    }
    .width(this.slotWidth)
    .height(48)
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.tappedIndex = 3;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.tappedIndex = -1;
      }
    })
    .onClick(() => {
      if (!this.isSliding) {
        this.triggerSlotAction(3);
      }
    })
  }

  /** Upward Elastic Staggered Status Menu anchored directly above Slot 2 */
  @Builder
  buildStatusPopupMenu() {
    Stack({ alignContent: Alignment.Top }) {
      // Subtle top convex glass specular sheen
      Row()
        .width('100%')
        .height(42)
        .linearGradient({
          angle: 180,
          colors: [
            [Palette.glassSheenTop, 0.0],
            ['#00FFFFFF', 1.0],
          ],
        })
        .hitTestBehavior(HitTestMode.None)

      Column({ space: 4 }) {
        // Subtle header cue anchored at top of upward list
        Row() {
          Text('切换卡片状态')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textMuted)
            .letterSpacing(0.3)
          Blank()
          Text(`共 ${this.filterCounts.all} 项`)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.textMuted)
            .fontFeature(TABULAR_NUMS)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .opacity(this.statusRevealed ? 1.0 : 0.0)
        .animation({ duration: 200, delay: this.statusRevealed ? 96 : 0, curve: easeOutCurve() })

        // Staggered status items: bottommost (nearest thumb) slides up first at 0ms, cascading upward
        ForEach(STATUS_MENU_ITEMS, (item: StatusMenuItem) => {
          Row({ space: 10 }) {
            // Semantic circular icon badge
            Row() {
              Image(item.icon)
                .width(15.5)
                .height(15.5)
                .fillColor(this.statusAccentColor(item.key))
            }
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.statusSoftBg(item.key))
            .justifyContent(FlexAlign.Center)

            Column({ space: 1 }) {
              Text(item.menuLabel)
                .fontSize(13.5)
                .fontWeight(this.quickFilter === item.key ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(Palette.textPrimary)
                .maxLines(1)
              Text(item.subtitle)
                .fontSize(10.5)
                .fontColor(Palette.textMuted)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            // Live count badge
            Text(`${this.countForStatus(item.key)}`)
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.quickFilter === item.key ? this.statusAccentColor(item.key) : Palette.textMuted)
              .fontFeature(TABULAR_NUMS)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(Radius.pill)
              .backgroundColor(this.quickFilter === item.key ? this.statusSoftBg(item.key) : Color.Transparent)

            // Active checkmark
            if (this.quickFilter === item.key) {
              Row() {
                Image($r('app.media.ic_check'))
                  .width(12)
                  .height(12)
                  .fillColor(Palette.inkBtnFg)
              }
              .width(20)
              .height(20)
              .borderRadius(10)
              .backgroundColor(Palette.inkBtnBg)
              .justifyContent(FlexAlign.Center)
              .transition(liquidIconSwapTransition())
            }
          }
          .width('100%')
          .padding({ left: 8, right: 10, top: 6.5, bottom: 6.5 })
          .borderRadius(15)
          .backgroundColor(this.quickFilter === item.key ? Palette.glassSurface : Color.Transparent)
          .border({
            width: this.quickFilter === item.key ? 0.6 : 0,
            color: Palette.glassBorder,
          })
          .opacity(this.statusRevealed ? 1.0 : 0.0)
          .translate({ y: this.statusRevealed ? 0 : 14 })
          .scale({
            x: this.pressedMenuKey === item.key ? PressScale.row : (this.statusRevealed ? 1.0 : 0.94),
            y: this.pressedMenuKey === item.key ? PressScale.row : (this.statusRevealed ? 1.0 : 0.94),
            centerX: '50%',
            centerY: '100%',
          })
          .animation(
            this.pressedMenuKey === item.key
              ? pressAnim()
              : { duration: 240, delay: this.statusRevealed ? item.delayMs : 0, curve: easeOutCurve() }
          )
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.pressedMenuKey = item.key;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.pressedMenuKey = '';
            }
          })
          .onClick(() => {
            this.handleSelectStatus(item.key);
          })
        }, (item: StatusMenuItem) => `status-menu-${item.key}`)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 8, bottom: 8 })
    }
    .width(236)
    .borderRadius(24)
    .clip(true)
    .backgroundEffect(GlassMaterial.dialog())
    .border({ width: 0.9, color: Palette.glassBorderStrong })
    .shadow(Elevation.dialog())
    .margin({ bottom: 86, left: 28 })
    .transition(liquidDockMenuTransition('62%'))
    .onClick(() => {
    })
  }

  /** Upward Elastic Staggered Tools Menu anchored directly above Slot 3 */
  @Builder
  buildToolsPopupMenu() {
    Stack({ alignContent: Alignment.Top }) {
      Row()
        .width('100%')
        .height(40)
        .linearGradient({
          angle: 180,
          colors: [
            [Palette.glassSheenTop, 0.0],
            ['#00FFFFFF', 1.0],
          ],
        })
        .hitTestBehavior(HitTestMode.None)

      Column({ space: 4 }) {
        Row() {
          Text('快捷操作')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textMuted)
            .letterSpacing(0.3)
          Blank()
          Text('单手直达')
            .fontSize(10.5)
            .fontColor(Palette.textMuted)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .opacity(this.toolsRevealed ? 1.0 : 0.0)
        .animation({ duration: 190, delay: this.toolsRevealed ? 72 : 0, curve: easeOutCurve() })

        ForEach(TOOL_MENU_ITEMS, (item: ToolMenuItem) => {
          Row({ space: 10 }) {
            Row() {
              Image(item.icon)
                .width(15.5)
                .height(15.5)
                .fillColor(this.toolAccentColor(item.key))
            }
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.toolSoftBg(item.key))
            .justifyContent(FlexAlign.Center)

            Column({ space: 1 }) {
              Text(item.key === 'sync' && this.chaoxingBusy ? '正在同步学习通…' : item.label)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.textPrimary)
                .maxLines(1)
              Text(item.subtitle)
                .fontSize(10.5)
                .fontColor(Palette.textMuted)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Image($r('app.media.ic_chevron_right'))
              .width(12)
              .height(12)
              .fillColor(Palette.textMuted)
          }
          .width('100%')
          .padding({ left: 8, right: 10, top: 7.5, bottom: 7.5 })
          .borderRadius(16)
          .opacity(this.toolsRevealed ? 1.0 : 0.0)
          .translate({ y: this.toolsRevealed ? 0 : 14 })
          .scale({
            x: this.pressedMenuKey === item.key ? PressScale.row : (this.toolsRevealed ? 1.0 : 0.94),
            y: this.pressedMenuKey === item.key ? PressScale.row : (this.toolsRevealed ? 1.0 : 0.94),
            centerX: '50%',
            centerY: '100%',
          })
          .animation(
            this.pressedMenuKey === item.key
              ? pressAnim()
              : { duration: 230, delay: this.toolsRevealed ? item.delayMs : 0, curve: easeOutCurve() }
          )
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.pressedMenuKey = item.key;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.pressedMenuKey = '';
            }
          })
          .onClick(() => {
            this.handleSelectTool(item.key);
          })
        }, (item: ToolMenuItem) => `tool-menu-${item.key}`)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 8, bottom: 8 })
    }
    .width(224)
    .borderRadius(24)
    .clip(true)
    .backgroundEffect(GlassMaterial.dialog())
    .border({ width: 0.9, color: Palette.glassBorderStrong })
    .shadow(Elevation.dialog())
    .margin({ bottom: 86, left: 48 })
    .transition(liquidDockMenuTransition('82%'))
    .onClick(() => {
    })
  }

  build() {
    // Bottom-anchored Stack (clip=false): bottom capsule never shifts a single pixel when menus expand/collapse!
    Stack({ alignContent: Alignment.Bottom }) {
      // Origin-aware upward elastic Liquid Glass menus floating directly above their trigger slots
      if (this.activeMenu === 'status') {
        this.buildStatusPopupMenu()
      }
      if (this.activeMenu === 'tools') {
        this.buildToolsPopupMenu()
      }

      // Outer Floating Apple Liquid Glass Capsule pinned to bottom of screen
      Stack({ alignContent: Alignment.Start }) {
        // Layer 0: Clean Uniform Optical Backdrop Frosted Liquid Glass Pill (100% even in BOTH light & dark modes!)
        Row()
          .width('100%')
          .height('100%')
          .borderRadius(30)
          .clip(true)
          .backgroundEffect(GlassMaterial.dock())
          .border({ width: 0.9, color: Palette.glassBorderStrong })
          .shadow({ radius: 22, color: Palette.glassShadow, offsetX: 0, offsetY: 8 })
          .hitTestBehavior(HitTestMode.None)

        // Layer 1: Clipped Inner Track holding the SINGLE Liquid Glass Magnifying Droplet (NEVER overflows capsule rim!)
        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width(this.slotWidth)
            .height(48)
            .borderRadius(24)
            .backgroundColor(Palette.glassLens)
            .border({
              width: this.isSliding ? 1.0 : 0.8,
              color: this.isSliding ? Palette.glassBorderStrong : Palette.glassBorder,
            })
            .shadow({
              radius: this.isSliding ? 14 : 8,
              color: Palette.glassShadow,
              offsetX: 0,
              offsetY: this.isSliding ? 4 : 2,
            })
            .margin({ left: 6 })
            .translate({ x: this.lensX })
            .scale({
              x: this.isSliding ? this.lensStretchX : 1.0,
              y: this.isSliding ? 1.06 : 1.0,
            })
            .animation(this.isSliding ? { duration: 0 } : { curve: liquidSpring() })
        }
        .width('100%')
        .height('100%')
        .borderRadius(30)
        .clip(true)
        .hitTestBehavior(HitTestMode.None)

        // Layer 2: 4 Interactive Slots (卡包 | 清单 | 当前状态变形触发器 | 快捷工具)
        Row({ space: this.slotGap }) {
          this.buildTabSlot(0, $r('app.media.ic_wallet'), '卡包', false)
          this.buildTabSlot(1, $r('app.media.ic_tasks'), '清单', this.unreadNoticeCount > 0)
          this.buildStatusMorphSlot()
          this.buildToolsSlot()
        }
        .padding({ left: 6, right: 6 })
      }
      .width(this.dockWidth)
      .height(60)
      .borderRadius(30)
      .clip(false)
      .translate({ x: this.dockRubberX })
      .scale({
        x: this.isSliding ? 1.018 : 1.0,
        y: this.isSliding ? 1.018 : 1.0,
      })
      .animation(this.isSliding ? { duration: 120, curve: easeOutCurve() } : { curve: liquidSpring() })
      .margin({ bottom: 18 })
      .gesture(
        PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 5 })
          .onActionStart((event: GestureEvent) => {
            this.tappedIndex = -1;
            this.isSliding = true;
            const currentAnchorX: number = this.highlightedIndex() * this.slotStep;
            let startX: number = currentAnchorX;
            if (event.fingerList !== undefined && event.fingerList.length > 0) {
              const fingerX: number = event.fingerList[0].localX - 6 - this.slotWidth / 2;
              const clampedFingerX: number = Math.max(0, Math.min(this.maxLensX(), fingerX));
              if (Math.abs(clampedFingerX - currentAnchorX) > this.slotStep * 0.55) {
                startX = clampedFingerX;
              }
            }
            this.dragStartLensX = startX;
            this.lensX = startX;
            this.hoverIndex = Math.max(0, Math.min(this.slotCount - 1, Math.round(startX / this.slotStep)));
            this.syncMenuForHoverSlot(this.hoverIndex);
            this.lensStretchX = 1.04;
            this.dockRubberX = 0;
            this.prevOffsetX = 0;
            this.prevTimeMs = Date.now();
            this.instantVx = 0;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.isSliding) {
              return;
            }
            const now: number = Date.now();
            const dt: number = Math.max(4, now - this.prevTimeMs);
            const sampleVx: number = (event.offsetX - this.prevOffsetX) / dt;
            this.instantVx = this.instantVx * 0.4 + sampleVx * 0.6;
            this.prevOffsetX = event.offsetX;
            this.prevTimeMs = now;

            const rawX: number = this.dragStartLensX + event.offsetX;
            const maxX: number = this.maxLensX();
            if (rawX < 0) {
              // Strictly keep droplet inside glass capsule track; whole capsule rubber-bands & droplet squishes gently!
              this.lensX = 0;
              this.dockRubberX = rubberband(rawX, 24, 0.25);
              this.lensStretchX = Math.max(0.93, 1.0 - Math.min(0.07, Math.abs(rawX) * 0.0014));
            } else if (rawX > maxX) {
              const over: number = rawX - maxX;
              this.lensX = maxX;
              this.dockRubberX = rubberband(over, 24, 0.25);
              this.lensStretchX = Math.max(0.93, 1.0 - Math.min(0.07, over * 0.0014));
            } else {
              this.lensX = rawX;
              this.dockRubberX = 0;
              // Taper horizontal elongation smoothly near left/right glass walls so droplet never pokes past rim!
              const edgeFactor: number = Math.min(1.0, Math.min(rawX, maxX - rawX) / 34.0);
              const speedBoost: number = Math.min(0.08, Math.abs(this.instantVx) * 0.08);
              this.lensStretchX = 1.02 + edgeFactor * (0.04 + speedBoost);
            }

            const nearest: number = Math.max(0, Math.min(this.slotCount - 1, Math.round(this.lensX / this.slotStep)));
            if (this.hoverIndex !== nearest) {
              this.hoverIndex = nearest;
              Haptics.tick();
              this.syncMenuForHoverSlot(nearest);
            }
          })
          .onActionEnd(() => {
            if (!this.isSliding) {
              return;
            }
            // Deliberate slow scrub lands cleanly on the previewed slot; fast flicks project forward cleanly
            const velocityProjection: number = Math.abs(this.instantVx) > 0.35 ? this.instantVx * 58 : 0;
            const projectedX: number = this.lensX + velocityProjection;
            const targetIdx: number = Math.max(0, Math.min(this.slotCount - 1, Math.round(projectedX / this.slotStep)));
            this.isSliding = false;
            this.settleSlideTarget(targetIdx);
          })
          .onActionCancel(() => {
            if (!this.isSliding) {
              return;
            }
            const backTab: number = this.restTabIndex();
            this.isSliding = false;
            this.closeMenu(true, false);
            this.animateLensToSlot(backTab, false);
          })
      )
    }
    .clip(false)
  }
}
