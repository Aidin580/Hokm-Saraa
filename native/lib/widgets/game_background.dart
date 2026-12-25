import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Coffeehouse photo decoded at (close to) its on-screen pixel size so
/// route animations never resample it — fractional bilinear sampling of
/// this detailed photo is what made transitions crawl like static noise.
int bgCacheWidth(BuildContext context) {
  final mq = MediaQuery.of(context);
  final px = (mq.size.width * mq.devicePixelRatio).round();
  return px.clamp(360, 1600);
}

/// Full-screen coffeehouse backdrop (web SceneBg): photo + dim gradient
/// rgba(18,9,4,dim-.2) → (dim-.05)@55% → (dim+.2). Default dim = 0.55.
class GameBackground extends StatelessWidget {
  final Widget child;
  final double dim;

  const GameBackground({super.key, required this.child, this.dim = 0.55});

  @override
  Widget build(BuildContext context) {
    final cw = bgCacheWidth(context);
    // RepaintBoundary: the backdrop rasterizes ONCE at its final
    // size and is composited as a texture during route/page
    // animations — without it every transition frame resamples
    // the photo at fractional offsets (the crawling static-noise
    // seen on the login page entrance).
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'assets/art/bg-coffeehouse.jpg',
                fit: BoxFit.cover,
                cacheWidth: cw,
                filterQuality: FilterQuality.high,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) =>
                    const ColoredBox(color: GameColors.bg),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.fromRGBO(18, 9, 4, (dim - 0.2).clamp(0.0, 1.0)),
                      Color.fromRGBO(18, 9, 4, (dim - 0.05).clamp(0.0, 1.0)),
                      Color.fromRGBO(18, 9, 4, (dim + 0.2).clamp(0.0, 1.0)),
                    ],
                    stops: const [0, 0.55, 1],
                  ),
                ),
              ),
            ],
          ),
        ),
        child,
      ],
    );
  }
}

/// Web body background (radial warm gradient) used behind match screens,
/// which have no SceneBg in the web app.
class BodyGradient extends StatelessWidget {
  final Widget child;

  const BodyGradient({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -1.25),
          radius: 1.6,
          colors: [
            Color(0xFF4A2A14),
            Color(0xFF1A0E07),
            Color(0xFF0D0704),
          ],
          stops: [0, 0.6, 1],
        ),
      ),
      child: child,
    );
  }
}
