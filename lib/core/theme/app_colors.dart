import 'tokens.dart';
export 'tokens.dart';

/// Semantic aliases used by the shared trip and account flows.
abstract final class AppColors {
  static const primary = BrandColors.primary;
  static const primaryDark = BrandColors.primaryPressed;
  static const primaryLight = BrandColors.dangerSoft;
  static const primaryContainer = BrandColors.primaryPressed;
  static const onPrimary = BrandColors.card;
  static const textOnPrimary = BrandColors.card;
  static const primaryFixedDim = BrandColors.border;
  static const secondary = BrandColors.secondary;
  static const secondaryContainer = BrandColors.secondarySoft;
  static const secondaryFixed = BrandColors.secondarySoft;
  static const onSecondaryContainer = BrandColors.secondaryPressed;
  static const accent = BrandColors.accent;
  static const tertiary = BrandColors.inkSoft;
  static const tertiaryFixed = BrandColors.warningSoft;
  static const background = BrandColors.surface;
  static const backgroundLight = BrandColors.surface;
  static const surface = BrandColors.surface;
  static const surfaceLight = BrandColors.card;
  static const surfaceContainerLow = BrandColors.surface;
  static const surfaceContainer = BrandColors.surface;
  static const surfaceContainerHigh = BrandColors.border;
  static const surfaceContainerHighest = BrandColors.border;
  static const border = BrandColors.border;
  static const onSurface = BrandColors.ink;
  static const onSurfaceVariant = BrandColors.inkSoft;
  static const outline = BrandColors.inkSoft;
  static const outlineVariant = BrandColors.border;
  static const textPrimary = BrandColors.ink;
  static const textSecondary = BrandColors.inkSoft;
  static const textMuted = BrandColors.inkSoft;
  static const statusAvailable = BrandColors.success;
  static const statusPending = BrandColors.warningText;
  static const statusCancelled = BrandColors.danger;
  static const statusRejected = BrandColors.danger;
  static const statusOnTrip = BrandColors.info;
  static const badgeCancelledBackground = BrandColors.dangerSoft;
  static const codeBoxBackground = BrandColors.secondarySoft;
}
