import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';

class AppText {
  AppText._();

  // Use google_fonts — no font files needed, auto-downloaded
  static TextStyle splashWordmark = GoogleFonts.plusJakartaSans(
    fontWeight:    FontWeight.w900,
    fontSize:      48,
    color:         Colors.white,
    letterSpacing: -1.5,
    height:        1.0,
  );

  static TextStyle headline = GoogleFonts.plusJakartaSans(
    fontWeight:    FontWeight.w900,
    fontSize:      38,
    color:         AppColors.dark,
    letterSpacing: -1.2,
    height:        1.05,
  );

  static TextStyle title = GoogleFonts.plusJakartaSans(
    fontWeight:    FontWeight.w800,
    fontSize:      22,
    color:         AppColors.dark,
    letterSpacing: -0.5,
  );

  static TextStyle label = GoogleFonts.manrope(
    fontWeight:    FontWeight.w700,
    fontSize:      11,
    color:         AppColors.muted,
    letterSpacing: 1.2,
  );

  static TextStyle bodyMd = GoogleFonts.manrope(
    fontWeight: FontWeight.w500,
    fontSize:   14,
    color:      AppColors.muted,
    height:     1.5,
  );

  static TextStyle bodySm = GoogleFonts.manrope(
    fontWeight: FontWeight.w500,
    fontSize:   12,
    color:      AppColors.muted,
  );

  static TextStyle price = GoogleFonts.plusJakartaSans(
    fontWeight:    FontWeight.w900,
    fontSize:      26,
    color:         AppColors.orange,
    letterSpacing: -0.5,
  );

  static TextStyle chip = GoogleFonts.plusJakartaSans(
    fontWeight: FontWeight.w700,
    fontSize:   12,
    color:      AppColors.dark,
  );

  static TextStyle input = GoogleFonts.manrope(
    fontWeight: FontWeight.w600,
    fontSize:   16,
    color:      AppColors.dark,
  );

  static TextStyle nav = GoogleFonts.manrope(
    fontWeight: FontWeight.w600,
    fontSize:   10.5,
  );

  // Keep these string accessors for places that need fontFamily by name
  static final String display = GoogleFonts.plusJakartaSans().fontFamily!;
  static final String body    = GoogleFonts.manrope().fontFamily!;
}
