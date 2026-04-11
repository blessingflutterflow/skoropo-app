import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';

class AppTheme {
  AppTheme._();

  static ThemeData get theme => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor:  AppColors.orange,
      surface:    AppColors.surfaceBase,
      brightness: Brightness.light,
    ),
    scaffoldBackgroundColor: AppColors.surfaceBase,
    textTheme: GoogleFonts.manropeTextTheme(),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation:       0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      titleTextStyle: GoogleFonts.plusJakartaSans(
        fontWeight:    FontWeight.w800,
        fontSize:      18,
        color:         AppColors.dark,
        letterSpacing: -0.3,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.orange,
        foregroundColor: Colors.white,
        elevation:       0,
        shadowColor:     Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: GoogleFonts.plusJakartaSans(
          fontWeight:    FontWeight.w800,
          fontSize:      16,
          letterSpacing: -0.2,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled:    true,
      fillColor: AppColors.surfaceLow,
      border:    OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide:   BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide:   BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide:   const BorderSide(color: AppColors.orange, width: 1.5),
      ),
      hintStyle: GoogleFonts.manrope(
        fontWeight: FontWeight.w500,
        color:      const Color(0xFFB8A99A),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    ),
  );
}
