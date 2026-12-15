import 'package:flutter/material.dart';

abstract final class BrandColors {
  static const primary = Color(0xFFC84B31);
  static const primaryPressed = Color(0xFFA83A24);
  static const secondary = Color(0xFF2C5F7C);
  static const secondarySoft = Color(0xFFE6EEF3);
  static const accent = Color(0xFFF4B942);
  static const accentPressed = Color(0xFFD99F2E);
  static const ink = Color(0xFF2E2E2E);
  static const inkSoft = Color(0xFF5C5C5C);
  static const inkMuted = Color(0xFF8A8A8A);
  static const surface = Color(0xFFF7F5F0);
  static const card = Color(0xFFFFFFFF);
  static const border = Color(0xFFE5E1D8);
  static const success = Color(0xFF3A7D44);
  static const warning = Color(0xFFE08A1E);
  static const danger = Color(0xFFB93A2E);
  static const info = secondary;
  static const overlay = Color(0x8C2E2E2E);

  // Darker partners for small text and pressed controls.
  static const secondaryPressed = Color(0xFF21485E);
  static const dangerPressed = Color(0xFF912B22);
  static const successText = Color(0xFF2C6134);
  static const warningText = Color(0xFF764303);
  static const dangerText = Color(0xFF912B22);
  static const successSoft = Color(0xFFE1ECE2);
  static const warningSoft = Color(0xFFFAEDD9);
  static const dangerSoft = Color(0xFFF5E1DF);
  static const transparent = Colors.transparent;
}

abstract final class BrandSpace {
  static const xs = 4.0, sm = 8.0, compact = 12.0, md = 16.0;
  static const comfortable = 20.0, section = 24.0, lg = 32.0;
  static const xl = 40.0, xxl = 48.0;
}

abstract final class BrandRadius {
  static const sm = 8.0, md = 12.0, lg = 16.0, xl = 20.0, pill = 999.0;
}

abstract final class BrandShadow {
  static const card =
      BoxShadow(color: Color(0x0F000000), blurRadius: 8, offset: Offset(0, 2));
  static const floating =
      BoxShadow(color: Color(0x1F000000), blurRadius: 16, offset: Offset(0, 2));
}

abstract final class BrandType {
  static const bodyFont = 'Inter';
  static const headingFont = 'Montserrat';
  static const scale = [12.0, 14.0, 16.0, 18.0, 20.0, 24.0, 32.0];

  static TextStyle body(double size, {FontWeight weight = FontWeight.w400}) =>
      TextStyle(
          fontFamily: bodyFont,
          fontSize: size,
          height: 1.4,
          letterSpacing: 0,
          fontWeight: weight);

  static TextStyle heading(double size,
          {FontWeight weight = FontWeight.w700}) =>
      TextStyle(
          fontFamily: headingFont,
          fontSize: size,
          height: 1.2,
          letterSpacing: -size * .01,
          fontWeight: weight);
}
