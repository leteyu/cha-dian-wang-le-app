import { AttributeUpdater, curves } from '@kit.ArkUI';
import { TaskItem, TaskStats } from '../model/AppModels';
import {
  Palette,
  Radius,
  Elevation,
  GlassMaterial,
  PressScale,
  TABULAR_NUMS,
  pressAnim,
  iconAnim,
  iconSpring,
  stateAnim,
  easeOutCurve,
  rubberband,
  liquidSpring,
  liquidSnapSpring,
  liquidIconSwapTransition,
} from '../common/AppTheme';
import {
  liquidAccordionTransition,
  liquidBackdropTransition,
  liquidDialogTransition,
  liquidPopTransition,
} from '../common/LiquidMotion';
import { formatDateTime, formatFullDateTime, parseDueMs } from '../common/DateUtils';
import { Haptics } from '../common/HapticFeedback';
import {
  dueTone,
  isTaskDone,
  isTaskPinned,
  taskCountdownText,
  taskFactText,
  taskKindKey,
  taskScoreText,
} from '../common/TaskLogic';

interface MeshSkin {
  id: number;
  name: string;
  gradStart: string;
  gradMid: string;
  gradEnd: string;
  orbA: string;
  orbB: string;
  inkPrimary: string;
  inkSecondary: string;
}

/** Precomputed immutable view-model per card so 120Hz scrolling does ZERO Date.parse / string formatting */
interface DeckCardVM {
  key: string;
  cardIndex: number;
  isHero: boolean;
  taskId: string;
  kindLabel: string;
  pillText: string;
  badgeText: string;
  badgeUrgent: boolean;
  pinned: boolean;
  title: string;
  course: string;
  noteText: string;
  footerLeft: string;
  footerRight: string;
  bigMetric: string;
  bigMetricTone: number; // 0 normal, 1 urgent, 2 overdue
  heroTodo: number;
  heroDone: number;
  heroTotal: number;
  progress: number;
  rate: number;
  skinId: number;
}

const MESH_SKINS: MeshSkin[] = [
  {
    id: 0,
    name: '晨曦金',
    gradStart: '#7AFFEFC2',
    gradMid: '#6BFFD68A',
    gradEnd: '#75F2AE57',
    orbA: '#48FF9F43',
    orbB: '#38FFF8E1',
    inkPrimary: '#24180A',
    inkSecondary: '#593F1B',
  },
  {
    id: 1,
    name: '冰川蓝',
    gradStart: '#7ADCEBFF',
    gradMid: '#6BB3D6FF',
    gradEnd: '#7577B2FA',
    orbA: '#484F9CF9',
    orbB: '#38E2CEFF',
    inkPrimary: '#0F1B2E',
    inkSecondary: '#2E486E',
  },
  {
    id: 2,
    name: '青柠绿',
    gradStart: '#7AD5F7E6',
    gradMid: '#6B99E4BC',
    gradEnd: '#75C8DF78',
    orbA: '#483FD18C',
    orbB: '#3CF5E47C',
    inkPrimary: '#0E2419',
    inkSecondary: '#28523D',
  },
  {
    id: 3,
    name: '樱桃粉',
    gradStart: '#7AFFE0E8',
    gradMid: '#6BFAB3C5',
    gradEnd: '#75F2857D',
    orbA: '#48EC6E78',
    orbB: '#38FDC896',
    inkPrimary: '#291218',
    inkSecondary: '#66343F',
  },
  {
    id: 4,
    name: '星云紫',
    gradStart: '#7AE9E2FF',
    gradMid: '#6BCAB7FF',
    gradEnd: '#7591A5FB',
    orbA: '#488E79FA',
    orbB: '#38F2B5DC',
    inkPrimary: '#18112B',
    inkSecondary: '#433569',
  },
  {
    id: 5,
    name: '琥珀桃',
    gradStart: '#7AFFE5CF',
    gradMid: '#6BFCC094',
    gradEnd: '#75F39062',
    orbA: '#48F07D4B',
    orbB: '#38A8DCF2',
    inkPrimary: '#26160D',
    inkSecondary: '#613924',
  },
];

const PROGRESS_STOPS: number[] = [0, 25, 50, 75, 100];
// Commanding Apple-proportion pass card (236x352): rotating -90deg yields clean 352x236 landscape!
const CARD_PORTRAIT_W: number = 236;
const CARD_PORTRAIT_H: number = 352;
const CAROUSEL_TOP_Y: number = 46;
const EXPANDED_TOP_Y: number = 8;
const MORPH_DELTA_Y: number = (EXPANDED_TOP_Y + CARD_PORTRAIT_W / 2) - (CAROUSEL_TOP_Y + CARD_PORTRAIT_H / 2);

function meshSkinById(id: number): MeshSkin {
  if (id >= 0 && id < MESH_SKINS.length) {
    return MESH_SKINS[id];
  }
  return MESH_SKINS[0];
}

/** LazyForEach data source so Swiper only instantiates visible + cachedCount(2) cards instead of all N cards */
class CardDeckDataSource implements IDataSource {
  private items: DeckCardVM[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): DeckCardVM {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const pos: number = this.listeners.indexOf(listener);
    if (pos >= 0) {
      this.listeners.splice(pos, 1);
    }
  }

  setItems(next: DeckCardVM[]): void {
    this.items = next.slice();
    for (const listener of this.listeners) {
      listener.onDataReloaded();
    }
  }
}

/**
 * Pure Immutable GPU-Cached Portrait Card Face
 * - ZERO @State, ZERO .animation, ZERO dynamic border/shadow
 * - Rasterized ONCE into an offscreen GPU texture via .renderGroup(true);
 *   120Hz Swiper translation & scale composite the cached bitmap with ZERO repaint or re-blur!
 */
@Component
struct PortraitCardFace {
  @Prop vm: DeckCardVM;

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // Soft dreamy radial mesh orbs (same-hue transparent edge -> ZERO chalky white washout!)
      Row()
        .width(248)
        .height(248)
        .borderRadius(124)
        .radialGradient({
          center: ['50%', '50%'],
          radius: '50%',
          colors: [
            [meshSkinById(this.vm.skinId).orbA, 0.0],
            ['#00000000', 1.0]
          ]
        })
        .position({ x: '26%', y: '44%' })
      Row()
        .width(196)
        .height(196)
        .borderRadius(98)
        .radialGradient({
          center: ['50%', '50%'],
          radius: '50%',
          colors: [
            [meshSkinById(this.vm.skinId).orbB, 0.0],
            ['#00000000', 1.0]
          ]
        })
        .position({ x: -52, y: -32 })

      // Razor-thin top specular rim only (28vp subtle crystal lip — NEVER washes out the top color!)
      Row()
        .width('100%')
        .height(28)
        .linearGradient({
          angle: 180,
          colors: [
            ['#48FFFFFF', 0.0],
            ['#00FFFFFF', 1.0]
          ]
        })

