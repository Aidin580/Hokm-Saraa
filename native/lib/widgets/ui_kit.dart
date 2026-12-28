import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Card;
import 'package:flutter/services.dart';

import '../core/game_audio.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../game/hokm_engine.dart';
import 'avatar_widget.dart';
import 'rewarded_ad.dart';
import '../core/strings.dart';

/// Shared game UI primitives ported 1:1 from web src/components/ui.tsx
/// and src/app/globals.css (.btn, .btn-gold, .btn-play, .tab-btn, ...).

/// TextEditingController that never paints the IME composing-range
/// underline (Gboard/Samsung draw it in gold/red while typing) — the web
/// app has no such underline anywhere.
class NoComposingUnderlineController extends TextEditingController {
  NoComposingUnderlineController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    return super.buildTextSpan(
      context: context,
      style: style,
      withComposing: false,
    );
  }
}

// ---------------------------------------------------------------------------
// Top toast (web ToastCtx: fixed top-[92px] centered pill stack)
// ---------------------------------------------------------------------------

enum ToastKind { ok, err, ad }

class _ToastItem {
  final int id;
  final String msg;
  final ToastKind kind;
  const _ToastItem(this.id, this.msg, this.kind);
}

final ValueNotifier<List<_ToastItem>> _toasts = ValueNotifier([]);
int _toastSeq = 0;

void _pushToast(String msg, ToastKind kind) {
  final id = ++_toastSeq;
  final list = [..._toasts.value.skip(_toasts.value.length > 2 ? _toasts.value.length - 2 : 0),
    _ToastItem(id, msg, kind)];
  _toasts.value = list;
  Timer(Duration(milliseconds: kind == ToastKind.ad ? 4200 : 2800), () {
    _toasts.value = _toasts.value.where((t) => t.id != id).toList();
  });
}

void toastOk(String msg) => _pushToast(msg, ToastKind.ok);
void toastErr(String msg) => _pushToast(msg, ToastKind.err);
void toastAd(String msg) => _pushToast(msg, ToastKind.ad);

/// Legacy-compatible helper (context kept for call-site compatibility).
void showGameToast(BuildContext context, String msg, {bool error = false}) {
  if (error) {
    toastErr(msg);
  } else {
    toastOk(msg);
  }
}

/// Overlay host: place [ToastOverlay] around the app's navigator.
class ToastOverlay extends StatelessWidget {
  final Widget child;
  ToastOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final top = MediaQuery.paddingOf(context).top + 60;
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: Padding(
              padding: EdgeInsets.only(top: top, left: 12, right: 12),
              child: ValueListenableBuilder<List<_ToastItem>>(
                valueListenable: _toasts,
                builder: (_, items, __) {
                  if (items.isEmpty) return SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (final t in items) ...[
                        _ToastPill(key: ValueKey(t.id), item: t),
                        if (t != items.last) SizedBox(height: 8),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ToastPill extends StatelessWidget {
  final _ToastItem item;
  const _ToastPill({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final (bg, border, fontSize, weight) = switch (item.kind) {
      ToastKind.err => (GameColors.errDeep, null, 14.0, FontWeight.w700),
      ToastKind.ad => (
          Color(0xB3000000),
          Color(0x26FFFFFF),
          12.0,
          FontWeight.w500
        ),
      ToastKind.ok => (
          GameColors.successDeep,
          Color(0x665FE39B),
          14.0,
          FontWeight.w700
        ),
    };
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 280),
      curve: Cubic(0.2, 0.9, 0.3, 1.2),
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.scale(scale: 0.85 + 0.15 * t, child: child),
      ),
      child: Container(
        constraints: BoxConstraints(maxWidth: 480),
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: border == null ? null : Border.all(color: border),
          boxShadow: [
            BoxShadow(color: Color(0x59000000), blurRadius: 12, offset: Offset(0, 4)),
          ],
        ),
        child: Text(
          item.msg,
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: fontSize,
              fontWeight: weight,
              color: item.kind == ToastKind.ad
                  ? Color(0xD9FFFFFF)
                  : Colors.white),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Entrance animations (web .anim-pop / .anim-up / .anim-fade)
// ---------------------------------------------------------------------------

class PopIn extends StatefulWidget {
  final Widget child;
  final Duration delay;
  PopIn({super.key, required this.child, this.delay = Duration.zero});

  @override
  State<PopIn> createState() => _PopInState();
}

class _PopInState extends State<PopIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: Duration(milliseconds: 280));

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = Cubic(0.2, 0.9, 0.3, 1.2).transform(_c.value);
        return Opacity(
          opacity: _c.value.clamp(0, 1),
          child: Transform.scale(scale: 0.85 + 0.15 * t, child: child),
        );
      },
      child: widget.child,
    );
  }
}

class SlideUpIn extends StatelessWidget {
  final Widget child;
  SlideUpIn({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 320),
      curve: Curves.easeOut,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 40 * (1 - t)), child: child),
      ),
      // Rasterize the subtree once: the entrance then animates a
      // cached texture instead of repainting/resampling every
      // frame at fractional offsets (visible shimmer on photos
      // and avatar art during the slide).
      child: RepaintBoundary(child: child),
    );
  }
}

