import 'package:flutter/material.dart';

/// Bright, cheerful, and eye-friendly color tokens for Zaynaku family finance.
abstract final class AppColors {
  // Light Mode (Warm Sunny Cream & Crisp White)
  static const Color lightBackground = Color(0xFFFFFCF5);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceVariant = Color(0xFFF1F8F4);
  static const Color lightBorder = Color(0xFFE1EDE6);
  static const Color lightTextPrimary = Color(0xFF162824);
  static const Color lightTextSecondary = Color(0xFF536963);

  // Dark Mode (Kept legible if explicitly selected, never forced on bright default)
  static const Color darkBackground = Color(0xFF151C1A);
  static const Color darkSurface = Color(0xFF1E2724);
  static const Color darkSurfaceVariant = Color(0xFF27332F);
  static const Color darkBorder = Color(0xFF33423D);
  static const Color darkTextPrimary = Color(0xFFF0F6F3);
  static const Color darkTextSecondary = Color(0xFFB4C4BD);

  // Brand & Playful Accents (Emerald Mint + Lion Gold)
  static const Color primarySage = Color(0xFF0D9F6E);
  static const Color primarySageLight = Color(0xFF34D399);
  static const Color primarySageSoft = Color(0xFFDDF7EC);
  static const Color primarySageSoftDark = Color(0xFF193C31);

  static const Color sunnyGold = Color(0xFFF59E0B);
  static const Color sunnyGoldSoft = Color(0xFFFEF3C7);
  static const Color funCoral = Color(0xFFEF5D5D);
  static const Color funPurple = Color(0xFF7C5DFA);
  static const Color skyBlue = Color(0xFF2B8CEE);

  // Budget & Cashflow Semantic States
  static const Color safeGreen = Color(0xFF0D9F6E);
  static const Color warningAmber = Color(0xFFE08B1A);
  static const Color overTerracotta = Color(0xFFE05248);

  // Priority Tiers (P1 Wajib, P2 Penting, P3 Fleksibel)
  static const Color priority1 = Color(0xFF0D9F6E);
  static const Color priority2 = Color(0xFF2B8CEE);
  static const Color priority3 = Color(0xFF7C5DFA);

  // Funding Source Colors
  static const Color cashGreen = Color(0xFF10B981);
  static const Color ewalletPurple = Color(0xFF8B5CF6);
  static const Color bankBlue = Color(0xFF2563EB);
}
