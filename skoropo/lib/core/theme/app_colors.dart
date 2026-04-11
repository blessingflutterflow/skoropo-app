import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Brand
  static const orange = Color(0xFFF77622);
  static const deep   = Color(0xFF9D4300);
  static const fire   = Color(0xFFFE7B27);
  static const dark   = Color(0xFF181C27);
  static const muted  = Color(0xFF8A6A55);

  // Surface tones (warm off-white)
  static const surfaceBase = Color(0xFFF9F7F5);
  static const surfaceLow  = Color(0xFFF2EDE8);
  static const surfaceMid  = Color(0xFFE8E0D8);
  static const surfaceHigh = Color(0xFFDDD4CA);

  // Splash gradient
  static const splashStart  = Color(0xFF0B1D3A);
  static const splashMid    = Color(0xFF0F3460);
  static const splashEnd    = Color(0xFF1A5FA8);
  static const splashAccent = Color(0xFF388BFD);
  static const splashLight  = Color(0xFF56A0FF);

  // Status
  static const success = Color(0xFF22C55E);
  static const error   = Color(0xFFBA1A1A);

  // Gradients
  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end:   Alignment.bottomRight,
    colors: [deep, orange],
  );

  static const splashGradient = LinearGradient(
    begin: Alignment.topLeft,
    end:   Alignment.bottomRight,
    transform: GradientRotation(2.7), // ~155deg
    colors: [splashStart, splashMid, splashEnd],
    stops: [0.0, 0.45, 1.0],
  );

  static const logoGradient = LinearGradient(
    begin: Alignment.topLeft,
    end:   Alignment.bottomRight,
    colors: [splashEnd, splashAccent, splashLight],
    stops: [0.0, 0.6, 1.0],
  );
}