class FadeIn extends StatelessWidget {
  final Widget child;
  FadeIn({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 250),
      builder: (_, t, child) => Opacity(opacity: t, child: child),
      child: child,
    );
  }
}

// ---------------------------------------------------------------------------
// Buttons (web .btn + variants)
// ---------------------------------------------------------------------------

enum GameBtnVariant { gold, green, red, ghost }

(BoxDecoration, Color) _btnStyle(GameBtnVariant v, bool pressed) {
  final r = BorderRadius.circular(16);
  switch (v) {
    case GameBtnVariant.gold:
      return (
        BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [GameColors.goldBtn1, GameColors.goldBtn2],
          ),
          borderRadius: r,
          boxShadow: [
            BoxShadow(
                color: GameColors.goldBtnEdge,
                offset: Offset(0, pressed ? 1 : 4),
                blurRadius: 0),
            BoxShadow(
                color: Color(0x59000000), blurRadius: 9, offset: Offset(0, 8)),
          ],
        ),
        GameColors.onGold
      );
    case GameBtnVariant.green:
      return (
        BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [GameColors.greenBtn1, GameColors.greenBtn2],
          ),
          borderRadius: r,
          boxShadow: [
            BoxShadow(
                color: GameColors.greenBtnEdge,
                offset: Offset(0, pressed ? 1 : 4),
                blurRadius: 0),
            BoxShadow(
                color: Color(0x59000000), blurRadius: 9, offset: Offset(0, 8)),
          ],
        ),
        Colors.white
      );
    case GameBtnVariant.red:
      return (
        BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [GameColors.redBtn1, GameColors.redBtn2],
          ),
          borderRadius: r,
          boxShadow: [
            BoxShadow(
                color: GameColors.redBtnEdge,
                offset: Offset(0, pressed ? 1 : 4),
                blurRadius: 0),
          ],
        ),
        Colors.white
      );
    case GameBtnVariant.ghost:
      return (
        BoxDecoration(
          color: GameColors.ghostBg,
          borderRadius: r,
          border: Border.all(color: GameColors.line),
        ),
        GameColors.textMain
      );
  }
}

const _grayMatrix = ColorFilter.matrix([
  0.685, 0.286, 0.029, 0, 0, //
  0.085, 0.886, 0.029, 0, 0, //
  0.085, 0.286, 0.629, 0, 0, //
  0, 0, 0, 1, 0,
]);

class GameButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final GameBtnVariant variant;
  final EdgeInsetsGeometry padding;
  final double minHeight;
  final double? fontSize;
  final bool expand;

  GameButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.variant = GameBtnVariant.gold,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    this.minHeight = 48,
    this.fontSize,
    this.expand = false,
  });

  factory GameButton.gold({
    Key? key,
    required VoidCallback? onPressed,
    required Widget child,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    double minHeight = 48,
    double? fontSize,
    bool expand = false,
  }) =>
      GameButton(
          key: key,
          child: child,
          onPressed: onPressed,
          variant: GameBtnVariant.gold,
          padding: padding,
          minHeight: minHeight,
          fontSize: fontSize,
          expand: expand);

  factory GameButton.green({
    Key? key,
    required VoidCallback? onPressed,
    required Widget child,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    double minHeight = 48,
    double? fontSize,
    bool expand = false,
  }) =>
      GameButton(
          key: key,
          child: child,
          onPressed: onPressed,
          variant: GameBtnVariant.green,
          padding: padding,
          minHeight: minHeight,
          fontSize: fontSize,
          expand: expand);

  factory GameButton.red({
    Key? key,
    required VoidCallback? onPressed,
    required Widget child,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    double minHeight = 48,
    double? fontSize,
    bool expand = false,
  }) =>
      GameButton(
          key: key,
          child: child,
          onPressed: onPressed,
          variant: GameBtnVariant.red,
          padding: padding,
          minHeight: minHeight,
          fontSize: fontSize,
          expand: expand);

  factory GameButton.ghost({
    Key? key,
    required VoidCallback? onPressed,
    required Widget child,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    double minHeight = 48,
    double? fontSize,
    bool expand = false,
  }) =>
      GameButton(
          key: key,
          child: child,
          onPressed: onPressed,
          variant: GameBtnVariant.ghost,
          padding: padding,
          minHeight: minHeight,
          fontSize: fontSize,
          expand: expand);

  @override
  State<GameButton> createState() => _GameButtonState();
}

