import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';

class SplashScreen extends StatefulWidget {
  final VoidCallback onDone;
  const SplashScreen({super.key, required this.onDone});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _logoCtrl;
  late final AnimationController _wordmarkCtrl;
  late final AnimationController _dotsCtrl;
  late final AnimationController _hintCtrl;
  late final AnimationController _fadeCtrl;

  late final Animation<double> _logoScale;
  late final Animation<double> _logoOpacity;
  late final Animation<Offset> _wordmarkSlide;
  late final Animation<double> _wordmarkOpacity;
  late final Animation<Offset> _dotsSlide;
  late final Animation<double> _dotsOpacity;
  late final Animation<Offset> _hintSlide;
  late final Animation<double> _hintOpacity;
  late final Animation<double> _screenFade;

  bool _canTap = false;

  @override
  void initState() {
    super.initState();

    _logoCtrl     = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _wordmarkCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
    _dotsCtrl     = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
    _hintCtrl     = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
    _fadeCtrl     = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

    _logoScale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.7, end: 1.1).chain(CurveTween(curve: Curves.easeOut)), weight: 60),
      TweenSequenceItem(tween: Tween(begin: 1.1, end: 1.0).chain(CurveTween(curve: Curves.easeIn)),  weight: 40),
    ]).animate(_logoCtrl);
    _logoOpacity = Tween(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _logoCtrl, curve: const Interval(0.0, 0.4)),
    );

    _wordmarkSlide = Tween(begin: const Offset(0, 0.6), end: Offset.zero)
        .animate(CurvedAnimation(parent: _wordmarkCtrl, curve: Curves.easeOutCubic));
    _wordmarkOpacity = Tween(begin: 0.0, end: 1.0)
        .animate(CurvedAnimation(parent: _wordmarkCtrl, curve: Curves.easeOut));

    _dotsSlide = Tween(begin: const Offset(0, 0.6), end: Offset.zero)
        .animate(CurvedAnimation(parent: _dotsCtrl, curve: Curves.easeOutCubic));
    _dotsOpacity = Tween(begin: 0.0, end: 1.0)
        .animate(CurvedAnimation(parent: _dotsCtrl, curve: Curves.easeOut));

    _hintSlide = Tween(begin: const Offset(0, 0.6), end: Offset.zero)
        .animate(CurvedAnimation(parent: _hintCtrl, curve: Curves.easeOutCubic));
    _hintOpacity = Tween(begin: 0.0, end: 1.0)
        .animate(CurvedAnimation(parent: _hintCtrl, curve: Curves.easeOut));

    _screenFade = Tween(begin: 1.0, end: 0.0)
        .animate(CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeIn));

    _runSequence();
  }

  Future<void> _runSequence() async {
    await Future.delayed(const Duration(milliseconds: 150));
    _logoCtrl.forward();
    await Future.delayed(const Duration(milliseconds: 200));
    _wordmarkCtrl.forward();
    await Future.delayed(const Duration(milliseconds: 300));
    _dotsCtrl.forward();
    await Future.delayed(const Duration(milliseconds: 500));
    _hintCtrl.forward();
    await Future.delayed(const Duration(milliseconds: 400));
    if (mounted) setState(() => _canTap = true);
    await Future.delayed(const Duration(seconds: 3));
    _dismiss();
  }

  Future<void> _dismiss() async {
    if (!mounted) return;
    await _fadeCtrl.forward();
    if (mounted) widget.onDone();
  }

  @override
  void dispose() {
    _logoCtrl.dispose();
    _wordmarkCtrl.dispose();
    _dotsCtrl.dispose();
    _hintCtrl.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _canTap ? _dismiss : null,
      child: AnimatedBuilder(
        animation: _screenFade,
        builder: (context, child) => Opacity(opacity: _screenFade.value, child: child),
        child: Scaffold(
          body: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: const BoxDecoration(gradient: AppColors.splashGradient),
            child: Stack(
              children: [
                // Glow orbs — pure color blobs, blurred via ImageFiltered
                _GlowOrb(size: 288, color: const Color(0x731A5FA8), top: -60, left: -80),
                _GlowOrb(size: 380, color: const Color(0x8C0F3460), bottom: -80, right: -40),
                _GlowOrb(size: 192, color: const Color(0x38388BFD), top: 40, right: 40),

                // Centre content
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Logo icon
                      AnimatedBuilder(
                        animation: _logoCtrl,
                        builder: (_, child) => Opacity(
                          opacity: _logoOpacity.value,
                          child: Transform.scale(
                            scale: _logoScale.value,
                            child: Container(
                              width: 80, height: 80,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                gradient: AppColors.logoGradient,
                                boxShadow: const [
                                  BoxShadow(
                                    color:        Color(0x8C388BFD),
                                    blurRadius:   32,
                                    offset:       Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: PhosphorIcon(
                                  PhosphorIconsBold.lightning,
                                  color: Colors.white,
                                  size:  38,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Wordmark
                      AnimatedBuilder(
                        animation: _wordmarkCtrl,
                        builder: (_, child) => FractionalTranslation(
                          translation: _wordmarkSlide.value,
                          child: Opacity(
                            opacity: _wordmarkOpacity.value,
                            child: Column(
                              children: [
                                Text("'Skoropo", style: AppText.splashWordmark),
                                const SizedBox(height: 6),
                                Text(
                                  'Empowering Hustle. Building Futures.',
                                  style: AppText.bodySm.copyWith(
                                    color: Colors.white.withValues(alpha: 0.55),
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 32),

                      // Loading dots
                      AnimatedBuilder(
                        animation: _dotsCtrl,
                        builder: (_, child) => FractionalTranslation(
                          translation: _dotsSlide.value,
                          child: Opacity(
                            opacity: _dotsOpacity.value,
                            child: const _BouncingDots(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Tap hint
                Positioned(
                  bottom: 48, left: 0, right: 0,
                  child: AnimatedBuilder(
                    animation: _hintCtrl,
                    builder: (_, child) => FractionalTranslation(
                      translation: _hintSlide.value,
                      child: Opacity(
                        opacity: _hintOpacity.value,
                        child: Text(
                          'TAP ANYWHERE TO CONTINUE',
                          textAlign: TextAlign.center,
                          style: AppText.bodySm.copyWith(
                            color:         Colors.white.withValues(alpha: 0.3),
                            letterSpacing: 2.0,
                            fontSize:      10,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  final double size;
  final Color  color;
  final double? top, bottom, left, right;

  const _GlowOrb({
    required this.size,
    required this.color,
    this.top, this.bottom, this.left, this.right,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: top, bottom: bottom, left: left, right: right,
      child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60),
        child: Container(
          width: size, height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
      ),
    );
  }
}

class _BouncingDots extends StatefulWidget {
  const _BouncingDots();
  @override
  State<_BouncingDots> createState() => _BouncingDotsState();
}

class _BouncingDotsState extends State<_BouncingDots>
    with TickerProviderStateMixin {
  late final List<AnimationController> _ctrls;
  late final List<Animation<double>>   _anims;

  @override
  void initState() {
    super.initState();
    _ctrls = List.generate(3, (i) => AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    ));
    _anims = List.generate(3, (i) => Tween(begin: 0.0, end: -5.0).animate(
      CurvedAnimation(parent: _ctrls[i], curve: Curves.easeInOut),
    ));
    for (var i = 0; i < 3; i++) {
      Future.delayed(Duration(milliseconds: i * 200), () {
        if (mounted) _ctrls[i].repeat(reverse: true);
      });
    }
  }

  @override
  void dispose() {
    for (final c in _ctrls) { c.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) => AnimatedBuilder(
        animation: _ctrls[i],
        builder: (_, child) => Transform.translate(
          offset: Offset(0, _anims[i].value),
          child: Container(
            width:  8, height: 8,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.splashLight.withValues(alpha: 0.8),
            ),
          ),
        ),
      )),
    );
  }
}
