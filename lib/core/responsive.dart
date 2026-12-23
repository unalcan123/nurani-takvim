import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Logical-pixel shortest-side threshold below which the UI is treated as a
/// phone rather than a tablet/desktop. Matches the 600dp breakpoint already
/// used ad hoc elsewhere in the app (e.g. `prayer_sound_section.dart`).
const double kPhoneBreakpoint = 600;

/// Phone vs. tablet/desktop, robust to rotation: a phone's shortest side
/// stays roughly constant whether held portrait or landscape, while using
/// raw width alone would misclassify a landscape phone as a tablet.
bool isPhoneSize(Size size) => size.shortestSide < kPhoneBreakpoint;

/// Whether [window] is showing on a phone although it may be wider than
/// [kPhoneBreakpoint] logical pixels: Chrome's page zoom and "desktop site"
/// mode report 768-980px on a phone.
///
/// The window alone is not enough. Chrome's address bar plus its bottom
/// toolbar bring a 384x832 phone down to 1.64 tall, which is a tablet's
/// shape, so the physical screen (which no toolbar changes) decides too.
bool isPhoneShaped(Size window, Size screen, {required bool mobileOs}) {
  if (window.isEmpty) return false;
  final windowRatio = window.longestSide / window.shortestSide;
  if (windowRatio >= 1.75) return true;
  // The web engine reads the screen size once at startup, so an unfolded
  // foldable can still report its narrow cover screen: a nearly square
  // window is never a phone.
  if (screen.isEmpty || windowRatio < 1.3) return false;
  final screenRatio = screen.longestSide / screen.shortestSide;
  // Tablets are at most 1.67. "Desktop site" hides the mobile OS; there only
  // an upright screen taller than any monitor (16:9 = 1.78) counts.
  return mobileOs
      ? screenRatio >= 1.75
      : screen.height > screen.width && screenRatio >= 1.9;
}

/// [isPhoneShaped] for [window] on the screen [context] is shown on.
bool isPhoneShapedContext(BuildContext context, Size window) => isPhoneShaped(
      window,
      View.of(context).display.size,
      mobileOs: defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS,
    );

bool isPhoneContext(BuildContext context) =>
    isPhoneSize(MediaQuery.sizeOf(context));

/// Returns [normal] unless the current context is phone-sized, in which case
/// [phoneMin] is used if it is larger — never shrinks below what the caller
/// intended and never changes tablet/web sizing.
double phoneFont(BuildContext context, double normal, double phoneMin) =>
    isPhoneContext(context) && phoneMin > normal ? phoneMin : normal;

/// Raises [style]'s fontSize to at least [minSize]; leaves it untouched if
/// it is already at or above that size, or if [style] is null.
TextStyle? withMinFontSize(TextStyle? style, double minSize) {
  if (style == null) return style;
  final size = style.fontSize;
  if (size != null && size >= minSize) return style;
  return style.copyWith(fontSize: minSize);
}

/// A copy of [base] with every named style floored to phone-readable
/// minimums (secondary/label text >=14, primary/title text >=16-18).
/// Sizes already at or above the floor are left untouched, so this only
/// ever affects phone-sized layouts where it is applied conditionally.
TextTheme phoneTextTheme(TextTheme base) => base.copyWith(
      displayLarge: withMinFontSize(base.displayLarge, 28),
      displayMedium: withMinFontSize(base.displayMedium, 24),
      displaySmall: withMinFontSize(base.displaySmall, 20),
      headlineLarge: withMinFontSize(base.headlineLarge, 22),
      headlineMedium: withMinFontSize(base.headlineMedium, 20),
      headlineSmall: withMinFontSize(base.headlineSmall, 18),
      titleLarge: withMinFontSize(base.titleLarge, 18),
      titleMedium: withMinFontSize(base.titleMedium, 16),
      titleSmall: withMinFontSize(base.titleSmall, 14),
      bodyLarge: withMinFontSize(base.bodyLarge, 16),
      bodyMedium: withMinFontSize(base.bodyMedium, 14),
      bodySmall: withMinFontSize(base.bodySmall, 14),
      labelLarge: withMinFontSize(base.labelLarge, 14),
      labelMedium: withMinFontSize(base.labelMedium, 14),
      labelSmall: withMinFontSize(base.labelSmall, 14),
    );

/// Minimum logical-pixel side for a comfortably tappable control.
const double kMinTapTarget = 48.0;