class _GameButtonState extends State<GameButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final disabled = widget.onPressed == null;
    final (deco, fg) = _btnStyle(widget.variant, _pressed && !disabled);
    final translateY =
        (_pressed && widget.variant == GameBtnVariant.gold) ? 3.0 : 0.0;
    final scale = _pressed
        ? (widget.variant == GameBtnVariant.gold ? 0.99 : 0.96)
        : 1.0;

    // Min-height scales down with narrow windows (floored at 75%
    // so targets stay usable): buttons shrink instead of forcing
    // fixed-height stacks to overflow.
    final mhScale =
        (MediaQuery.sizeOf(context).width / 390).clamp(0.75, 1.0);
    // Label size scales continuously too (390px baseline).
    final fs = widget.fontSize ??
        (MediaQuery.sizeOf(context).width * 0.041).clamp(13.0, 16.0);
    Widget content = AnimatedContainer(
      duration: Duration(milliseconds: 120),
      constraints: BoxConstraints(minHeight: widget.minHeight * mhScale),
      padding: widget.padding,
      alignment: Alignment.center,
      decoration: deco,
      child: DefaultTextStyle.merge(
        style: TextStyle(
          color: fg,
          fontSize: fs,
          fontWeight: FontWeight.w700,
          fontFamily: 'Vazirmatn',
        ),
        child: widget.child,
      ),
    );
    content = AnimatedScale(
      scale: scale,
      duration: Duration(milliseconds: 120),
      child: Transform.translate(offset: Offset(0, translateY), child: content),
    );
    if (disabled) {
      content = Opacity(
        opacity: 0.45,
        child: ColorFiltered(colorFilter: _grayMatrix, child: content),
      );
    }
    if (widget.expand) content = SizedBox(width: double.infinity, child: content);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: disabled ? null : (_) => setState(() => _pressed = true),
      onTapUp: disabled ? null : (_) => setState(() => _pressed = false),
      onTapCancel: disabled ? null : () => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: content,
    );
  }
}

// ---------------------------------------------------------------------------
// Home play buttons (web .btn-play + .play-title + PlayLabel)
// ---------------------------------------------------------------------------

class _LatticePainter extends CustomPainter {
  const _LatticePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = Color(0xFFECBF62).withAlpha(43) // .17
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final dot = Paint()..color = Color(0xFFECBF62).withAlpha(56); // .22
    const cell = 28.0;
    // Tile phase kept from the vc105/vc111 look (device-approved):
    // the grid is offset by half the old container padding so the
    // diamonds land where they did before the edge-coverage fix.
    canvas.save();
    canvas.translate(-12, -14);
    for (var x = -cell; x < size.width + cell; x += cell) {
      for (var y = -cell; y < size.height + cell; y += cell) {
        final cx = x + cell / 2, cy = y + cell / 2;
        final path = Path()
          ..moveTo(cx, y + 2)
          ..lineTo(x + cell - 2, cy)
          ..lineTo(cx, y + cell - 2)
          ..lineTo(x + 2, cy)
          ..close();
        canvas.drawPath(path, stroke);
        canvas.drawCircle(Offset(cx, cy), 1.6, dot);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class GradientGoldText extends StatelessWidget {
  final String text;
  final double fontSize;

  GradientGoldText(this.text, {super.key, required this.fontSize});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
      fontFamily: 'Vazirmatn',
      height: 1.25,
    );
    return Stack(
      children: [
        Transform.translate(
          offset: Offset(0, 2),
          child: Text(text,
              style: style.copyWith(color: Color(0x99000000))),
        ),
        ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF6D6), Color(0xFFF7D27C), Color(0xFFD39A38)],
            stops: [0.08, 0.52, 1],
          ).createShader(bounds),
          child: Text(text, style: style.copyWith(color: Colors.white)),
        ),
      ],
    );
  }
}

class PlayLabel extends StatelessWidget {
  final String title;
  final String sub;

  PlayLabel({super.key, required this.title, required this.sub});

  Widget _diamond(double d) => Transform.rotate(
        angle: math.pi / 4,
        child: Container(width: d, height: d, color: GameColors.gold),
      );

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Continuous sizes tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final ruleW = (sheetW * 0.041).clamp(10.0, 16.0);
    final titleF = (sheetW * 0.07).clamp(19.0, 27.2);
    final subF = (sheetW * 0.028).clamp(9.5, 11.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                width: ruleW,
                height: 1,
                color: GameColors.gold.withAlpha(153)), // gold/60
            SizedBox(width: 10),
            _diamond(ruleW * 0.375),
            SizedBox(width: 10),
            GradientGoldText(title, fontSize: titleF),
            SizedBox(width: 10),
            _diamond(ruleW * 0.375),
            SizedBox(width: 10),
            Container(
                width: ruleW,
                height: 1,
                color: GameColors.gold.withAlpha(153)),
          ],
        ),
        SizedBox(height: 6),
        Text(sub,
            style: TextStyle(
              fontSize: subF,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.275,
              color: Color(0xBFEBE9FF),
            )),
      ],
    );
  }
}

