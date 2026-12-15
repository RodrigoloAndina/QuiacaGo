import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../theme/tokens.dart';

class CardonLogo extends StatelessWidget {
  const CardonLogo(
      {super.key, this.size = 40, this.color = BrandColors.primary});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'assets/icons/cardon.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        excludeFromSemantics: true,
      );
}

class LaQuiacaGoWordmark extends StatelessWidget {
  const LaQuiacaGoWordmark({super.key, this.size = 32, this.onDark = false});
  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) => Text.rich(
        const TextSpan(children: [
          TextSpan(text: 'LaQuiaca'),
          TextSpan(text: 'Go', style: TextStyle(color: BrandColors.accent))
        ]),
        semanticsLabel: 'La Quiaca Go',
        style: BrandType.heading(size)
            .copyWith(color: onDark ? BrandColors.card : BrandColors.ink),
      );
}

class BrandSplash extends StatelessWidget {
  const BrandSplash({super.key, required this.role});
  final String role;

  @override
  Widget build(BuildContext context) => BrandScreen(
          child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          builder: (context, opacity, child) =>
              Opacity(opacity: opacity, child: child),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CardonLogo(size: 128),
            const SizedBox(height: BrandSpace.md),
            const LaQuiacaGoWordmark(),
            const SizedBox(height: BrandSpace.sm),
            Text(role, style: BrandType.body(14)),
          ]),
        ),
      ));
}

enum BrandButtonVariant { primary, secondary, ghost, danger }

enum BrandButtonSize { sm, md, lg }

class BrandButton extends StatelessWidget {
  const BrandButton(
      {super.key,
      required this.child,
      required this.onPressed,
      this.variant = BrandButtonVariant.primary,
      this.size = BrandButtonSize.md,
      this.height});
  final Widget child;
  final VoidCallback? onPressed;
  final BrandButtonVariant variant;
  final BrandButtonSize size;
  final double? height;

  static ButtonStyle style(BrandButtonVariant variant, {double height = 52}) {
    final (background, foreground, pressed) = switch (variant) {
      BrandButtonVariant.primary => (
          BrandColors.accent,
          BrandColors.ink,
          BrandColors.accentPressed
        ),
      BrandButtonVariant.secondary => (
          BrandColors.secondary,
          BrandColors.card,
          BrandColors.secondaryPressed
        ),
      BrandButtonVariant.ghost => (
          BrandColors.transparent,
          BrandColors.primaryPressed,
          BrandColors.dangerSoft
        ),
      BrandButtonVariant.danger => (
          BrandColors.danger,
          BrandColors.card,
          BrandColors.dangerPressed
        ),
    };
    return ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(48, height)),
      padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: BrandSpace.md)),
      textStyle:
          WidgetStatePropertyAll(BrandType.body(16, weight: FontWeight.w600)),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled))
          return background.withValues(alpha: background.a * .4);
        return states.contains(WidgetState.pressed) ? pressed : background;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? foreground.withValues(alpha: .4)
              : foreground),
      overlayColor: const WidgetStatePropertyAll(BrandColors.transparent),
      side: variant == BrandButtonVariant.ghost
          ? const WidgetStatePropertyAll(BorderSide(color: BrandColors.border))
          : null,
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandRadius.lg))),
    );
  }

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: onPressed,
        style: style(variant,
            height: height ??
                switch (size) {
                  BrandButtonSize.sm => 44,
                  BrandButtonSize.md => 52,
                  BrandButtonSize.lg => 64,
                }),
        child: child,
      );
}

class BrandCard extends StatelessWidget {
  const BrandCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
            color: BrandColors.card,
            borderRadius: BorderRadius.circular(BrandRadius.lg),
            boxShadow: const [BrandShadow.card]),
        child:
            Padding(padding: const EdgeInsets.all(BrandSpace.md), child: child),
      );
}

class BrandScreen extends StatelessWidget {
  const BrandScreen({super.key, required this.child, this.header});
  final Widget child;
  final PreferredSizeWidget? header;

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: header,
      body: SafeArea(
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: BrandSpace.md),
            child: child),
      ));
}

class BrandHeader extends StatelessWidget implements PreferredSizeWidget {
  const BrandHeader(
      {super.key, required this.title, this.subtitle, this.actions});
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  @override
  Size get preferredSize => Size.fromHeight(subtitle == null ? 56 : 68);

  @override
  Widget build(BuildContext context) => AppBar(
        toolbarHeight: preferredSize.height,
        actions: actions,
        title: subtitle == null
            ? Text(title)
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title),
                Text(subtitle!,
                    style: BrandType.body(14)
                        .copyWith(color: BrandColors.secondary)),
              ]),
      );
}

enum BadgeTone { success, info, warning, danger }

class BrandBadge extends StatelessWidget {
  const BrandBadge(
      {super.key, required this.label, this.tone = BadgeTone.info});
  final String label;
  final BadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final (tint, ink) = switch (tone) {
      BadgeTone.success => (BrandColors.success, BrandColors.successText),
      BadgeTone.info => (BrandColors.secondary, BrandColors.secondaryPressed),
      BadgeTone.warning => (BrandColors.warning, BrandColors.warningText),
      BadgeTone.danger => (BrandColors.danger, BrandColors.dangerText),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
          color: tint.withValues(alpha: .15),
          borderRadius: BorderRadius.circular(BrandRadius.pill)),
      child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: BrandSpace.compact, vertical: BrandSpace.xs),
          child: Text(label,
              style: BrandType.body(12, weight: FontWeight.w600)
                  .copyWith(color: ink))),
    );
  }
}

class BrandAvatar extends StatelessWidget {
  const BrandAvatar(
      {super.key, this.verified = false, this.size = 48, this.image});
  final bool verified;
  final double size;
  final ImageProvider? image;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: verified
                ? Border.all(color: BrandColors.secondary, width: 2)
                : null),
        child: CircleAvatar(
            radius: size / 2,
            backgroundImage: image,
            backgroundColor: BrandColors.secondarySoft,
            foregroundColor: BrandColors.secondary,
            child:
                image == null ? const Icon(LucideIcons.user, size: 24) : null),
      );
}

class RatingStars extends StatelessWidget {
  const RatingStars({super.key, required this.value});
  final num value;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$value de 5 estrellas',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 5; i++)
            Stack(children: [
              const Icon(LucideIcons.star, size: 20, color: BrandColors.border),
              ClipRect(
                child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: (value - i).clamp(0, 1).toDouble(),
                    child: const Icon(LucideIcons.star,
                        size: 20, color: BrandColors.accent)),
              ),
            ]),
        ]),
      );
}

enum MapMarkerType { driver, user, pickup, dropoff }

class BrandMapMarker extends StatelessWidget {
  const BrandMapMarker({super.key, required this.type});
  final MapMarkerType type;

  @override
  Widget build(BuildContext context) {
    final color = switch (type) {
      MapMarkerType.driver => BrandColors.accent,
      MapMarkerType.user => BrandColors.secondary,
      MapMarkerType.pickup => BrandColors.success,
      MapMarkerType.dropoff => BrandColors.primary,
    };
    if (type == MapMarkerType.dropoff)
      return Icon(LucideIcons.mapPin, color: color, size: 24);
    final driver = type == MapMarkerType.driver;
    return Center(
        child: Container(
      width: driver ? 36 : 14,
      height: driver ? 36 : 14,
      decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: BrandColors.card),
          boxShadow: const [BrandShadow.card]),
      child: driver
          ? const Center(child: CardonLogo(size: 24, color: BrandColors.ink))
          : null,
    ));
  }
}
