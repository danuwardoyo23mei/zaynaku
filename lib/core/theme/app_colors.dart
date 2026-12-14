import 'package:flutter/material.dart';

/// Eye-Comfort color tokens calibrated for financial clarity and low glare.
abstract final class AppColors {
  // Light Mode (Warm Paper / Alabaster)
  static const Color lightBackground = Color(0xFFF7F8F5);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceVariant = Color(0xFFEEF1EC);
  static const Color lightBorder = Color(0xFFE4E8E1);
  static const Color lightTextPrimary = Color(0xFF1E2923);
  static const Color lightTextSecondary = Color(0xFF5B6961);

  // Dark Mode (OLED-Friendly Soft Slate)
  static const Color darkBackground = Color(0xFF121715);
  static const Color darkSurface = Color(0xFF1B221F);
  static const Color darkSurfaceVariant = Color(0xFF232C28);
  static const Color darkBorder = Color(0xFF2A3430);
  static const Color darkTextPrimary = Color(0xFFE6ECE8);
  static const Color darkTextSecondary = Color(0xFFA0ADA6);

  // Brand & Semantic Colors (Soft, non-glaring)
  static const Color primarySage = Color(0xFF2E6F5E);
  static const Color primarySageLight = Color(0xFF4F9A86);
  static const Color primarySageSoft = Color(0xFFE2F0EB);
  static const Color primarySageSoftDark = Color(0xFF1F3831);

  // Budget & Cashflow Semantic States
  static const Color safeGreen = Color(0xFF2E6F5E);
  static const Color warningAmber = Color(0xFFC98A2C);
  static const Color overTerracotta = Color(0xFFC86D51);

  // Priority Tiers (P1 Wajib, P2 Penting, P3 Fleksibel)
  static const Color priority1 = Color(0xFF2E6F5E);
  static const Color priority2 = Color(0xFF4A7C9B);
  static const Color priority3 = Color(0xFF8A79A8);
}