class PlayButton extends StatefulWidget {
  final String title;
  final String sub;
  final bool onlineVariant;
  final VoidCallback? onPressed;

  PlayButton({
    super.key,
    required this.title,
    required this.sub,
    required this.onlineVariant,
    required this.onPressed,
  });

  @override
  State<PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<PlayButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final disabled = widget.onPressed == null;
    final pressed = _pressed && !disabled;
    final (c1, c2) = widget.onlineVariant
        ? (GameColors.playOnline1, GameColors.playOnline2)
        : (GameColors.playOffline1, GameColors.playOffline2);

    Widget content = AnimatedContainer(
      duration: Duration(milliseconds: 120),
      // minHeight, not fixed height: under large system font
      // scales the label must GROW the button instead of being
      // sliced by the ClipRRect (device report: play-offline text
      // clipped mid-glyph on a phone with big fonts).
      constraints: BoxConstraints(
          minHeight: 84 *
              (MediaQuery.sizeOf(context).width / 390).clamp(0.75, 1.0)),
      // NO padding on this decorated container: padding shrinks
      // the ClipRRect/Stack to the content box, so the lattice
      // background stopped at the padding edge and plain bands
      // remained inside the border (device report). The label
      // carries the padding instead (below), letting the
      // decoration fill the whole border box edge-to-edge.
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Color(0xFFE8C767), width: 1.5),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c1, c2],
        ),
        boxShadow: [
          BoxShadow(
              color: GameColors.playEdge,
              offset: Offset(0, pressed ? 1 : 5),
              blurRadius: 0),
          BoxShadow(
              color: Color(0x80000000),
              offset: Offset(0, pressed ? 6 : 12),
              blurRadius: pressed ? 7 : 12),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Full-bleed decoration (vc105 / web .btn-play look):
            // sheen + lattice + inset rings span the WHOLE button
            // edge-to-edge. The container carries no padding now
            // (the label below carries it), so this stack fills
            // the border box — earlier negative insets could not
            // escape the ClipRRect, which was sized to the padded
            // content box and clipped the decoration there.
            Positioned.fill(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(0, -1.35),
                          radius: 1.5,
                          colors: [Color(0x4DFFD68C), Color(0x00FFD68C)],
                          stops: [0, 0.58],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: CustomPaint(painter: _LatticePainter()),
                  ),
                  // inset rings: 0 0 0 4px rgba(0,0,0,.2), 0 0 0 5px rgba(236,191,98,.38)
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.all(4),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: Color(0x33000000), width: 1.5),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.all(5),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(19),
                          border: Border.all(
                              color: Color(0x61ECBF62), width: 1),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding:
                  const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
              child: SizedBox(
                  width: double.infinity,
                  child: PlayLabel(title: widget.title, sub: widget.sub)),
            ),
          ],
        ),
      ),
    );
    content = AnimatedScale(
      scale: pressed ? 0.99 : 1,
      duration: Duration(milliseconds: 120),
      child: Transform.translate(
          offset: Offset(0, pressed ? 4 : 0), child: content),
    );
    if (disabled) {
      content = Opacity(
        opacity: 0.45,
        child: ColorFiltered(colorFilter: _grayMatrix, child: content),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: disabled ? null : (_) => setState(() => _pressed = true),
      onTapUp: disabled ? null : (_) => setState(() => _pressed = false),
      onTapCancel: disabled ? null : () => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: content,
    );
  }
}

// ---------------------------------------------------------------------------
// Coin, chip, circle buttons, segmented, back button, toggles
// ---------------------------------------------------------------------------

String suitGlyph(Suit s) => switch (s) {
      Suit.s => '♠',
      Suit.h => '♥',
      Suit.d => '♦',
      Suit.c => '♣',
    };

class Coin extends StatelessWidget {
  final double? size;
  Coin({super.key, this.size});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Default size scales continuously with the window width
    // (390px baseline); explicit sizes stay caller-controlled.
    final sz = size ??
        (MediaQuery.sizeOf(context).width * 0.041).clamp(13.0, 16.0);
    return Container(
      width: sz,
      height: sz,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: Alignment(-0.4, -0.4),
          radius: 1.1,
          colors: [Color(0xFFFFF1A8), Color(0xFFE0A92C), Color(0xFF9A6B12)],
          stops: [0, 0.6, 1],
        ),
        border: Border.all(color: Color(0x99127800), width: 1.5),
      ),
      child: Text('♠',
          style: TextStyle(
              fontSize: sz * 0.62, height: 1, color: Color(0xFF6B4600))),
    );
  }
}