      Column() {
        // Top Row: Translucent Frosted Glass Pill + Spark Seal (ZERO harsh solid ketchup-red blocks!)
        Row({ space: 8 }) {
          Text(this.vm.pillText)
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.vm.badgeUrgent ? '#B91C1C' : meshSkinById(this.vm.skinId).inkPrimary)
            .backgroundColor(this.vm.badgeUrgent ? '#D9FEE2E2' : '#78FFFFFF')
            .border({ width: 0.8, color: this.vm.badgeUrgent ? '#80DC2626' : '#A6FFFFFF' })
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Radius.pill)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 150 })

          Blank()

          Row() {
            Image($r('app.media.ic_spark'))
              .width(14)
              .height(14)
              .fillColor(meshSkinById(this.vm.skinId).inkPrimary)
              .opacity(0.84)
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor('#8EFFFFFF')
          .border({ width: 0.8, color: '#B8FFFFFF' })
          .justifyContent(FlexAlign.Center)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Blank()
          .layoutWeight(1)

        if (this.vm.isHero) {
          Column({ space: 8 }) {
            Row({ space: 5 }) {
              Text(`${this.vm.heroTodo}`)
                .fontSize(46)
                .fontWeight(FontWeight.Bolder)
                .fontColor(meshSkinById(this.vm.skinId).inkPrimary)
                .fontFeature(TABULAR_NUMS)
                .letterSpacing(-1.2)
                .lineHeight(48)
              Text('项待办')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(meshSkinById(this.vm.skinId).inkSecondary)
                .margin({ bottom: 5 })
            }
            .alignItems(VerticalAlign.Bottom)

            Text(this.vm.title)
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(meshSkinById(this.vm.skinId).inkPrimary)
              .opacity(0.82)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        } else {
          Column({ space: 7 }) {
            Row({ space: 4 }) {
              if (this.vm.pinned) {
                Image($r('app.media.ic_pin'))
                  .width(12)
                  .height(12)
                  .fillColor(meshSkinById(this.vm.skinId).inkSecondary)
              }
              Text(this.vm.course)
                .fontSize(11.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(meshSkinById(this.vm.skinId).inkSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')

            Text(this.vm.title)
              .fontSize(19.5)
              .fontWeight(FontWeight.Bolder)
              .fontColor(meshSkinById(this.vm.skinId).inkPrimary)
              .letterSpacing(-0.35)
              .lineHeight(25)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            if (this.vm.noteText.length > 0) {
              Text(this.vm.noteText)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(meshSkinById(this.vm.skinId).inkSecondary)
                .lineHeight(17)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }

        Blank()
          .layoutWeight(1)

        // Bottom: Progress bar + due date & action hint (1:1 Android .card-bottom)
        Column({ space: 8 }) {
          if (this.vm.isHero) {
            Row({ space: 6 }) {
              ForEach([28, 46, 38, 64, 52, 74, Math.max(18, this.vm.rate)], (barH: number, idx: number) => {
                Column() {
                  Blank().layoutWeight(1)
                  Row()
                    .width('100%')
                    .height(`${Math.max(18, Math.min(100, barH))}%`)
                    .borderRadius(4)
                    .backgroundColor(meshSkinById(this.vm.skinId).inkPrimary)
                    .opacity(idx === 6 ? 0.88 : 0.22)
                }
                .layoutWeight(1)
                .height('100%')
              }, (_barH: number, idx: number) => `hbar-${idx}`)
            }
            .width('100%')
            .height(36)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(14)
            .backgroundColor('#70FFFFFF')
          } else {
            Stack({ alignContent: Alignment.Start }) {
              Row()
                .width('100%')
                .height(5)
                .borderRadius(Radius.pill)
                .backgroundColor('#1F0F172A')
              Row()
                .width(`${Math.max(0, Math.min(100, this.vm.progress))}%`)
                .height(5)
                .borderRadius(Radius.pill)
                .backgroundColor(meshSkinById(this.vm.skinId).inkPrimary)
                .opacity(0.78)
            }
            .width('100%')
            .height(5)
          }

          Row({ space: 6 }) {
            Text(this.vm.footerLeft)
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(meshSkinById(this.vm.skinId).inkSecondary)
              .fontFeature(TABULAR_NUMS)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Text(this.vm.footerRight)
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(meshSkinById(this.vm.skinId).inkSecondary)
              .opacity(0.84)
              .maxLines(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .padding({ left: 18, right: 18, top: 18, bottom: 16 })
    }
    .width(CARD_PORTRAIT_W)
    .height(CARD_PORTRAIT_H)
    .borderRadius(28)
    .clip(true)
    .linearGradient({
      angle: 150,
      colors: [
        [meshSkinById(this.vm.skinId).gradStart, 0.0],
        [meshSkinById(this.vm.skinId).gradMid, 0.48],
        [meshSkinById(this.vm.skinId).gradEnd, 1.0]
      ]
    })
    .border({ width: 1.2, color: '#B8FFFFFF' })
    .backdropBlur(24)
    .shadow(Elevation.cardHero())
    .renderGroup(true)
  }
}

/**
 * Zero-ReRender 120Hz 3D Perspective & Cosine-Bell Card Scroll Modifier (AttributeUpdater)
 * - C²-smooth cosine-bell easing eliminates the sharp V-kink at center (pos = 0), giving a calm magnetic lock
 * - Combines GPU-composited scale, opacity, parabolic vertical arc, subtle parallax, 3D Y+Z perspective turn & Z-order
 * - Runs directly on C++ RenderService during drag & spring settle: ZERO @State mutations, ZERO build() calls!
 */
class CardScrollModifier extends AttributeUpdater<StackAttribute> {
  private lastPos: number = 0;

  constructor(initialPos: number) {
    super();
    this.lastPos = initialPos;
  }

  private applyTo(target: StackAttribute, pos: number): void {
    const absRel: number = Math.abs(pos);
    // Exact Android deckView.js C² continuous cosine-bell focus curve
    const norm: number = Math.min(1.0, absRel / 1.65);
    const c: number = Math.cos(norm * Math.PI * 0.5);
    const focus: number = c * c;
    const clampedRel: number = Math.max(-1.4, Math.min(1.4, pos));

    const scaleVal: number = 0.875 + focus * 0.125;           // 1.000 -> 0.875 (1:1 Android)
    const opacityVal: number = absRel > 1.85
      ? Math.max(0, ((2.25 - absRel) / 0.40) * 0.70)
      : (0.70 + focus * 0.30);                                // 1.000 -> 0.700 (1:1 Android)
    const yArc: number = (1.0 - focus) * 16;                  // 0vp -> 16vp (1:1 Android)
    const rotAngle: number = -clampedRel * 11;                // ±11deg 3D Y + subtle Z fan (1:1 Android)
    const zVal: number = 50 - Math.round(absRel * 12);        // 1:1 Android Z-order

    target
      .scale({ x: scaleVal, y: scaleVal })
      .opacity(opacityVal)
      .translate({ x: 0, y: yArc })
      .rotate({
        x: 0,
        y: 1,
        z: -0.25,
        angle: rotAngle,
        centerX: '50%',
        centerY: '50%',
        perspective: 960
      })
      .zIndex(zVal);
  }

  initializeModifier(instance: StackAttribute): void {
    this.applyTo(instance, this.lastPos);
  }

  applyPosition(pos: number): void {
    this.lastPos = pos;
    const attr: StackAttribute | undefined = this.attribute;
    if (attr !== undefined) {
      this.applyTo(attr, pos);
    }
  }
}

/**
 * Zero-ReRender 120Hz Holographic Specular Glass Sheen Modifier (AttributeUpdater)
 * Sweeps a subtle diagonal reflection band across the card surface as you drag or flick —
 * mounted outside PortraitCardFace so the card's .renderGroup(true) GPU bitmap is NEVER repainted!
 */
class CardSheenModifier extends AttributeUpdater<RowAttribute> {
  private lastPos: number = 0;

  constructor(initialPos: number) {
    super();
    this.lastPos = initialPos;
  }

  private applyTo(target: RowAttribute, pos: number): void {
    const clamped: number = Math.max(-1.2, Math.min(1.2, pos));
    const vis: number = Math.max(0, 1.0 - Math.abs(clamped) * 1.15);
    const shiftX: number = -16 + clamped * 112;
    const alpha: number = 0.14 + vis * 0.44;
    target
      .translate({ x: shiftX, y: 0 })
      .opacity(alpha);
  }

  initializeModifier(instance: RowAttribute): void {
    this.applyTo(instance, this.lastPos);
  }

  applyPosition(pos: number): void {
    this.lastPos = pos;
    const attr: RowAttribute | undefined = this.attribute;
    if (attr !== undefined) {
      this.applyTo(attr, pos);
    }
  }
}

/**
 * Zero-ReRender 120Hz Directional Crossfade Modifier for Bottom Metric (AttributeUpdater)
 * Smoothly glides horizontally with thumb direction, dips slightly, scales 1.0 -> 0.975, and crossfades opacity.
 */
class MetricFadeModifier extends AttributeUpdater<ColumnAttribute> {
  private lastOpacity: number = 1.0;
  private lastX: number = 0;
  private lastY: number = 0;
  private lastScale: number = 1.0;

  initializeModifier(instance: ColumnAttribute): void {
    instance
      .opacity(this.lastOpacity)
      .translate({ x: this.lastX, y: this.lastY })
      .scale({ x: this.lastScale, y: this.lastScale });
  }

  applyCrossfade(opacity: number, x: number, y: number, scale: number): void {
    this.lastOpacity = opacity;
    this.lastX = x;
    this.lastY = y;
    this.lastScale = scale;
    const attr: ColumnAttribute | undefined = this.attribute;
    if (attr !== undefined) {
      attr
        .opacity(opacity)
        .translate({ x: x, y: y })
        .scale({ x: scale, y: scale });
    }
  }
}

/** Paired scroll + sheen updater handle for a single lazy card slot */
interface SlotScrollHandles {
  card: CardScrollModifier;
  sheen: CardSheenModifier;
}

/**
 * Isolated Per-Card Slot Component
 * - Continuous 1:1 finger-drag 3D perspective + holographic sheen via AttributeUpdater (0 @State mutations during drag!)
 * - Outer wrapper strictly isolates open/close morph parting & vertical swipe-up from scroll AttributeUpdater
 * - Vertical PanDirection.Up gesture ONLY active on centered non-hero card with distance: 24
 */
@Component
struct DeckCardSlot {
  @Prop vm: DeckCardVM;
  @Watch('syncSlotState') @Prop activeIndex: number = 0;
  @Watch('syncSlotState') @Prop hiddenCardId: string = '';
  @Watch('syncSlotState') @Prop chromeHidden: boolean = false;

  onRegisterHandles: (idx: number, handles: SlotScrollHandles) => void = (_idx: number, _h: SlotScrollHandles) => {
  };
  onUnregisterHandles: (idx: number, handles: SlotScrollHandles) => void = (_idx: number, _h: SlotScrollHandles) => {
  };
  onSelectCard: (idx: number) => void = (_idx: number) => {
  };
  onTapHero: () => void = () => {
  };
  onTapTaskCard: (taskId: string, cardIndex: number) => void = (_taskId: string, _idx: number) => {
  };
  onCompleteTask: (taskId: string) => void = (_taskId: string) => {
  };
  onSwipeCueChange: (visible: boolean, ready: boolean) => void = (_v: boolean, _r: boolean) => {
  };

  @State private isHiddenSlot: boolean = false;
  @State private partingX: number = 0;
  @State private isFadedOut: boolean = false;

  // Local vertical swipe-up state (isolated to this single card — zero sibling or parent re-renders!)
  @State private isDragging: boolean = false;
  @State private dragY: number = 0;
  @State private dragReady: boolean = false;
  @State private isCompleting: boolean = false;

  private scrollModifier: CardScrollModifier = new CardScrollModifier(0);
  private sheenModifier: CardSheenModifier = new CardSheenModifier(0);
  private slotHandles: SlotScrollHandles | undefined = undefined;
  private registeredIndex: number = -1;
  private vertPrevOffsetY: number = 0;
  private vertPrevTimeMs: number = 0;
  private vertInstantVy: number = 0;
  private lastCueVisible: boolean = false;
  private lastCueReady: boolean = false;
  private readonly completeThreshold: number = -108;
  private readonly softCeiling: number = -148;

  aboutToAppear(): void {
    const idx: number = this.vm.cardIndex;
    const initPos: number = idx === this.activeIndex ? 0 : (idx < this.activeIndex ? -1 : 1);
    this.scrollModifier = new CardScrollModifier(initPos);
    this.sheenModifier = new CardSheenModifier(initPos);
    this.slotHandles = { card: this.scrollModifier, sheen: this.sheenModifier };
    this.registeredIndex = idx;
    this.onRegisterHandles(idx, this.slotHandles);
    this.syncSlotState();
  }

  aboutToDisappear(): void {
    if (this.registeredIndex >= 0 && this.slotHandles !== undefined) {
      this.onUnregisterHandles(this.registeredIndex, this.slotHandles);
      this.registeredIndex = -1;
    }
  }

  private isCenter(): boolean {
    return this.vm.cardIndex === this.activeIndex;
  }

  private syncSlotState(): void {
    const idx: number = this.vm.cardIndex;
    const nextHidden: boolean = this.hiddenCardId.length > 0 && this.hiddenCardId === this.vm.taskId;
    const nextPartX: number = (!this.chromeHidden || nextHidden)
      ? 0
      : (idx < this.activeIndex ? -46 : (idx > this.activeIndex ? 46 : 0));
    const nextFaded: boolean = this.chromeHidden && !nextHidden;

    if (this.isHiddenSlot !== nextHidden) {
      this.isHiddenSlot = nextHidden;
    }
    if (this.partingX !== nextPartX) {
      this.partingX = nextPartX;
    }
    if (this.isFadedOut !== nextFaded) {
      this.isFadedOut = nextFaded;
    }
  }

  private emitCueIfChanged(visible: boolean, ready: boolean): void {
    if (visible !== this.lastCueVisible || ready !== this.lastCueReady) {
      this.lastCueVisible = visible;
      this.lastCueReady = ready;
      this.onSwipeCueChange(visible, ready);
    }
  }

  private swipeProgress(): number {
    if (this.dragY >= 0) {
      return 0;
    }
    return Math.min(1, Math.abs(this.dragY) / Math.abs(this.completeThreshold));
  }

  private verticalDragY(): number {
    if (this.isCompleting) {
      return -340;
    }
    return this.isDragging ? this.dragY : 0;
  }

  private verticalDragScale(): number {
    if (this.isCompleting) {
      return 0.88;
    }
    if (!this.isDragging) {
      return 1.0;
    }
    return this.dragReady ? 1.012 : Math.max(0.968, 1.0 - this.swipeProgress() * 0.032);
  }

  private outerOpacity(): number {
    if (this.isCompleting || this.isFadedOut) {
      return 0;
    }
    return this.isDragging ? Math.max(0.84, 1.0 - this.swipeProgress() * 0.14) : 1.0;
  }

  build() {
    Row() {
      // Outer wrapper: ONLY discrete morph parting & vertical swipe-up (zero conflict with AttributeUpdater!)
      Stack({ alignContent: Alignment.Center }) {
        // Middle wrapper: ONLY AttributeUpdater continuous 120Hz 3D perspective, scale, opacity & arc!
        Stack({ alignContent: Alignment.Center }) {
          PortraitCardFace({ vm: this.vm })

          // Holographic specular glass sheen overlay: sweeps with finger drag WITHOUT invalidating PortraitCardFace!
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(104)
              .height(CARD_PORTRAIT_H + 80)
              .rotate({ angle: 22 })
              .linearGradient({
                angle: 90,
                colors: [
                  ['#00FFFFFF', 0.0],
                  ['#3DFFFFFF', 0.45],
                  ['#14FFFFFF', 0.68],
                  ['#00FFFFFF', 1.0]
                ]
              })
              .attributeModifier(this.sheenModifier)
          }
          .width(CARD_PORTRAIT_W)
          .height(CARD_PORTRAIT_H)
          .borderRadius(26)
          .clip(true)
          .hitTestBehavior(HitTestMode.None)

          if (this.dragReady) {
            Row()
              .width(CARD_PORTRAIT_W)
              .height(CARD_PORTRAIT_H)
              .borderRadius(26)
              .border({ width: 2.2, color: '#15803D' })
              .hitTestBehavior(HitTestMode.None)
          }
        }
        .width(CARD_PORTRAIT_W)
        .height(CARD_PORTRAIT_H)
        .attributeModifier(this.scrollModifier)
      }
      .width(CARD_PORTRAIT_W)
      .height(CARD_PORTRAIT_H)
      .translate({ x: this.partingX, y: this.verticalDragY() })
      .scale({ x: this.verticalDragScale(), y: this.verticalDragScale() })
      .opacity(this.outerOpacity())
      .animation(this.isDragging ? { duration: 0 } : { duration: 220, curve: easeOutCurve() })
      .visibility(this.isHiddenSlot ? Visibility.Hidden : Visibility.Visible)
      .onClick(() => {
        if (this.isDragging || this.isCompleting || this.chromeHidden) {
          return;
        }
        if (!this.isCenter()) {
          this.onSelectCard(this.vm.cardIndex);
          return;
        }
        if (this.vm.isHero) {
          this.onTapHero();
        } else {
          this.onTapTaskCard(this.vm.taskId, this.vm.cardIndex);
        }
      })
      .gesture(
        PanGesture({ direction: PanDirection.Up, distance: 24 })
          .onActionStart(() => {
            if (this.vm.isHero || this.chromeHidden || this.isCompleting || !this.isCenter()) {
              return;
            }
            this.isDragging = true;
            this.dragY = 0;
            this.dragReady = false;
            this.vertPrevOffsetY = 0;
            this.vertPrevTimeMs = Date.now();
            this.vertInstantVy = 0;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.isDragging) {
              return;
            }
            const now: number = Date.now();
            const dt: number = Math.max(4, now - this.vertPrevTimeMs);
            const sampleVy: number = (event.offsetY - this.vertPrevOffsetY) / dt;
            this.vertInstantVy = this.vertInstantVy * 0.4 + sampleVy * 0.6;
            this.vertPrevOffsetY = event.offsetY;
            this.vertPrevTimeMs = now;

            if (event.offsetY > 0) {
              this.dragY = rubberband(event.offsetY, 48, 0.22);
            } else if (event.offsetY < this.softCeiling) {
              this.dragY = this.softCeiling + rubberband(event.offsetY - this.softCeiling, 78, 0.26);
            } else {
              this.dragY = event.offsetY;
            }
            const readyNow: boolean = this.dragY <= this.completeThreshold;
            if (this.dragReady !== readyNow) {
              this.dragReady = readyNow;
              if (readyNow) {
                Haptics.confirm();
              } else {
                Haptics.tick();
              }
            }
            this.emitCueIfChanged(this.dragY < -14, readyNow);
          })
          .onActionEnd(() => {
            if (!this.isDragging) {
              return;
            }
            // Respect user cancel: if dragging back down (vy >= 0.35), never commit completion!
            const shouldComplete: boolean =
              (this.dragY <= this.completeThreshold && this.vertInstantVy < 0.35) ||
              (this.dragY <= -72 && this.vertInstantVy < -0.82);
            this.emitCueIfChanged(false, false);
            this.dragReady = false;
            if (shouldComplete) {
              const targetId: string = this.vm.taskId;
              this.isDragging = false;
              this.getUIContext().animateTo({ duration: 200, curve: easeOutCurve() }, () => {
                this.isCompleting = true;
              });
              setTimeout(() => {
                this.onCompleteTask(targetId);
                this.dragY = 0;
                this.isCompleting = false;
              }, 200);
            } else {
              this.isDragging = false;
              this.getUIContext().animateTo({ curve: liquidSnapSpring() }, () => {
                this.dragY = 0;
              });
            }
          })
          .onActionCancel(() => {
            if (this.isDragging) {
              this.emitCueIfChanged(false, false);
              this.dragReady = false;
              this.isDragging = false;
              this.getUIContext().animateTo({ curve: liquidSnapSpring() }, () => {
                this.dragY = 0;
              });
            }
          })
      )
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }
}

/** Isolated Bottom Metric, Fluid Pill Indicator & Action CTA — directional crossfade via MetricFadeModifier */
@Component
struct DeckMetricFooter {
  @Prop cards: DeckCardVM[] = [];
  @Prop displayIndex: number = 0;
  @Prop chromeHidden: boolean = false;
  fadeModifier: MetricFadeModifier = new MetricFadeModifier();

  onSelectDot: (idx: number) => void = (_idx: number) => {
  };
  onTapHero: () => void = () => {
  };
  onOpenStats: () => void = () => {
  };
  onTapTaskCard: (taskId: string, cardIndex: number) => void = (_taskId: string, _idx: number) => {
  };

  @State private detailPillPressed: boolean = false;

  private safeIndex(): number {
    const maxIdx: number = Math.max(0, this.cards.length - 1);
    return Math.max(0, Math.min(maxIdx, this.displayIndex));
  }

  private progressThumbOffset(): number {
    const maxIdx: number = Math.max(1, this.cards.length - 1);
    return Math.round((this.safeIndex() / maxIdx) * 44);
  }

  build() {
    if (this.cards.length > 0) {
      Column() {
        Column({ space: 6 }) {
          Text(
            this.cards[this.safeIndex()].isHero
              ? this.cards[this.safeIndex()].course
              : `${this.cards[this.safeIndex()].course} · 轻点卡片展开详情`
          )
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.textMuted)
            .fontFeature(TABULAR_NUMS)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '82%' })

          Text(this.cards[this.safeIndex()].bigMetric)
            .fontSize(28)
            .fontWeight(FontWeight.Bolder)
            .fontColor(
              this.cards[this.safeIndex()].bigMetricTone === 2
                ? Palette.danger
                : (this.cards[this.safeIndex()].bigMetricTone === 1 ? Palette.orange : Palette.textPrimary)
            )
            .fontFeature(TABULAR_NUMS)
            .letterSpacing(-0.5)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .attributeModifier(this.fadeModifier)

        // Fluid expanding capsule indicator cleanly below metric (1:1 Android .deck-readout order!)
        if (this.cards.length > 1) {
          if (this.cards.length <= 9) {
            Row({ space: 6 }) {
              ForEach(this.cards, (item: DeckCardVM) => {
                Row()
                  .width(item.cardIndex === this.safeIndex() ? 18 : 5.5)
                  .height(5.5)
                  .borderRadius(3)
                  .backgroundColor(item.cardIndex === this.safeIndex() ? Palette.inkBtnBg : Palette.borderStrong)
                  .opacity(item.cardIndex === this.safeIndex() ? 0.92 : 0.55)
                  .animation({ duration: 240, curve: easeOutCurve() })
                  .onClick(() => {
                    this.onSelectDot(item.cardIndex);
                  })
              }, (item: DeckCardVM) => `dot-${item.cardIndex}`)
            }
            .height(14)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .margin({ top: 12 })
          } else {
            Stack({ alignContent: Alignment.Start }) {
              Row()
                .width(66)
                .height(4.5)
                .borderRadius(3)
                .backgroundColor(Palette.border)
              Row()
                .width(22)
                .height(4.5)
                .borderRadius(3)
                .backgroundColor(Palette.inkBtnBg)
                .translate({ x: this.progressThumbOffset() })
                .animation({ duration: 240, curve: easeOutCurve() })
            }
            .width(66)
            .height(14)
            .margin({ top: 12 })
          }
        }
      }
      .width('100%')
      .margin({ top: 26 })
      .opacity(this.chromeHidden ? 0 : 1)
      .translate({ y: this.chromeHidden ? 18 : 0 })
      .animation({ duration: 220, curve: easeOutCurve() })
    }
  }
}

/**
 * Isolated Locked-120fps Flagship Iridescent 3D Swiper Deck (v6.0)
 * - C²-smooth 3D perspective + cosine-bell focus + sweeping glass sheen via AttributeUpdater (0 @State per frame!)
 * - Soft dynamic ambient backdrop bloom smoothly echoing each card's iridescent skin
 * - Directional Apple-style crossfade on bottom metric + fluid expanding capsule indicator
 * - LazyForEach + cachedCount(2, true) pre-rendered GPU layers + velocity-preserving interpolatingSpring(0,1,260,29)
 */
@Component
struct ContinuousCardSwiper {
  @Watch('onCardsUpdated') @Prop cards: DeckCardVM[] = [];
  @Prop stageWidth: number = 360;
  @Prop hiddenCardId: string = '';
  @Prop chromeHidden: boolean = false;
  @Watch('onJumpIndex') @Prop jumpTargetIndex: number = -1;
  @Watch('onJumpIndex') @Prop jumpSignal: number = 0;
  controller: SwiperController = new SwiperController();

  onTapHero: () => void = () => {
  };
  onOpenStats: () => void = () => {
  };
  onTapTaskCard: (taskId: string, cardIndex: number) => void = (_taskId: string, _idx: number) => {
  };
  onCompleteTask: (taskId: string) => void = (_taskId: string) => {
  };
  onQuickAdd: () => void = () => {
  };

  @State private activeIndex: number = 0;
  @State private displayIndex: number = 0;
  @State private addBtnPressed: boolean = false;
  @State private swipeCueVisible: boolean = false;
  @State private swipeCueReady: boolean = false;

  private dataSource: CardDeckDataSource = new CardDeckDataSource();
  private slotHandlesMap: Map<number, SlotScrollHandles> = new Map<number, SlotScrollHandles>();
  private metricModifier: MetricFadeModifier = new MetricFadeModifier();

  aboutToAppear(): void {
    this.dataSource.setItems(this.cards);
  }

  private settleVisualPositions(centerIdx: number): void {
    this.metricModifier.applyCrossfade(1.0, 0, 0, 1.0);
    this.slotHandlesMap.forEach((handles: SlotScrollHandles, idx: number) => {
      const pos: number = idx === centerIdx ? 0 : (idx < centerIdx ? -1 : 1);
      handles.card.applyPosition(pos);
      handles.sheen.applyPosition(pos);
    });
  }

  private ambientGlowColor(): string {
    if (this.cards.length === 0) {
      return MESH_SKINS[0].gradEnd;
    }
    const idx: number = Math.max(0, Math.min(this.cards.length - 1, this.displayIndex));
    return meshSkinById(this.cards[idx].skinId).gradEnd;
  }

  private onCardsUpdated(): void {
    this.dataSource.setItems(this.cards);
    const maxIdx: number = Math.max(0, this.cards.length - 1);
    if (this.activeIndex > maxIdx) {
      this.activeIndex = maxIdx;
      this.displayIndex = maxIdx;
      this.controller.changeIndex(maxIdx, false);
      this.settleVisualPositions(maxIdx);
    }
  }

  private onJumpIndex(): void {
    if (this.jumpTargetIndex >= 0 && this.jumpTargetIndex < this.cards.length) {
      this.activeIndex = this.jumpTargetIndex;
      this.displayIndex = this.jumpTargetIndex;
      this.controller.changeIndex(this.jumpTargetIndex, false);
      this.settleVisualPositions(this.jumpTargetIndex);
    }
  }

  private sideMargin(): number {
    return Math.max(46, Math.round((this.stageWidth - CARD_PORTRAIT_W) / 2));
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // Soft Ambient Studio Halo breathing subtly with the active card's iridescent skin (1:1 Android aura!)
      Row()
        .width(420)
        .height(320)
        .borderRadius(210)
        .radialGradient({
          center: ['50%', '50%'],
          radius: '50%',
          colors: [
            [this.ambientGlowColor(), 0.0],
            ['#00FFFFFF', 1.0]
          ]
        })
        .opacity(this.chromeHidden ? 0.0 : 0.34)
        .margin({ top: CAROUSEL_TOP_Y + 12 })
        .animation({ duration: 420, curve: easeOutCurve() })
        .hitTestBehavior(HitTestMode.None)

      Column() {
        // Minimalist breathing air above the 3D deck (Quick Add is in the floating bottom Liquid Glass Dock)
        Row()
          .width('100%')
          .height(CAROUSEL_TOP_Y)

        // Pure Native 120fps LazyForEach Swiper with 3D Perspective + Sweeping Glass Sheen
        Stack({ alignContent: Alignment.Top }) {
          if (this.swipeCueVisible) {
            Row({ space: 6 }) {
              Image($r('app.media.ic_check'))
                .width(13)
                .height(13)
                .fillColor(this.swipeCueReady ? '#FFFFFF' : Palette.teal)
                .scale({ x: this.swipeCueReady ? 1.18 : 1.0, y: this.swipeCueReady ? 1.18 : 1.0 })
                .animation(iconAnim())
              Text(this.swipeCueReady ? '松手完成任务' : '继续上滑完成')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.swipeCueReady ? '#FFFFFF' : Palette.textPrimary)
            }
            .padding({ left: 15, right: 15, top: 7, bottom: 7 })
            .backgroundColor(this.swipeCueReady ? '#15803D' : Palette.surface)
            .borderRadius(Radius.pill)
            .border({ width: 0.8, color: this.swipeCueReady ? '#15803D' : Palette.cardHairline })
            .shadow(Elevation.pill())
            .scale({ x: this.swipeCueReady ? 1.06 : 1.0, y: this.swipeCueReady ? 1.06 : 1.0 })
            .animation(iconAnim())
            .margin({ top: -12 })
            .zIndex(12)
            .hitTestBehavior(HitTestMode.None)
            .transition(liquidPopTransition())
          }

          Swiper(this.controller) {
            LazyForEach(this.dataSource, (vm: DeckCardVM) => {
              DeckCardSlot({
                vm: vm,
                activeIndex: this.activeIndex,
                hiddenCardId: this.hiddenCardId,
                chromeHidden: this.chromeHidden,
                onRegisterHandles: (idx: number, handles: SlotScrollHandles) => {
                  this.slotHandlesMap.set(idx, handles);
                },
                onUnregisterHandles: (idx: number, handles: SlotScrollHandles) => {
                  if (this.slotHandlesMap.get(idx) === handles) {
                    this.slotHandlesMap.delete(idx);
                  }
                },
                onSelectCard: (idx: number) => {
                  this.controller.changeIndex(idx, true);
                },
                onTapHero: () => {
                  this.onTapHero();
                },
                onTapTaskCard: (taskId: string, cardIndex: number) => {
                  this.onTapTaskCard(taskId, cardIndex);
                },
                onCompleteTask: (taskId: string) => {
                  this.onCompleteTask(taskId);
                },
                onSwipeCueChange: (visible: boolean, ready: boolean) => {
                  this.swipeCueVisible = visible;
                  this.swipeCueReady = ready;
                }
              })
            }, (vm: DeckCardVM) => vm.key)
          }
          .cachedCount(2, true)
          .loop(false)
          .indicator(false)
          .prevMargin(this.sideMargin())
          .nextMargin(this.sideMargin())
          .itemSpace(9)
          .effectMode(EdgeEffect.Spring)
          .curve(curves.springMotion(0.29, 0.89))
          .width('100%')
          .height(CARD_PORTRAIT_H)
          .clip(false)
          .onContentDidScroll((selectedIndex: number, index: number, position: number, _mainAxisLength: number) => {
            // 1. Direct C++ 3D perspective + glass sheen update on visible cards (0 @State, 0 repaint!)
            const handles: SlotScrollHandles | undefined = this.slotHandlesMap.get(index);
            if (handles !== undefined) {
              handles.card.applyPosition(position);
              handles.sheen.applyPosition(position);
            }
            // 2. Directional Apple-style crossfade on bottom metric, swapping text at 50% invisible trough
            if (index === selectedIndex) {
              const scrollPos: number = selectedIndex - position;
              const maxIdx: number = Math.max(0, this.cards.length - 1);
              const nearest: number = Math.max(0, Math.min(maxIdx, Math.round(scrollPos)));
              const signedDelta: number = scrollPos - nearest;
              const frac: number = Math.min(0.5, Math.abs(signedDelta));
              const fadeOpacity: number = Math.max(0.04, 1.0 - frac * 1.92);
              const fadeX: number = -signedDelta * 26;
              const fadeY: number = frac * 10;
              const fadeScale: number = 1.0 - frac * 0.05;
              this.metricModifier.applyCrossfade(fadeOpacity, fadeX, fadeY, fadeScale);
              if (this.displayIndex !== nearest) {
                this.displayIndex = nearest;
                Haptics.tick();
              }
            }
          })
          .onAnimationStart((_index: number, targetIndex: number) => {
            if (this.activeIndex !== targetIndex) {
              this.activeIndex = targetIndex;
            }
          })
          .onAnimationEnd((index: number) => {
            if (this.activeIndex !== index) {
              this.activeIndex = index;
            }
            if (this.displayIndex !== index) {
              this.displayIndex = index;
            }
            this.settleVisualPositions(index);
          })
        }
        .width('100%')
        .height(CARD_PORTRAIT_H)
        .clip(false)
        .zIndex(3)

        // Isolated Bottom Metric, Expanding Capsule Dots & Directional Crossfade
        DeckMetricFooter({
          cards: this.cards,
          displayIndex: this.displayIndex,
          chromeHidden: this.chromeHidden,
          fadeModifier: this.metricModifier,
          onSelectDot: (idx: number) => {
            this.controller.changeIndex(idx, true);
          },
          onTapHero: () => {
            this.onTapHero();
          },
          onOpenStats: () => {
            this.onOpenStats();
          },
          onTapTaskCard: (taskId: string, cardIndex: number) => {
            this.onTapTaskCard(taskId, cardIndex);
          }
        })

        Blank()
          .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ bottom: 90 })
    }
    .width('100%')
    .height('100%')
    .enabled(!this.chromeHidden)
  }
}

/**
 * Frame-Accurate Morphing Iridescent Card Deck & Detail Stage (v5.3 Zero-Stutter Edition)
 * - 120fps isolated ContinuousCardSwiper (ZERO parent re-renders during swipe, ZERO onChange mid-swipe snap!)
 * - Seamless 90-degree single-card morph: instant 0ms hide on source slot (ZERO double-ghost!),
 *   immediate overlapping text/controls reveal (ZERO blank mid-flight frame!),
 *   parallel return choreography (ZERO blank frame on close!),
 *   exact mathematical orb parity between rotated Hero Card & settled Landscape Card!
 * - 100% HarmonyOS NEXT API 24 compatible
 */
@Component
export struct WalletCarouselView {
  @Watch('rebuildCardVMs') @Prop deckTasks: TaskItem[] = [];
  @Watch('rebuildCardVMs') @Prop stats: TaskStats = {
    total: 0,
    todo: 0,
    done: 0,
    overdue: 0,
    soon: 0,
    today: 0,
    rate: 0,
    progress: 0,
  };
  @Watch('rebuildCardVMs') @Prop chaoxingStatus: string = '未连接';
  @Prop chaoxingBusy: boolean = false;
  @Watch('rebuildCardVMs') @Prop nowMs: number = Date.now();
  @Prop notificationEnabled: boolean = false;
  @Prop calendarBusy: boolean = false;
  @Watch('onActiveFilterChanged') @Prop activeFilterKey: string = 'all';
  @Watch('onCollapseSignal') @Prop collapseSignal: number = 0;

  onOpenPassDetail: (task: TaskItem) => void = (_task: TaskItem) => {
  };
  onCompleteTask: (id: string) => void = (_id: string) => {
  };
  onTogglePin: (id: string) => void = (_id: string) => {
  };
  onUpdateProgress: (id: string, progress: number) => void = (_id: string, _progress: number) => {
  };
  onDeferTask: (id: string) => void = (_id: string) => {
  };
  onCalendarTask: (task: TaskItem) => void = (_task: TaskItem) => {
  };
  onOpenExternal: (task: TaskItem) => void = (_task: TaskItem) => {
  };
  onEditTask: (task: TaskItem) => void = (_task: TaskItem) => {
  };
  onDeleteTask: (id: string) => void = (_id: string) => {
  };
  onStartFocus: (task?: TaskItem) => void = (_task?: TaskItem) => {
  };
  onQuickAdd: () => void = () => {
  };
  onSyncChaoxing: () => void = () => {
  };
  onOpenSettings: () => void = () => {
  };
  onOpenAllPasses: () => void = () => {
  };
  onOpenStats: () => void = () => {
  };
  onEnableNotifications: () => void = () => {
  };
  onExpandedChange: (expanded: boolean) => void = (_expanded: boolean) => {
  };

  @State private cardVMs: DeckCardVM[] = [];
  @State private stageWidth: number = 360;
  @State private jumpTargetIndex: number = -1;
  @State private jumpSignal: number = 0;

  // True 90-degree Hero Morph State Machine: 'idle' | 'opening' | 'open' | 'closing'
  @State private morphPhase: string = 'idle';
  @State private expandedTaskId: string = '';
  @State private morphAngle: number = 0;
  @State private morphY: number = 0;
  @State private morphScaleX: number = 1.0;
  @State private morphScaleY: number = 1.0;
  @State private morphPortraitAlpha: number = 1;
  @State private morphPortraitScale: number = 1.0;
  @State private morphHeroOpacity: number = 1;
  @State private morphLandscapeAlpha: number = 0;
  @State private morphLandscapeY: number = 0;
  @State private morphLandscapeScale: number = 0.95;
  @State private detailBackdropOpacity: number = 0;
  @State private detailTier1Opacity: number = 0;
  @State private detailTier1Y: number = 20;
  @State private detailTier2Opacity: number = 0;
  @State private detailTier2Y: number = 20;
  @State private detailTier3Opacity: number = 0;
  @State private detailTier3Y: number = 20;
  @State private confirmDetailDelete: boolean = false;

  // Interactive 1:1 Swipe-Down-to-Return on Expanded Card Detail
  @State private detailPullY: number = 0;
  @State private detailPulling: boolean = false;
  private detailPullStartedAtTop: boolean = false;
  private detailPullPrevY: number = 0;
  private detailPullPrevMs: number = 0;
  private detailPullVy: number = 0;
  private readonly detailDismissThreshold: number = 76;

  // Live Color Customizer & Centered Card Info Modal
  @State private showCustomizer: boolean = false;
  @State private customSkins: Record<string, number> = {};
  @State private showCardInfoModal: boolean = false;
  @State private confirmModalDelete: boolean = false;
  @State private pressedActionIdx: number = -1;
  @State private customBtnPressed: boolean = false;
  @State private pressedSwatchId: number = -1;
  @State private pressedProgressStop: number = -1;
  @State private pressedRowKey: string = '';
  @State private cardSwatchScale: number = 1.0;
  @State private sparkSpinAngle: number = 0;

  private swiperController: SwiperController = new SwiperController();
  private detailScroller: Scroller = new Scroller();
  private morphTimer: number = -1;
  private contentFadeTimer: number = -1;
  private tier2Timer: number = -1;
  private tier3Timer: number = -1;
  private lastCardSignature: string = '';

  aboutToAppear(): void {
    this.rebuildCardVMs();
  }

  aboutToDisappear(): void {
    this.clearTimers();
  }

  private clearTimers(): void {
    if (this.morphTimer >= 0) {
      clearTimeout(this.morphTimer);
      this.morphTimer = -1;
    }
    if (this.contentFadeTimer >= 0) {
      clearTimeout(this.contentFadeTimer);
      this.contentFadeTimer = -1;
    }
    if (this.tier2Timer >= 0) {
      clearTimeout(this.tier2Timer);
      this.tier2Timer = -1;
    }
    if (this.tier3Timer >= 0) {
      clearTimeout(this.tier3Timer);
      this.tier3Timer = -1;
    }
  }

  private onActiveFilterChanged(): void {
    this.rebuildCardVMs();
    this.jumpTargetIndex = 0;
    this.jumpSignal += 1;
  }

  private activeFilterLabel(): string {
    if (this.activeFilterKey === 'today') {
      return '今日到期';
    }
    if (this.activeFilterKey === 'soon') {
      return '即将截止';
    }
    if (this.activeFilterKey === 'exam') {
      return '考试日程';
    }
    if (this.activeFilterKey === 'overdue') {
      return '已逾期';
    }
    if (this.activeFilterKey === 'pinned') {
      return '已置顶';
    }
    return '';
  }

  private activeFilterSkinId(): number {
    if (this.activeFilterKey === 'overdue') {
      return 3;
    }
    if (this.activeFilterKey === 'exam') {
      return 4;
    }
    if (this.activeFilterKey === 'pinned') {
      return 2;
    }
    if (this.activeFilterKey === 'today' || this.activeFilterKey === 'soon') {
      return 0;
    }
    return this.stats.todo === 0 ? 2 : 0;
  }

  private rebuildCardVMs(): void {
    const out: DeckCardVM[] = [];
    const filterLabel: string = this.activeFilterLabel();
    const isFiltered: boolean = filterLabel.length > 0;
    const heroSaved: number | undefined = this.customSkins['hero'];
    const heroSkinId: number = isFiltered
      ? this.activeFilterSkinId()
      : (heroSaved !== undefined ? heroSaved : (this.stats.todo === 0 ? 2 : 0));
    const heroBig: string = isFiltered
      ? (this.deckTasks.length > 0 ? `${this.deckTasks.length} 张卡片` : '当前无卡片')
      : (this.stats.overdue > 0
        ? `${this.stats.overdue} 项逾期`
        : (this.stats.today > 0 ? `今日 ${this.stats.today} 项` : (this.stats.todo > 0 ? `${this.stats.todo} 项待办` : '全部清零')));
    out.push({
      key: `hero-0-${this.activeFilterKey}-${this.deckTasks.length}-${this.stats.todo}-${this.stats.overdue}-${this.stats.done}-${heroSkinId}`,
      cardIndex: 0,
      isHero: true,
      taskId: 'hero',
      kindLabel: isFiltered ? `状态 · ${filterLabel}` : '学习总览',
      pillText: isFiltered ? `${filterLabel} · ${this.deckTasks.length} 项` : (this.chaoxingStatus === '已连接' ? '学习总览 · 已连学习通' : '学习总览'),
      badgeText: isFiltered ? `${this.deckTasks.length} 项` : (this.chaoxingStatus === '已连接' ? '学习通' : '本机'),
      badgeUrgent: this.activeFilterKey === 'overdue' && this.deckTasks.length > 0,
      pinned: this.activeFilterKey === 'pinned',
      title: isFiltered
        ? (this.deckTasks.length > 0 ? `${filterLabel} · 共 ${this.deckTasks.length} 张卡片` : `暂无${filterLabel}卡片`)
        : (this.stats.overdue > 0 ? `${this.stats.overdue} 项已逾期 · 优先清理` : (this.stats.todo === 0 ? '全部清空 · 状态极佳' : `今日到期 ${this.stats.today} · 48h 临近 ${this.stats.soon}`)),
      course: isFiltered
        ? `筛选中 · 共 ${this.deckTasks.length} 张匹配卡片`
        : `总完成率 ${this.stats.rate}% · 综合进度 ${this.stats.progress}%`,
      noteText: '',
      footerLeft: `已完成 ${this.stats.done}/${this.stats.total}`,
      footerRight: '轻点看 7 日趋势 ›',
      bigMetric: heroBig,
      bigMetricTone: this.stats.overdue > 0 ? 2 : 0,
      heroTodo: isFiltered ? this.deckTasks.length : this.stats.todo,
      heroDone: this.stats.done,
      heroTotal: this.stats.total,
      progress: this.stats.rate,
      rate: this.stats.rate,
      skinId: heroSkinId,
    });

    for (let i: number = 0; i < this.deckTasks.length; i++) {
      const task: TaskItem = this.deckTasks[i];
      const cardIdx: number = i + 1;
      const tone: number = dueTone(task, this.nowMs);
      const saved: number | undefined = this.customSkins[task.id];
      const skinId: number = saved !== undefined ? saved : this.defaultSkinId(task, cardIdx, tone);
      const cd: string = taskCountdownText(task, this.nowMs);
      const bigMetric: string = cd.length > 0
        ? cd
        : (task.dueAt.length > 0 ? this.timeLabel(task.dueAt) : (isTaskDone(task) ? '已完成' : `进度 ${task.progress}%`));
      const badgeText: string = tone === 2 ? '已逾期' : (task.sourceStatus === '待核对' ? '待核对' : '');
      const score: string = taskScoreText(task);
      const rightTag: string = score.length > 0
        ? score
        : (tone === 2 ? '已逾期' : (task.source === 'chaoxing' && task.sourceStatus.length > 0 ? task.sourceStatus : `${task.progress}%`));
      const fact: string = taskFactText(task);
      const notePreview: string = fact.length > 0 ? fact : task.note;
      out.push({
        key: `t-${cardIdx}-${task.id}-${task.updatedAt}-${task.pinned === true ? 1 : 0}-${skinId}`,
        cardIndex: cardIdx,
        isHero: false,
        taskId: task.id,
        kindLabel: this.kindLabel(task),
        pillText: `${this.kindLabel(task)} · ${rightTag}`,
        badgeText: badgeText,
        badgeUrgent: tone === 2,
        pinned: isTaskPinned(task),
        title: task.title,
        course: this.courseDisplay(task),
        noteText: notePreview,
        footerLeft: task.dueAt.length > 0 ? this.timeLabel(task.dueAt) : (task.startAt.length > 0 ? this.timeLabel(task.startAt) : '无截止时间'),
        footerRight: '轻点详情 · ↑完成',
        bigMetric: bigMetric,
        bigMetricTone: tone,
        heroTodo: 0,
        heroDone: 0,
        heroTotal: 0,
        progress: task.progress,
        rate: task.progress,
        skinId: skinId,
      });
    }

    // Structural guard: avoid reloading LazyForEach when 30s clock ticks haven't changed any visible card
    let sig: string = '';
    for (const item of out) {
      sig += `${item.key}|${item.bigMetric}|${item.badgeText};`;
    }
    if (sig !== this.lastCardSignature) {
      this.lastCardSignature = sig;
      this.cardVMs = out;
    }
    if (this.morphPhase !== 'idle' && this.expandedTask() === undefined) {
      this.collapseExpandedDetail();
    }
  }

  private defaultSkinId(task: TaskItem, cardIndex: number, tone: number): number {
    if (tone === 2) {
      return cardIndex % 2 === 0 ? 3 : 0;
    }
    if (task.type === '考试' || task.sourceKind === 'exam') {
      return cardIndex % 2 === 0 ? 4 : 1;
    }
    if (task.type === '章节学习') {
      return 2;
    }
    return cardIndex % MESH_SKINS.length;
  }

  private skinById(id: number): MeshSkin {
    if (id >= 0 && id < MESH_SKINS.length) {
      return MESH_SKINS[id];
    }
    return MESH_SKINS[0];
  }

  private skinForTask(task: TaskItem): MeshSkin {
    const saved: number | undefined = this.customSkins[task.id];
    if (saved !== undefined && saved >= 0 && saved < MESH_SKINS.length) {
      return MESH_SKINS[saved];
    }
    const idx: number = this.deckTasks.indexOf(task);
    const cardIdx: number = idx >= 0 ? idx + 1 : 1;
    return this.skinById(this.defaultSkinId(task, cardIdx, dueTone(task, this.nowMs)));
  }

  private setTaskSkin(taskId: string, skinId: number): void {
    const next: Record<string, number> = {};
    const keys: string[] = Object.keys(this.customSkins);
    for (const k of keys) {
      next[k] = this.customSkins[k];
    }
    next[taskId] = skinId;
    this.cardSwatchScale = 0.972;
    this.getUIContext().animateTo({ curve: iconSpring() }, () => {
      this.customSkins = next;
      this.rebuildCardVMs();
      this.cardSwatchScale = 1.0;
      this.sparkSpinAngle += 90;
    });
  }

  private expandedTask(): TaskItem | undefined {
    for (const item of this.deckTasks) {
      if (item.id === this.expandedTaskId) {
        return item;
      }
    }
    return undefined;
  }

  private expandedVM(): DeckCardVM | undefined {
    for (const vm of this.cardVMs) {
      if (vm.taskId === this.expandedTaskId) {
        return vm;
      }
    }
    return undefined;
  }

  private onCollapseSignal(): void {
    if (this.showCardInfoModal) {
      this.showCardInfoModal = false;
      this.confirmModalDelete = false;
      return;
    }
    if (this.showCustomizer) {
      this.getUIContext().animateTo({ duration: 180, curve: easeOutCurve() }, () => {
        this.showCustomizer = false;
      });
      return;
    }
    if (this.morphPhase === 'open' || this.morphPhase === 'opening') {
      this.collapseExpandedDetail();
    }
  }

  /**
   * Seamless 90-degree Opening Morph (ZERO double-ghost, ZERO mid-flight blank card):
   * - Source card hides INSTANTLY (Visibility.Hidden) on Frame 0 while Hero Morph Card takes over at 0px error
   * - Card spins 0 -> -90deg & glides up to y=8vp while detail controls begin gliding in at 40ms
   * - Portrait text fades out (0..130ms) overlapping Landscape text fade-in (75..220ms) -> never blank!
   */
  private detailCardWidth(): number {
    return Math.min(352, Math.max(280, Math.round(this.stageWidth - 32)));
  }

  private detailCardHeight(): number {
    return Math.round(this.detailCardWidth() * 0.60);
  }

  private dynamicMorphDeltaY(): number {
    return (EXPANDED_TOP_Y + this.detailCardHeight() / 2) - (CAROUSEL_TOP_Y + CARD_PORTRAIT_H / 2);
  }

  private targetMorphScaleX(): number {
    return this.detailCardHeight() / CARD_PORTRAIT_W;
  }

  private targetMorphScaleY(): number {
    return this.detailCardWidth() / CARD_PORTRAIT_H;
  }

  private openExpandedDetail(taskId: string, _cardIndex: number): void {
    const wasClosingSame: boolean = this.morphPhase === 'closing' && this.expandedTaskId === taskId;
    this.clearTimers();
    this.expandedTaskId = taskId;
    this.showCustomizer = false;
    this.showCardInfoModal = false;
    this.confirmModalDelete = false;
    this.confirmDetailDelete = false;

    if (!wasClosingSame) {
      this.morphAngle = 0;
      this.morphY = 0;
      this.morphScaleX = 1.0;
      this.morphScaleY = 1.0;
      this.morphHeroOpacity = 1;
      this.morphPortraitAlpha = 1;
      this.morphPortraitScale = 1.0;
      this.morphLandscapeAlpha = 0;
      this.morphLandscapeY = 0;
      this.morphLandscapeScale = 0.95;
      this.detailBackdropOpacity = 0;
      this.detailTier1Opacity = 0;
      this.detailTier1Y = 20;
      this.detailTier2Opacity = 0;
      this.detailTier2Y = 20;
      this.detailTier3Opacity = 0;
      this.detailTier3Y = 20;
    }
    this.detailPullY = 0;
    this.detailPulling = false;
    this.detailPullStartedAtTop = false;
    this.morphPhase = 'opening';
    Haptics.light();
    this.onExpandedChange(true);

    setTimeout(() => {
      // 1. Exact Android 1:1 90-degree spring flight (response: 0.26, dampingRatio: 0.92)
      this.getUIContext().animateTo({ curve: curves.springMotion(0.26, 0.92) }, () => {
        this.morphAngle = -90;
        this.morphY = this.dynamicMorphDeltaY();
        this.morphScaleX = this.targetMorphScaleX();
        this.morphScaleY = this.targetMorphScaleY();
      });
      // 2. Backdrop rises cleanly (matches Android clamped / 0.45)
      this.getUIContext().animateTo({ duration: 150, curve: easeOutCurve() }, () => {
        this.detailBackdropOpacity = 1;
      });
      // 3. Android cross-dissolve: real upright landscape card fades in (0.95 -> 1.0) at +70ms while hero shell fades out at +105ms
      this.contentFadeTimer = setTimeout(() => {
        this.contentFadeTimer = -1;
        if (this.morphPhase !== 'opening') {
          return;
        }
        this.getUIContext().animateTo({ duration: 155, curve: easeOutCurve() }, () => {
          this.morphLandscapeAlpha = 1;
          this.morphLandscapeScale = 1.0;
          this.detailTier1Opacity = 1;
          this.detailTier1Y = 0;
          this.detailTier2Opacity = 1;
          this.detailTier2Y = 0;
          this.detailTier3Opacity = 1;
          this.detailTier3Y = 0;
        });
      }, 68);

      this.tier2Timer = setTimeout(() => {
        this.tier2Timer = -1;
        if (this.morphPhase !== 'opening') {
          return;
        }
        this.getUIContext().animateTo({ duration: 125, curve: easeOutCurve() }, () => {
          this.morphHeroOpacity = 0;
        });
      }, 105);

      this.morphTimer = setTimeout(() => {
        this.morphTimer = -1;
        if (this.morphPhase === 'opening') {
          this.morphPhase = 'open';
          this.morphHeroOpacity = 0;
          this.morphLandscapeAlpha = 1;
          this.morphLandscapeScale = 1.0;
        }
      }, 295);
    }, 16);
  }

  /**
   * 1:1 Android Symmetrical 90-Degree Reverse Cross-Dissolve:
   * - Real upright landscape card & controls fade out swiftly while pure portrait hero card fades back in & rotates -90 -> 0deg
   */
  private collapseExpandedDetail(startPullY: number = 0): void {
    const wasOpening: boolean = this.morphPhase === 'opening';
    this.clearTimers();
    this.showCustomizer = false;
    this.showCardInfoModal = false;
    this.confirmModalDelete = false;
    this.confirmDetailDelete = false;
    this.detailPullY = 0;
    this.detailPulling = false;
    this.detailPullStartedAtTop = false;
    this.onExpandedChange(false);

    try {
      this.detailScroller.scrollEdge(Edge.Top);
    } catch (_err) {
      // Ignore if scroller not attached
    }

    if (!wasOpening) {
      this.morphAngle = -90;
      this.morphY = this.dynamicMorphDeltaY() + startPullY;
      this.morphScaleX = this.targetMorphScaleX();
      this.morphScaleY = this.targetMorphScaleY();
      this.morphHeroOpacity = 0;
      this.morphPortraitAlpha = 1;
      this.morphPortraitScale = 1.0;
      this.morphLandscapeAlpha = 1;
      this.morphLandscapeScale = 1.0;
    }
    this.morphPhase = 'closing';
    Haptics.light();

    setTimeout(() => {
      // 1. Controls & settled landscape card dissolve out cleanly while hero card takes over
      this.getUIContext().animateTo({ duration: 110, curve: easeOutCurve() }, () => {
        this.morphLandscapeAlpha = 0;
        this.morphLandscapeScale = 0.95;
        this.morphHeroOpacity = 1;
        this.detailTier1Opacity = 0;
        this.detailTier1Y = 18;
        this.detailTier2Opacity = 0;
        this.detailTier2Y = 18;
        this.detailTier3Opacity = 0;
        this.detailTier3Y = 18;
      });
      // 2. Backdrop softens smoothly as side cards glide back in
      this.getUIContext().animateTo({ duration: 170, curve: easeOutCurve() }, () => {
        this.detailBackdropOpacity = 0;
      });
      // 3. Exact Android 1:1 return spring
      this.getUIContext().animateTo({ curve: curves.springMotion(0.26, 0.92) }, () => {
        this.morphAngle = 0;
        this.morphY = 0;
        this.morphScaleX = 1.0;
        this.morphScaleY = 1.0;
      });

      this.morphTimer = setTimeout(() => {
        this.morphTimer = -1;
        if (this.morphPhase === 'closing') {
          this.morphPhase = 'idle';
        }
      }, 280);
    }, 16);
  }

  private kindLabel(task: TaskItem): string {
    const key: string = taskKindKey(task);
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
    return task.type.length > 0 ? task.type : '其他';
  }

  private timeLabel(value: string): string {
    if (value.length === 0) {
      return '';
    }
    const ms: number = parseDueMs(value);
    return Number.isFinite(ms) ? formatDateTime(ms) : value;
  }

  private fullTimeLabel(value: string): string {
    if (value.length === 0) {
      return '未设置';
    }
    if (/^\d{4}-\d{2}-\d{2}$/.test(value)) {
      return value;
    }
    const ms: number = parseDueMs(value);
    return Number.isFinite(ms) ? formatFullDateTime(ms) : value;
  }

  private courseDisplay(task: TaskItem): string {
    if (task.course.length > 0 && task.course !== '消息') {
      return task.course;
    }
    return task.source === 'chaoxing' ? '学习通同步' : '本机任务';
  }

  private taskBigMetric(task: TaskItem): string {
    const cd: string = taskCountdownText(task, this.nowMs);
    if (cd.length > 0) {
      return cd;
    }
    if (task.dueAt.length > 0) {
      return this.timeLabel(task.dueAt);
    }
    return isTaskDone(task) ? '已完成' : `进度 ${task.progress}%`;
  }

  private canAddCalendar(task: TaskItem): boolean {
    return (task.type === '考试' || task.sourceKind === 'exam') &&
      (task.startAt.length > 0 || task.dueAt.length > 0);
  }

  private relatedTasks(current: TaskItem): TaskItem[] {
    const out: TaskItem[] = [];
    for (const item of this.deckTasks) {
      if (item.id !== current.id) {
        out.push(item);
      }
      if (out.length >= 4) {
        break;
      }
    }
    return out;
  }

  @Builder
  buildSparkHallmark(skin: MeshSkin, scaleFactor: number = 1.0) {
    Row() {
      Image($r('app.media.ic_spark'))
        .width(14 * scaleFactor)
        .height(14 * scaleFactor)
        .fillColor(skin.inkPrimary)
        .opacity(0.82)
        .rotate({ angle: this.sparkSpinAngle })
    }
    .width(28 * scaleFactor)
    .height(28 * scaleFactor)
    .borderRadius(14 * scaleFactor)
    .backgroundColor('#52FFFFFF')
    .border({ width: 0.8, color: '#70FFFFFF' })
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  buildLandscapeInnerContent(task: TaskItem, skin: MeshSkin) {
    Column() {
      Row({ space: 8 }) {
        Text(`${this.kindLabel(task)} · ${this.courseDisplay(task)}`)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(skin.inkPrimary)
          .backgroundColor('#78FFFFFF')
          .border({ width: 0.8, color: '#A6FFFFFF' })
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(Radius.pill)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '78%' })

        Blank()

        this.buildSparkHallmark(skin, 0.95)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Blank()
        .layoutWeight(1)

      Text(task.title)
        .fontSize(18.5)
        .fontWeight(FontWeight.Bolder)
        .fontColor(skin.inkPrimary)
        .letterSpacing(-0.25)
        .lineHeight(24)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Blank()
        .layoutWeight(1)

      Column({ space: 7 }) {
        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width('100%')
            .height(5)
            .borderRadius(Radius.pill)
            .backgroundColor('#1F0F172A')
          Row()
            .width(`${Math.max(0, Math.min(100, task.progress))}%`)
            .height(5)
            .borderRadius(Radius.pill)
            .backgroundColor(skin.inkPrimary)
            .opacity(0.78)
        }
        .width('100%')
        .height(5)

        Row() {
          Text(task.dueAt.length > 0 ? `截止 ${this.timeLabel(task.dueAt)}` : (task.startAt.length > 0 ? `开始 ${this.timeLabel(task.startAt)}` : '无截止时间'))
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(skin.inkSecondary)
            .fontFeature(TABULAR_NUMS)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Text(isTaskDone(task) ? '已完成 100%' : `${task.progress}%`)
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(skin.inkPrimary)
            .fontFeature(TABULAR_NUMS)
        }
        .width('100%')
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18, top: 16, bottom: 16 })
  }

  @Builder
  buildHeroMorphCard(task: TaskItem, vm: DeckCardVM, skin: MeshSkin) {
    Stack({ alignContent: Alignment.Center }) {
      Row()
        .width(248)
        .height(248)
        .borderRadius(124)
        .radialGradient({
          center: ['50%', '50%'],
          radius: '50%',
          colors: [
            [skin.orbA, 0.0],
            ['#00000000', 1.0]
          ]
        })
        .position({ x: '26%', y: '44%' })
      Row()
        .width(196)
        .height(196)
        .borderRadius(98)
        .radialGradient({
          center: ['50%', '50%'],
          radius: '50%',
          colors: [
            [skin.orbB, 0.0],
            ['#00000000', 1.0]
          ]
        })
        .position({ x: -52, y: -32 })

      Row()
        .width('100%')
        .height(28)
        .linearGradient({
          angle: 180,
          colors: [
            ['#48FFFFFF', 0.0],
            ['#00FFFFFF', 1.0]
          ]
        })
        .position({ x: 0, y: 0 })

      // Portrait text layer (1:1 identical to PortraitCardFace -> ZERO pop-in on handoff!)
      Column() {
        Row({ space: 8 }) {
          Text(vm.pillText)
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(vm.badgeUrgent ? '#B91C1C' : skin.inkPrimary)
            .backgroundColor(vm.badgeUrgent ? '#D9FEE2E2' : '#78FFFFFF')
            .border({ width: 0.8, color: vm.badgeUrgent ? '#80DC2626' : '#A6FFFFFF' })
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Radius.pill)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 150 })
          Blank()
          this.buildSparkHallmark(skin, 1.0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Blank().layoutWeight(1)

        Column({ space: 7 }) {
          Row({ space: 4 }) {
            if (vm.pinned) {
              Image($r('app.media.ic_pin'))
                .width(12)
                .height(12)
                .fillColor(skin.inkSecondary)
            }
            Text(vm.course)
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(skin.inkSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')

          Text(vm.title)
            .fontSize(19.5)
            .fontWeight(FontWeight.Bolder)
            .fontColor(skin.inkPrimary)
            .letterSpacing(-0.35)
            .lineHeight(25)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          if (vm.noteText.length > 0) {
            Text(vm.noteText)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(skin.inkSecondary)
              .lineHeight(17)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        Blank().layoutWeight(1)

        Column({ space: 8 }) {
          Stack({ alignContent: Alignment.Start }) {
            Row()
              .width('100%')
              .height(5)
              .borderRadius(Radius.pill)
              .backgroundColor('#1F0F172A')
            Row()
              .width(`${Math.max(0, Math.min(100, vm.progress))}%`)
              .height(5)
              .borderRadius(Radius.pill)
              .backgroundColor(skin.inkPrimary)
              .opacity(0.78)
          }
          .width('100%')

          Row() {
            Text(vm.footerLeft)
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(skin.inkSecondary)
              .fontFeature(TABULAR_NUMS)
              .maxLines(1)
              .layoutWeight(1)
            Text(vm.footerRight)
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(skin.inkSecondary)
              .opacity(0.84)
          }
          .width('100%')
        }
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .padding({ left: 18, right: 18, top: 18, bottom: 16 })
    }
    .width(CARD_PORTRAIT_W)
    .height(CARD_PORTRAIT_H)
    .borderRadius(26)
    .clip(true)
    .linearGradient({
      angle: 150,
      colors: [
        [skin.gradStart, 0.0],
        [skin.gradMid, 0.48],
        [skin.gradEnd, 1.0]
      ]
    })
    .border({ width: 1.2, color: '#B8FFFFFF' })
    .backdropBlur(24)
    .shadow(Elevation.cardHero())
    .margin({ top: CAROUSEL_TOP_Y })
    .translate({ y: this.morphY })
    .scale({ x: this.morphScaleX, y: this.morphScaleY })
    .rotate({ angle: this.morphAngle })
    .opacity(this.morphHeroOpacity)
    .renderGroup(true)
    .enabled(false)
  }

  /** Settled Landscape Card with responsive width (NEVER overflows narrow/standard screens!) */
  @Builder
  buildSettledLandscapeCard(task: TaskItem, skin: MeshSkin) {
    Stack({ alignContent: Alignment.Top }) {
      Row()
        .width(240)
        .height(240)
        .borderRadius(120)
        .radialGradient({
          center: ['50%', '50%'],
          radius: '50%',
          colors: [
            [skin.orbA, 0.0],
            ['#00000000', 1.0]
          ]
        })
        .position({ x: '44%', y: '10%' })
      Row()
        .width(210)
        .height(210)
        .borderRadius(105)
        .radialGradient({
          center: ['50%', '50%'],
          radius: '50%',
          colors: [
            [skin.orbB, 0.0],
            ['#00000000', 1.0]
          ]
        })
        .position({ x: -50, y: -42 })
      Row()
        .width('100%')
        .height(28)
        .linearGradient({
          angle: 180,
          colors: [
            ['#48FFFFFF', 0.0],
            ['#00FFFFFF', 1.0]
          ]
        })

      this.buildLandscapeInnerContent(task, skin)
    }
    .width(this.detailCardWidth())
    .height(this.detailCardHeight())
    .borderRadius(26)
    .clip(true)
    .linearGradient({
      angle: 150,
      colors: [
        [skin.gradStart, 0.0],
        [skin.gradMid, 0.48],
        [skin.gradEnd, 1.0]
      ]
    })
    .border({ width: 1.2, color: '#B8FFFFFF' })
    .backdropBlur(24)
    .shadow(Elevation.cardHero())
    .scale({ x: this.cardSwatchScale * this.morphLandscapeScale, y: this.cardSwatchScale * this.morphLandscapeScale })
    .opacity(this.morphPhase === 'open' ? 1 : this.morphLandscapeAlpha)
    .renderGroup(true)
  }

  @Builder
  buildCircleAction(index: number, icon: Resource, label: string, bg: ResourceColor, fg: ResourceColor, onTap: () => void) {
    Column({ space: 6 }) {
      Row() {
        Image(icon)
          .width(18)
          .height(18)
          .fillColor(fg)
          .rotate({ angle: this.pressedActionIdx === index ? (index === 1 ? -14 : (index === 2 ? 10 : -8)) : 0 })
          .scale({ x: this.pressedActionIdx === index ? 1.08 : 1.0, y: this.pressedActionIdx === index ? 1.08 : 1.0 })
          .animation(iconAnim())
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor(bg)
      .justifyContent(FlexAlign.Center)

      Text(label)
        .fontSize(11.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.textPrimary)
        .maxLines(1)
    }
    .layoutWeight(1)
    .padding({ top: 11, bottom: 11, left: 4, right: 4 })
    .borderRadius(18)
    .backgroundColor(Palette.surface)
    .border({ width: 0.9, color: Palette.glassBorder })
    .shadow(Elevation.card())
    .alignItems(HorizontalAlign.Center)
    .scale({ x: this.pressedActionIdx === index ? PressScale.button : 1.0, y: this.pressedActionIdx === index ? PressScale.button : 1.0 })
    .animation(pressAnim())
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressedActionIdx = index;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressedActionIdx = -1;
      }
    })
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  buildDetailListRow(icon: Resource, iconBg: ResourceColor, iconFg: ResourceColor, title: string, subtitle: string, rightText: string, onTap: () => void) {
    Row({ space: 12 }) {
      Row() {
        Image(icon)
          .width(17)
          .height(17)
          .fillColor(iconFg)
          .scale({ x: this.pressedRowKey === title ? 1.08 : 1.0, y: this.pressedRowKey === title ? 1.08 : 1.0 })
          .animation(iconAnim())
      }
      .width(38)
      .height(38)
      .borderRadius(19)
      .backgroundColor(iconBg)
      .justifyContent(FlexAlign.Center)

      Column({ space: 2 }) {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(subtitle)
          .fontSize(11.5)
          .fontColor(Palette.textMuted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(rightText)
        .fontSize(12.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.textPrimary)
        .fontFeature(TABULAR_NUMS)
        .maxLines(1)
        .translate({ x: this.pressedRowKey === title ? 3 : 0 })
        .animation(iconAnim())
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .scale({ x: this.pressedRowKey === title ? PressScale.row : 1.0, y: this.pressedRowKey === title ? PressScale.row : 1.0 })
    .animation(pressAnim())
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressedRowKey = title;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressedRowKey = '';
      }
    })
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  buildModalSpecRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(12.5)
        .fontColor(Palette.textMuted)
      Blank()
      Text(value)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.textPrimary)
        .fontFeature(TABULAR_NUMS)
        .textAlign(TextAlign.End)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: '64%' })
    }
    .width('100%')
    .padding({ top: 7, bottom: 7 })
  }

  @Builder
  buildCardInfoModal(task: TaskItem, skin: MeshSkin) {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 14 }) {
        Text('卡片信息')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.textPrimary)

        Stack({ alignContent: Alignment.BottomEnd }) {
          Row()
            .width(56)
            .height(56)
            .borderRadius(28)
            .backgroundColor(skin.orbA)
            .position({ x: 48, y: -10 })
          Row() {
            this.buildSparkHallmark(skin, 0.72)
          }
          .margin({ right: 8, bottom: 7 })
        }
        .width(108)
        .height(68)
        .borderRadius(12)
        .clip(true)
        .linearGradient({
          angle: 55,
          colors: [[skin.gradStart, 0.0], [skin.gradMid, 0.48], [skin.gradEnd, 1.0]]
        })
        .border({ width: 0.8, color: '#55FFFFFF' })
        .shadow(Elevation.pill())

        Scroll() {
          Column({ space: 2 }) {
            this.buildModalSpecRow('任务名称', task.title)
            Divider().color(Palette.border)
            this.buildModalSpecRow('所属课程', this.courseDisplay(task))
            Divider().color(Palette.border)
            this.buildModalSpecRow('任务类型', this.kindLabel(task))
            Divider().color(Palette.border)
            this.buildModalSpecRow('截止时间', this.fullTimeLabel(task.dueAt))
            if (task.startAt.length > 0) {
              Divider().color(Palette.border)
              this.buildModalSpecRow('开始时间', this.fullTimeLabel(task.startAt))
            }
            Divider().color(Palette.border)
            this.buildModalSpecRow('完成进度', `${task.progress}% · ${isTaskDone(task) ? '已完成' : '进行中'}`)
            if (task.sourceStatus.length > 0) {
              Divider().color(Palette.border)
              this.buildModalSpecRow('平台状态', task.sourceStatus)
            }
            if (taskScoreText(task).length > 0) {
              Divider().color(Palette.border)
              this.buildModalSpecRow('成绩', taskScoreText(task))
            }
            if (taskFactText(task).length > 0) {
              Divider().color(Palette.border)
              this.buildModalSpecRow('详细信息', taskFactText(task))
            }
            if (task.note.length > 0) {
              Divider().color(Palette.border)
              this.buildModalSpecRow('备注', task.note)
            }
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 270 })
        .scrollBar(BarState.Off)

        if (this.confirmModalDelete) {
          Row({ space: 10 }) {
            Button('取消')
              .fontSize(13)
              .fontColor(Palette.textSecondary)
              .backgroundColor(Palette.tonalSurface)
              .height(40)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.confirmModalDelete = false;
              })
            Button('确认删除')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .backgroundColor(Palette.danger)
              .height(40)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.showCardInfoModal = false;
                this.confirmModalDelete = false;
                this.collapseExpandedDetail();
                this.onDeleteTask(task.id);
              })
          }
          .width('100%')
          .transition(liquidPopTransition())
        } else {
          Row({ space: 8 }) {
            Button('编辑')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.inkBtnFg)
              .backgroundColor(Palette.inkBtnBg)
              .height(40)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.showCardInfoModal = false;
                this.onEditTask(task);
              })
            Button('删除')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.danger)
              .backgroundColor(Palette.dangerSoft)
              .height(40)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .onClick(() => {
                this.confirmModalDelete = true;
              })
          }
          .width('100%')
        }
      }
      .width('88%')
      .constraintSize({ maxWidth: 400 })
      .padding({ left: 22, right: 22, top: 20, bottom: 20 })
      .borderRadius(28)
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
      this.showCardInfoModal = false;
      this.confirmModalDelete = false;
    })
  }

  private detailPullProgress(): number {
    if (this.detailPullY <= 0) {
      return 0;
    }
    return Math.min(1, this.detailPullY / this.detailDismissThreshold);
  }

  private detailPullScale(): number {
    return 1.0 - this.detailPullProgress() * 0.05;
  }

  private isDetailScrolledToTop(): boolean {
    try {
      const off: OffsetResult = this.detailScroller.currentOffset();
      return off.yOffset <= 2;
    } catch (_err) {
      return true;
    }
  }

  @Builder
  buildExpandedDetailScroll(task: TaskItem) {
    Stack({ alignContent: Alignment.Top }) {
      // Clean full-screen backdrop so deck aura/cards never bleed behind detail scroll
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Palette.bg)
        .opacity(this.detailBackdropOpacity)
        .hitTestBehavior(HitTestMode.None)

      // Floating Swipe-Down Return Cue Pill (smoothly revealed as user pulls down from top)
      if (this.detailPullY > 14) {
        Row({ space: 6 }) {
          Image($r('app.media.ic_chevron_down'))
            .width(13)
            .height(13)
            .fillColor(this.detailPullY >= this.detailDismissThreshold ? Palette.inkBtnFg : Palette.textSecondary)
            .rotate({ angle: this.detailPullY >= this.detailDismissThreshold ? 180 : 0 })
            .animation(iconAnim())
          Text(this.detailPullY >= this.detailDismissThreshold ? '松手返回卡包' : '继续下滑返回')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.detailPullY >= this.detailDismissThreshold ? Palette.inkBtnFg : Palette.textPrimary)
        }
        .padding({ left: 14, right: 14, top: 6, bottom: 6 })
        .backgroundColor(this.detailPullY >= this.detailDismissThreshold ? Palette.inkBtnBg : Palette.surface)
        .borderRadius(Radius.pill)
        .border({ width: 0.8, color: this.detailPullY >= this.detailDismissThreshold ? Palette.inkBtnBg : Palette.cardHairline })
        .shadow(Elevation.pill())
        .opacity(Math.min(1, this.detailPullProgress() * 1.4))
        .margin({ top: 10 })
        .zIndex(10)
        .hitTestBehavior(HitTestMode.None)
      }

      Scroll(this.detailScroller) {
        Column({ space: 14 }) {
          // 1. Settled Landscape Card (1:1 Android #cd-landscape with top grabber)
          Stack({ alignContent: Alignment.Top }) {
            this.buildSettledLandscapeCard(task, this.skinForTask(task))
            Row()
              .width(34)
              .height(3.5)
              .borderRadius(2)
              .backgroundColor('#70FFFFFF')
              .margin({ top: 7 })
              .opacity(this.morphPhase === 'open' ? 0.88 : 0)
              .hitTestBehavior(HitTestMode.None)
          }

          // 2. 4-Tile Liquid Glass Quick Action Hub (1:1 Android order: 专注 25m / 卡片信息 / 写入日历 / 置顶)
          Row({ space: 8 }) {
            this.buildCircleAction(0, $r('app.media.ic_timer'), '专注 25m', Palette.tagHomeworkBg, Palette.tagHomeworkFg, () => {
              this.onStartFocus(task);
            })

            this.buildCircleAction(1, $r('app.media.ic_notebook'), '卡片信息', Palette.tonalSurface, Palette.textPrimary, () => {
              this.confirmModalDelete = false;
              this.showCardInfoModal = true;
            })

            this.buildCircleAction(
              2,
              $r('app.media.ic_calendar'),
              this.calendarBusy ? '写入中…' : '写入日历',
              Palette.orangeSoft,
              Palette.orange,
              () => {
                if (!this.calendarBusy) {
                  this.onCalendarTask(task);
                }
              }
            )

            this.buildCircleAction(
              3,
              $r('app.media.ic_pin'),
              isTaskPinned(task) ? '已置顶' : '置顶',
              isTaskPinned(task) ? Palette.accentSoft : Palette.tonalSurface,
              isTaskPinned(task) ? Palette.accent : Palette.textPrimary,
              () => {
                this.onTogglePin(task.id);
              }
            )
          }
          .width('100%')
          .opacity(this.detailTier1Opacity)
          .translate({ y: this.detailTier1Y })

          // 3. High-Priority Task Details & Source Metadata Card (Elevated to #1 content card)
          Column({ space: 4 }) {
            Row() {
              Text('任务详情与来源')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textPrimary)
              Blank()
              Text(this.taskBigMetric(task))
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.accent)
                .fontFeature(TABULAR_NUMS)
            }
            .width('100%')
            .padding({ bottom: 6 })

            if (task.source === 'chaoxing') {
              this.buildDetailListRow(
                $r('app.media.ic_sync'),
                Palette.accentSoft,
                Palette.accent,
                '在学习通官方页面打开',
                '直达课程作业或考试详情页',
                '前往 ›',
                () => {
                  this.onOpenExternal(task);
                }
              )
              Divider().color(Palette.border)
            }

            this.buildModalSpecRow('课程', this.courseDisplay(task))
            this.buildModalSpecRow('来源', task.source === 'chaoxing' ? '学习通只读同步' : '本机创建')
            if (task.dueAt.length > 0) {
              this.buildModalSpecRow('截止时间', this.fullTimeLabel(task.dueAt))
            }
            if (task.startAt.length > 0) {
              this.buildModalSpecRow('开始时间', this.fullTimeLabel(task.startAt))
            }
            if (task.sourceStatus.length > 0) {
              this.buildModalSpecRow('平台状态', task.sourceStatus)
            }
            if (taskScoreText(task).length > 0) {
              this.buildModalSpecRow('成绩', taskScoreText(task))
            }
            if (task.semester.length > 0) {
              this.buildModalSpecRow('学期', task.semester)
            }
            if (taskFactText(task).length > 0) {
              this.buildModalSpecRow('详细信息', taskFactText(task))
            }
            if (task.note.length > 0) {
              this.buildModalSpecRow('备注', task.note)
            }

            if (!isTaskDone(task)) {
              Divider().color(Palette.border)
              this.buildDetailListRow(
                $r('app.media.ic_clock'),
                Palette.tonalSurface,
                Palette.textPrimary,
                '截止时间延后 1 天',
                task.dueAt.length > 0 ? `当前 ${this.timeLabel(task.dueAt)}` : '设置并推迟一天',
                '+1天',
                () => {
                  this.onDeferTask(task.id);
                }
              )
            }
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 13, bottom: 13 })
          .borderRadius(20)
          .backgroundColor(Palette.surface)
          .border({ width: 0.9, color: Palette.glassBorder })
          .shadow(Elevation.card())
          .opacity(this.detailTier1Opacity)
          .translate({ y: this.detailTier1Y })

          // 4. Learning Progress Control Card with Slider + 5 Stops (1:1 Android)
          Column({ space: 10 }) {
            Row() {
              Text('学习推进进度')
                .fontSize(13.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textPrimary)
              Blank()
              Text(`${task.progress}%`)
                .fontSize(15)
                .fontWeight(FontWeight.Bolder)
                .fontColor(Palette.textPrimary)
                .fontFeature(TABULAR_NUMS)
            }
            .width('100%')

            Slider({
              value: task.progress,
              min: 0,
              max: 100,
              step: 5,
              style: SliderStyle.OutSet
            })
              .width('100%')
              .selectedColor(Palette.inkBtnBg)
              .trackColor(Palette.tonalSurface)
              .blockColor(Palette.surface)
              .onChange((val: number, mode: SliderChangeMode) => {
                if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                  this.onUpdateProgress(task.id, Math.round(val));
                }
              })

            Row({ space: 6 }) {
              ForEach(PROGRESS_STOPS, (stop: number) => {
                Text(`${stop}%`)
                  .fontSize(11.5)
                  .fontWeight(task.progress === stop ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(task.progress === stop ? Palette.inkBtnFg : Palette.textSecondary)
                  .backgroundColor(task.progress === stop ? Palette.inkBtnBg : Palette.tonalSurface)
                  .fontFeature(TABULAR_NUMS)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 7, bottom: 7 })
                  .borderRadius(Radius.pill)
                  .layoutWeight(1)
                  .scale({ x: this.pressedProgressStop === stop ? PressScale.button : 1.0, y: this.pressedProgressStop === stop ? PressScale.button : 1.0 })
                  .animation(stateAnim())
                  .onTouch((event: TouchEvent) => {
                    if (event.type === TouchType.Down) {
                      this.pressedProgressStop = stop;
                    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                      this.pressedProgressStop = -1;
                    }
                  })
                  .onClick(() => {
                    Haptics.tick();
                    this.onUpdateProgress(task.id, stop);
                  })
              }, (stop: number) => `exp-stop-${stop}`)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 13, bottom: 13 })
          .borderRadius(20)
          .backgroundColor(Palette.surface)
          .border({ width: 0.9, color: Palette.glassBorder })
          .shadow(Elevation.card())
          .opacity(this.detailTier2Opacity)
          .translate({ y: this.detailTier2Y })

          // 5. Live 6-Skin Iridescent Customizer Card (Cosmetic — placed below functional details)
          Column({ space: 10 }) {
            Row() {
              Text('虹彩皮肤自定义')
                .fontSize(13.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.textPrimary)
              Blank()
              Text(this.customSkins[task.id] !== undefined ? '恢复自动' : '当前自动')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.customSkins[task.id] !== undefined ? Palette.accent : Palette.textMuted)
                .backgroundColor(Palette.tonalSurface)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(Radius.pill)
                .onClick(() => {
                  if (this.customSkins[task.id] !== undefined) {
                    const next: Record<string, number> = {};
                    const keys: string[] = Object.keys(this.customSkins);
                    for (let i = 0; i < keys.length; i++) {
                      if (keys[i] !== task.id) {
                        next[keys[i]] = this.customSkins[keys[i]];
                      }
                    }
                    this.customSkins = next;
                  }
                })
            }
            .width('100%')

            Row() {
              ForEach(MESH_SKINS, (skin: MeshSkin) => {
                Column({ space: 4 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.skinForTask(task).id === skin.id) {
                      Row()
                        .width(38)
                        .height(38)
                        .borderRadius(19)
                        .border({ width: 2, color: Palette.textPrimary })
                    }
                    Row()
                      .width(30)
                      .height(30)
                      .borderRadius(15)
                      .linearGradient({
                        angle: 135,
                        colors: [[skin.gradStart, 0.0], [skin.gradEnd, 1.0]]
                      })
                      .border({ width: 0.8, color: Palette.cardHairline })
                  }
                  .width(38)
                  .height(38)
                  .scale({ x: this.pressedSwatchId === skin.id ? PressScale.icon : 1.0, y: this.pressedSwatchId === skin.id ? PressScale.icon : 1.0 })
                  .animation(iconAnim())

                  Text(skin.name)
                    .fontSize(10)
                    .fontWeight(this.skinForTask(task).id === skin.id ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.skinForTask(task).id === skin.id ? Palette.textPrimary : Palette.textMuted)
                    .maxLines(1)
                }
                .onTouch((event: TouchEvent) => {
                  if (event.type === TouchType.Down) {
                    this.pressedSwatchId = skin.id;
                  } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                    this.pressedSwatchId = -1;
                  }
                })
                .onClick(() => {
                  Haptics.tick();
                  this.setTaskSkin(task.id, skin.id);
                })
              }, (skin: MeshSkin) => `swatch-${skin.id}`)
            }
            .width('100%')
            .justifyContent(FlexAlign.SpaceBetween)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 13, bottom: 13 })
          .borderRadius(20)
          .backgroundColor(Palette.surface)
          .border({ width: 0.9, color: Palette.glassBorder })
          .shadow(Elevation.card())
          .opacity(this.detailTier3Opacity)
          .translate({ y: this.detailTier3Y })

          // 6. Sibling Task Switcher Horizontal Pill Strip (1:1 Android #cd-sibling-strip)
          if (this.relatedTasks(task).length > 0) {
            Column({ space: 10 }) {
              Row() {
                Text('同卡包快速切换')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Palette.textPrimary)
                Blank()
                Text(`${this.deckTasks.length} 张待办`)
                  .fontSize(11.5)
                  .fontColor(Palette.textMuted)
              }
              .width('100%')

              Scroll() {
                Row({ space: 8 }) {
                  ForEach(this.relatedTasks(task), (sibling: TaskItem) => {
                    Column({ space: 3 }) {
                      Text(sibling.title)
                        .fontSize(12.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Palette.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(this.courseDisplay(sibling))
                        .fontSize(10.5)
                        .fontColor(Palette.textMuted)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .width(148)
                    .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                    .borderRadius(14)
                    .backgroundColor(Palette.tonalSurface)
                    .border({ width: 0.8, color: Palette.border })
                    .onClick(() => {
                      this.confirmDetailDelete = false;
                      this.expandedTaskId = sibling.id;
                      const idx: number = this.deckTasks.indexOf(sibling);
                      if (idx >= 0) {
                        this.jumpTargetIndex = idx + 1;
                        this.jumpSignal += 1;
                      }
                    })
                  }, (sibling: TaskItem) => `sib-pill-${sibling.id}-${sibling.updatedAt}`)
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 13, bottom: 13 })
            .borderRadius(20)
            .backgroundColor(Palette.surface)
            .border({ width: 0.9, color: Palette.glassBorder })
            .shadow(Elevation.card())
            .opacity(this.detailTier3Opacity)
            .translate({ y: this.detailTier3Y })
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 520 })
        .padding({ left: 16, right: 16, top: EXPANDED_TOP_Y, bottom: 96 })
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
      .enabled(this.morphPhase === 'open')
      .hitTestBehavior(this.morphPhase === 'open' ? HitTestMode.Default : HitTestMode.None)
      .translate({ y: this.detailPullY })
      .scale({ x: this.detailPullScale(), y: this.detailPullScale() })
      .animation(this.detailPulling ? { duration: 0 } : { curve: liquidSnapSpring() })
      .parallelGesture(
        PanGesture({ fingers: 1, direction: PanDirection.Down, distance: 8 })
          .onActionStart(() => {
            if (this.morphPhase !== 'open' || this.showCardInfoModal) {
              this.detailPullStartedAtTop = false;
              return;
            }
            const atTop: boolean = this.isDetailScrolledToTop();
            this.detailPullStartedAtTop = atTop;
            if (!atTop) {
              return;
            }
            this.detailPulling = true;
            this.detailPullY = 0;
            this.detailPullPrevY = 0;
            this.detailPullPrevMs = Date.now();
            this.detailPullVy = 0;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.detailPullStartedAtTop || !this.detailPulling) {
              return;
            }
            if (event.offsetY <= 0) {
              this.detailPullY = 0;
              return;
            }
            const now: number = Date.now();
            const dt: number = Math.max(4, now - this.detailPullPrevMs);
            const sampleVy: number = (event.offsetY - this.detailPullPrevY) / dt;
            this.detailPullVy = this.detailPullVy * 0.4 + sampleVy * 0.6;
            this.detailPullPrevY = event.offsetY;
            this.detailPullPrevMs = now;

            if (event.offsetY <= 120) {
              this.detailPullY = event.offsetY;
            } else {
              this.detailPullY = 120 + rubberband(event.offsetY - 120, 120, 0.36);
            }
            try {
              this.detailScroller.scrollEdge(Edge.Top);
            } catch (_err) {
              // Ignore if not attached
            }
          })
          .onActionEnd(() => {
            if (!this.detailPullStartedAtTop || !this.detailPulling) {
              return;
            }
            const pullDist: number = this.detailPullY;
            const shouldDismiss: boolean =
              pullDist >= this.detailDismissThreshold || (pullDist > 34 && this.detailPullVy > 0.42);
            this.detailPullStartedAtTop = false;
            if (shouldDismiss) {
              this.collapseExpandedDetail(pullDist);
            } else {
              this.detailPulling = false;
              this.getUIContext().animateTo({ curve: liquidSnapSpring() }, () => {
                this.detailPullY = 0;
              });
            }
          })
          .onActionCancel(() => {
            if (this.detailPulling) {
              this.detailPullStartedAtTop = false;
              this.detailPulling = false;
              this.getUIContext().animateTo({ curve: liquidSnapSpring() }, () => {
                this.detailPullY = 0;
              });
            }
          })
      )

      // 7. Sticky Frosted Glass Bottom Action Bar (1:1 Android #cd-bottom-bar: 删除 / 编辑 / 标记完成)
      Row({ space: 10 }) {
        Row({ space: 5 }) {
          Image($r('app.media.ic_trash'))
            .width(15)
            .height(15)
            .fillColor(this.confirmDetailDelete ? '#FFFFFF' : Palette.danger)
          Text(this.confirmDetailDelete ? '确认删除' : '删除')
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.confirmDetailDelete ? '#FFFFFF' : Palette.danger)
        }
        .height(44)
        .padding({ left: 15, right: 15 })
        .borderRadius(Radius.pill)
        .backgroundColor(this.confirmDetailDelete ? Palette.danger : Palette.dangerSoft)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          if (this.morphPhase !== 'open') {
            return;
          }
          if (!this.confirmDetailDelete) {
            this.confirmDetailDelete = true;
            Haptics.tick();
            return;
          }
          const delId: string = task.id;
          this.confirmDetailDelete = false;
          Haptics.heavy();
          this.collapseExpandedDetail();
          this.onDeleteTask(delId);
        })

        Row({ space: 5 }) {
          Image($r('app.media.ic_edit'))
            .width(14.5)
            .height(14.5)
            .fillColor(Palette.textPrimary)
          Text('编辑')
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textPrimary)
        }
        .height(44)
        .padding({ left: 16, right: 16 })
        .borderRadius(Radius.pill)
        .backgroundColor(Palette.tonalSurface)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          if (this.morphPhase !== 'open') {
            return;
          }
          this.confirmDetailDelete = false;
          this.onEditTask(task);
        })

        Row({ space: 6 }) {
          Image($r('app.media.ic_check'))
            .width(15)
            .height(15)
            .fillColor(isTaskDone(task) ? Palette.textPrimary : '#FFFFFF')
          Text(isTaskDone(task) ? '恢复待办' : '标记完成')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(isTaskDone(task) ? Palette.textPrimary : '#FFFFFF')
        }
        .height(44)
        .layoutWeight(1)
        .borderRadius(Radius.pill)
        .backgroundColor(isTaskDone(task) ? Palette.tonalSurface : Palette.teal)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          if (this.morphPhase !== 'open') {
            return;
          }
          this.confirmDetailDelete = false;
          Haptics.success();
          this.onCompleteTask(task.id);
          this.collapseExpandedDetail();
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: 520 })
      .padding({ left: 16, right: 16, top: 10, bottom: 18 })
      .backgroundColor(Palette.surface)
      .border({ width: { top: 0.8 }, color: Palette.glassBorder })
      .shadow(Elevation.card())
      .position({ x: 0, y: '100%' })
      .markAnchor({ x: 0, y: '100%' })
      .opacity(this.detailTier2Opacity)
      .translate({ y: this.detailTier2Y })
      .enabled(this.morphPhase === 'open')
      .zIndex(8)

      if (this.showCardInfoModal) {
        this.buildCardInfoModal(task, this.skinForTask(task))
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // Layer 0: Isolated 120fps Persistent Continuous Portrait Swiper
      // Notice: chromeHidden is true ONLY during 'opening' & 'open'; the moment 'closing' starts,
      // chromeHidden flips false so '+' button, side cards & metric smoothly glide back in parallel!
      ContinuousCardSwiper({
        cards: this.cardVMs,
        stageWidth: this.stageWidth,
        hiddenCardId: this.morphPhase !== 'idle' ? this.expandedTaskId : '',
        chromeHidden: this.morphPhase === 'opening' || this.morphPhase === 'open',
        jumpTargetIndex: this.jumpTargetIndex,
        jumpSignal: this.jumpSignal,
        controller: this.swiperController,
        onTapHero: () => {
          this.onOpenStats();
        },
        onOpenStats: () => {
          this.onOpenStats();
        },
        onTapTaskCard: (taskId: string, cardIndex: number) => {
          this.openExpandedDetail(taskId, cardIndex);
        },
        onCompleteTask: (taskId: string) => {
          this.onCompleteTask(taskId);
        },
        onQuickAdd: () => {
          this.onQuickAdd();
        }
      })

      // Layer 1: Scrollable Expanded Detail Content
      if (this.morphPhase !== 'idle' && this.expandedTask() !== undefined) {
        this.buildExpandedDetailScroll(this.expandedTask() as TaskItem)
      }

      // Layer 2: True 90-Degree Physical Hero Morph Card (only during 'opening' & 'closing')
      if ((this.morphPhase === 'opening' || this.morphPhase === 'closing') &&
        this.expandedTask() !== undefined && this.expandedVM() !== undefined) {
        this.buildHeroMorphCard(
          this.expandedTask() as TaskItem,
          this.expandedVM() as DeckCardVM,
          this.skinForTask(this.expandedTask() as TaskItem)
        )
      }
    }
    .width('100%')
    .layoutWeight(1)
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const w: number = Number(newVal.width);
      if (Number.isFinite(w) && w > 200) {
        this.stageWidth = w;
      }
    })
  }
}