class GameChip extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  GameChip({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final c = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Color(0x59000000),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GameColors.line),
      ),
      child: child,
    );
    if (onTap == null) return c;
    return GestureDetector(
        behavior: HitTestBehavior.opaque, onTap: onTap, child: c);
  }
}

/// Coins pill (web header chip): Coin + amount, gold bold.
class CoinsChip extends StatelessWidget {
  final int coins;
  // Null = fraction-of-window defaults (continuous shrink).
  final double? coinSize;
  final double? fontSize;
  final FontWeight fontWeight;
  final EdgeInsetsGeometry? padding;

  CoinsChip({
    super.key,
    required this.coins,
    this.coinSize,
    this.fontSize,
    this.fontWeight = FontWeight.w800,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final w = MediaQuery.sizeOf(context).width;
    final cs = coinSize ?? (w * 0.041).clamp(13.0, 16.0);
    final fs = fontSize ?? (w * 0.036).clamp(12.0, 14.0);
    return GameChip(
      padding: padding ??
          EdgeInsets.symmetric(
              horizontal: (w * 0.026).clamp(8.0, 10.0), vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Coin(size: cs),
          SizedBox(width: 4),
          Text(faNum(coins),
              style: TextStyle(
                  fontSize: fs,
                  fontWeight: fontWeight,
                  color: GameColors.gold)),
        ],
      ),
    );
  }
}

/// 44×44 ghost circle icon button (web home header buttons).
class CircleIconButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final int? badge;
  final bool ping;
  // Icon box size (default 44 = original design). Callers in
  // width-constrained layouts pass a fraction of the available
  // width so the button shrinks smoothly (no breakpoints).
  final double? size;

  CircleIconButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.badge,
    this.ping = false,
    this.size,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final sz = size ??
        (MediaQuery.sizeOf(context).width * 0.113).clamp(36.0, 44.0);
    return GameButton.ghost(
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      minHeight: 0,
      fontSize: sz * 0.45,
      child: SizedBox(
        width: sz,
        height: sz,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            child,
            if (ping)
              PositionedDirectional(
                top: -2,
                end: -2,
                child: Container(
                  width: sz * 0.27,
                  height: sz * 0.27,
                  decoration: BoxDecoration(
                      color: GameColors.danger, shape: BoxShape.circle),
                ),
              ),
            if (badge != null && badge! > 0)
              PositionedDirectional(
                top: -4,
                end: -4,
                child: Container(
                  constraints:
                      BoxConstraints(minWidth: sz * 0.45),
                  height: sz * 0.45,
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: GameColors.danger,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(faNum(badge!),
                      style: TextStyle(
                          fontSize: sz * 0.23,
                          fontWeight: FontWeight.w900,
                          color: Colors.white)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Web Segmented control.
class Segmented<T> extends StatelessWidget {
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChange;

  Segmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return Container(
      padding: EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Color(0x4D000000),
        borderRadius: BorderRadius.circular(16),
      ),
      // Segment font/padding derive from the actual segment width
      // (continuous fractions — segments shrink in narrow windows
      // instead of squeezing their labels).
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segW = (constraints.maxWidth - 8) / options.length;
          final fs = (segW * 0.145).clamp(11.0, 14.0);
          final pv = (segW * 0.075).clamp(6.0, 8.0);
          return Row(
            children: [
              for (final (v, label) in options)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      GameAudio.click();
                      onChange(v);
                    },
                    child: Container(
                      padding:
                          EdgeInsets.symmetric(horizontal: 8, vertical: pv),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: v == value ? GameColors.gold : null,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: v == value
                            ? [
                                BoxShadow(
                                    color: Color(0x1A000000),
                                    blurRadius: 3,
                                    offset: Offset(0, 1)),
                              ]
                            : null,
                      ),
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: fs,
                            fontWeight: FontWeight.w700,
                            color: v == value
                                ? Color(0xFF2A1D00)
                                : Color(0xCCFFFFFF),
                          )),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Store tabs outer shell (.store-tabs).
class StoreTabsShell extends StatelessWidget {
  final Widget child;
  StoreTabsShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return Container(
      padding: EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Color(0x7A080705),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Color(0x29E5BE73)),
      ),
      child: child,
    );
  }
}

/// Teahouse back button (web .btn-back): walnut disc, brass rim, chevron.
class BackButton extends StatefulWidget {
  final VoidCallback onPressed;
  BackButton({super.key, required this.onPressed});

  @override
  State<BackButton> createState() => _BackButtonState();
}

class _BackButtonState extends State<BackButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Chevron points toward the corner the button sits in: in fa the
    // header is RTL (button at the top-right corner) so the arrow
    // Continuous box tied to the window width (390px baseline).
    final boxS = (MediaQuery.sizeOf(context).width * 0.113)
        .clamp(36.0, 44.0);
    // must point right, toward that corner; in en (top-left) it
    // points left. Picked explicitly from the UI language (rather
    // than mirroring a left chevron) so it always renders correct.
    final rtl = AppLang.isFa;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        GameAudio.click();
        widget.onPressed();
      },
      child: AnimatedContainer(
        duration: Duration(milliseconds: 120),
        width: boxS,
        height: boxS,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF5A341D), Color(0xFF2A170C)],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Color(0xFFB8893F), width: 2),
          boxShadow: [
            BoxShadow(
                color: Color(0xFF22130A),
                offset: Offset(0, 1),
                blurRadius: 0,
                spreadRadius: 1.5),
            BoxShadow(
                color: Color(0xFF160B05),
                offset: Offset(0, _pressed ? 1 : 4),
                blurRadius: 0),
          ],
        ),
        child: Transform.translate(
          offset: Offset(0, _pressed ? 3 : 0),
          // Material chevron IconData is directional and auto-mirrors
          // under RTL, which flipped the explicit per-language choice
          // back (fa rendered pointing left on device). The Icon
          // widget has no matchTextDirection parameter, so pin an LTR
          // Directionality around the glyph to disable that
          // auto-mirror: fa renders chevron_right, en chevron_left.
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Icon(rtl ? Icons.chevron_right : Icons.chevron_left,
                size: boxS * 0.5, color: Color(0xFFF2D48A)),
          ),
        ),
      ),
    );
  }
}

/// Web Toggle switch (Settings): 48×28 pill, 24px knob.
class ToggleSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  ToggleSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        GameAudio.click();
        onChanged(!value);
      },
      child: Builder(builder: (ctx) {
        // Continuous track/knob tied to the window width (390px).
        final k = (MediaQuery.sizeOf(ctx).width / 390).clamp(0.85, 1.0);
        return Container(
        width: 48 * k,
        height: 28 * k,
        decoration: BoxDecoration(
          color: value ? Color(0xFF2F9A68) : Color(0x33FFFFFF),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Stack(
          children: [
            AnimatedPositionedDirectional(
              duration: Duration(milliseconds: 150),
              top: 2 * k,
              start: value ? 22 * k : 2 * k,
              child: Container(
                width: 24 * k,
                height: 24 * k,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                        color: Color(0x40000000),
                        blurRadius: 4,
                        offset: Offset(0, 1)),
                  ],
                ),
              ),
            ),
          ],
        ));
      }),
    );
  }
}

/// Web Spinner (32px gold arc on white/20 track).
class GameSpinner extends StatelessWidget {
  final double? size;
  const GameSpinner({super.key, this.size});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final sz = size ??
        (MediaQuery.sizeOf(context).width * 0.082).clamp(24.0, 32.0);
    return SizedBox(
      width: sz,
      height: sz,
      child: CircularProgressIndicator(
        strokeWidth: math.max(2.5, sz * 0.125),
        color: GameColors.gold,
        backgroundColor: Color(0x33FFFFFF),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Screen scaffold (web Screen), modal (web Modal), inputs
// ---------------------------------------------------------------------------

/// Web `Screen`: max-w-lg column, header (back + title + right slot),
/// scrollable content with px-4 pb-6.
class ScreenScaffold extends StatelessWidget {
  final String title;
  final VoidCallback? onBack;
  final Widget? right;
  final Widget child;
  final bool scrollable;

  ScreenScaffold({
    super.key,
    required this.title,
    required this.child,
    this.onBack,
    this.right,
    this.scrollable = true,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Insets/title scale continuously with the window (clamped
    // fractions, no breakpoints) so every scaffold header shrinks
    // smoothly in narrow/short windows.
    final mq = MediaQuery.sizeOf(context);
    final padH = (mq.width * 0.042).clamp(10.0, 16.0);
    final padTop = (mq.height * 0.02).clamp(10.0, 16.0);
    final header = Padding(
      padding: EdgeInsets.fromLTRB(padH, padTop, padH, 8),
      child: Row(
        children: [
          if (onBack != null) ...[
            BackButton(onPressed: onBack!),
            SizedBox(width: (mq.width * 0.03).clamp(8.0, 12.0)),
          ],
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: (mq.width * 0.052).clamp(16.0, 20.0),
                    fontWeight: FontWeight.w800,
                    color: GameColors.textMain)),
          ),
          if (right != null) ...[SizedBox(width: 8), right!],
        ],
      ),
    );
    final bodyBottom = (mq.height * 0.03).clamp(16.0, 24.0);
    final body = scrollable
        ? SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(padH, 0, padH, bodyBottom),
            child: child,
          )
        : Padding(
            padding: EdgeInsets.fromLTRB(padH, 0, padH, bodyBottom),
            child: child,
          );
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 512),
        child: Column(
          children: [
            header,
            Expanded(child: body),
            // Anchored banner strip on every menu screen: reserves
            // its strip below the body while filled, so page content
            // ends above the banner instead of sliding under it.
            // bottomOffset lifts the native banner (and Tapsell's
            // bottom-left "Ad" badge) clear of the screen edge —
            // flush-bottom clips the badge (device report).
            const BannerAdSlot(bottomOffset: 12),
          ],
        ),
      ),
    );
  }
}

/// Pops the current route only when it is safe to do so.
///
/// `Navigator.pop` while the top route is still animating out
/// (a barrier tap just dismissed a dialog, a fast double-tap on
/// a back button) skips the dying route and pops the one beneath
/// it — when that is the root page, the navigator ends up empty
/// and the app shows a black screen. Any pop that happens after
/// an await/delay, or that could fire twice, must use this:
///
///  * `canPop()` is false while only the page under a dying
///    dialog is still present, so the stray pop becomes a no-op;
///  * if the context's own route is already animating out
///    (reverse), the pop is likewise skipped — this needs the
///    context of the route being popped (wrap dialog buttons in
///    a `Builder` when the captured context is the caller's).
bool safePop(BuildContext context, [Object? result]) {
  final nav = Navigator.of(context);
  if (!nav.canPop()) return false;
  final anim = ModalRoute.of(context)?.animation;
  if (anim != null && anim.status == AnimationStatus.reverse) {
    return false;
  }
  nav.pop(result);
  return true;
}

/// Frosted-glass panel for popups (result-popup family): backdrop
/// blur clipped to the panel bounds + warm translucent tint, so
/// every modal reads as glass over whatever page sits behind it.
/// The shadow lives on an outer wrapper — ClipRRect would clip
/// the inner container's own shadow.
Widget glassPanel({
  required Widget child,
  BorderRadius borderRadius = const BorderRadius.all(Radius.circular(18)),
  bool warm = true,
}) {
  return Container(
    decoration: BoxDecoration(
      borderRadius: borderRadius,
      boxShadow: const [
        BoxShadow(
            color: Color(0x73000000), blurRadius: 22, offset: Offset(0, 10)),
      ],
    ),
    child: ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: warm
                  ? const [
                      Color(0x40FFE1A8),
                      Color(0x14E8C767),
                      Color(0x08000000),
                    ]
                  : const [
                      Color(0x2EFFFFFF),
                      Color(0x14FFFFFF),
                      Color(0x08000000),
                    ],
            ),
            borderRadius: borderRadius,
            border: Border.all(
              color: warm
                  ? GameColors.gold.withAlpha(170)
                  : Colors.white.withAlpha(70),
              width: 1.5,
            ),
          ),
          child: child,
        ),
      ),
    ),
  );
}

/// Web Modal: centered panel, black/70 barrier, pop-in animation.
/// [sheet] gives the fixed-height inventory layout (min(736, dvh-32)).
Future<T?> showGameModal<T>(
  BuildContext context, {
  String? title,
  required Widget child,
  bool wide = false,
  bool sheet = false,
  bool barrierDismissible = true,
  bool showClose = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'modal',
    barrierColor: Color(0xA6000000), // lighter: the glass panel blurs what's behind
    transitionDuration: Duration(milliseconds: 280),
    transitionBuilder: (ctx, anim, _, child) {
      final curved =
          CurvedAnimation(parent: anim, curve: Cubic(0.2, 0.9, 0.3, 1.2));
      final t = curved.value;
      return Opacity(
        opacity: anim.value.clamp(0, 1),
        child: Transform.scale(scale: 0.85 + 0.15 * t, child: child),
      );
    },
    pageBuilder: (ctx, _, __) {
      final mq = MediaQuery.of(ctx);
      // Continuous title/close sizes tied to the window width.
      final mTitleF = (mq.size.width * 0.046).clamp(15.0, 18.0);
      final mCloseS = (mq.size.width * 0.082).clamp(26.0, 32.0);
      final maxW = wide ? 448.0 : 384.0;
      final content = Column(
        mainAxisSize: sheet ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null)
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                          fontSize: mTitleF,
                          fontWeight: FontWeight.w800,
                          color: GameColors.gold)),
                )
              else
                Spacer(),
              if (showClose)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => safePop(ctx),
                  child: Container(
                    width: mCloseS,
                    height: mCloseS,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Color(0x1AFFFFFF),
                      shape: BoxShape.circle,
                    ),
                    child: Text('✕',
                        style: TextStyle(
                            fontSize: mCloseS * 0.44,
                            color: Colors.white70)),
                  ),
                ),
            ],
          ),
          if (sheet) SizedBox(height: 12),
          if (sheet)
            Expanded(child: child)
          else ...[
            // Hug short content (e.g. title-less confirms like
            // leave-game): Flexible-loose instead of Expanded, which
            // stretched the panel to the full 0.88-screen cap.
            if (title != null || showClose) SizedBox(height: 12),
            // Scroll safety: a tall dialog column (large font
            // scale / short freeform window) must scroll inside
            // the 0.88-screen cap instead of overflowing it.
            // A shrinkWrap ListView hugs short content (panel
            // stays compact) and scrolls when the cap binds.
            // (SingleChildScrollView has no shrinkWrap; padding
            // is zeroed so system-bar insets don't add spacing.)
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [child],
              ),
            ),
          ],
        ],
      );
      Widget panel = glassPanel(
        child: Container(
          width: double.infinity,
          // Padding scales continuously with the window width so
          // narrow popups keep content room (no fixed inset).
          padding: EdgeInsets.all((mq.size.width * 0.05)
              .clamp(sheet ? 12.0 : 14.0, sheet ? 16.0 : 20.0)),
          child: content,
        ),
      );
      if (sheet) {
        final h = math.min(736.0, mq.size.height - 32);
        panel = SizedBox(height: h, child: panel);
      }
      return Align(
        alignment: Alignment.center,
        child: Padding(
          padding: EdgeInsets.all(
              (mq.size.width * 0.041).clamp(11.0, 16.0)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxW,
              maxHeight: sheet ? math.min(736.0, mq.size.height - 32) : mq.size.height * 0.88,
            ),
            child: panel,
          ),
        ),
      );
    },
  );
}

/// Web text input (onboarding/settings): rounded-xl, black/30, line border,
/// gold focus border. Counter hidden (web has none).
InputDecoration gameInputDecoration(
  String hint, {
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
}) {
  OutlineInputBorder border(Color c) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: Color(0x66FFFFFF)),
    filled: true,
    fillColor: Color(0x4D000000),
    border: border(GameColors.line),
    enabledBorder: border(GameColors.line),
    focusedBorder: border(GameColors.gold),
    contentPadding: padding,
    counterText: '',
  );
}

/// Parses '#rrggbb' catalog colors.
Color parseHex(String hex) {
  var h = hex.replaceAll('#', '');
  if (h.length == 6) h = 'FF$h';
  return Color(int.parse(h, radix: 16));
}

/// Web CopyId chip.
class CopyIdChip extends StatelessWidget {
  final int id;
  CopyIdChip({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Continuous font tied to the window width (390px baseline).
    final chipF =
        (MediaQuery.sizeOf(context).width * 0.031).clamp(10.5, 12.0);
    return GameChip(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      onTap: () async {
        GameAudio.click();
        await Clipboard.setData(ClipboardData(text: '$id'));
        toastOk(s('copied'));
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(s('id_prefix'),
              style: TextStyle(fontSize: chipF, color: GameColors.textMain)),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text('$id',
                style: TextStyle(
                    fontSize: chipF,
                    fontWeight: FontWeight.w700,
                    color: GameColors.textMain)),
          ),
          SizedBox(width: 8),
          Text(s('copy_btn'),
              style: TextStyle(fontSize: chipF, color: GameColors.gold)),
        ],
      ),
    );
  }
}

/// Opens an external URL (store pages) via the platform channel.
Future<void> openExternalUrl(String url) async {
  try {
    await MethodChannel('hokm_saraa/url').invokeMethod('open', url);
  } catch (_) {}
}

/// Dashed rounded frame (web lobby empty-seat border-dashed).
class DashedFrame extends StatelessWidget {
  final Widget child;
  final double radius;
  final Color color;

  DashedFrame({
    super.key,
    required this.child,
    this.radius = 18,
    this.color = const Color(0x4DFFFFFF),
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
              painter: _DashedRectPainter(color, radius)),
        ),
        child,
      ],
    );
  }
}

class _DashedRectPainter extends CustomPainter {
  final Color color;
  final double radius;
  const _DashedRectPainter(this.color, this.radius);

  @override
  void paint(Canvas canvas, Size size) {
    final rect =
        Rect.fromLTWH(1, 1, size.width - 2, size.height - 2);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()..addRRect(rrect);
    final dash = 7.0, gap = 5.0;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        final seg = metric.extractPath(d, math.min(d + dash, metric.length));
        canvas.drawPath(seg, paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRectPainter old) =>
      old.color != color || old.radius != radius;
}
