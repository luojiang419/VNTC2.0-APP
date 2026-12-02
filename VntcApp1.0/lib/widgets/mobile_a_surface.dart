import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:vnt_app/theme/app_theme_tokens.dart';

const _aTransition = Cubic(.22, 1, .36, 1);

Future<T?> showMobileASheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double maxWidth = 460,
  double? top,
  double? right,
  double bottom = 12,
  Rect? revealFrom,
}) async {
  final route = RawDialogRoute<T>(
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260),
    pageBuilder: (routeContext, animation, secondaryAnimation) {
      final media = MediaQuery.of(routeContext);
      final safe = media.viewPadding;
      final start = EdgeInsets.fromLTRB(
        safe.left + 12,
        top ?? safe.top + 12,
        right ?? safe.right + 12,
        (media.viewInsets.bottom > safe.bottom
                ? media.viewInsets.bottom
                : safe.bottom) +
            bottom,
      );
      final alignment = right != null
          ? Alignment.topRight
          : top != null
              ? Alignment.topCenter
              : Alignment.center;
      return Padding(
          padding: start,
          child: Align(
            alignment: alignment,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: SizedBox(
                width: double.infinity,
                height: revealFrom == null ? null : double.infinity,
                child: AnimatedBuilder(
                  animation: animation,
                  child: Builder(builder: builder),
                  builder: (context, child) {
                    final value = _aTransition.transform(animation.value);
                    if (revealFrom case final origin?) {
                      return Opacity(
                          opacity: value,
                          child: ClipRRect(
                            clipper: _MobileGroupReveal(
                                progress: value,
                                origin: origin
                                    .shift(Offset(-start.left, -start.top))),
                            child: child,
                          ));
                    }
                    final closed = 1 - value;
                    return Opacity(
                        opacity: value,
                        child: Transform.translate(
                          offset: Offset(0, closed * (right == null ? 8 : -6)),
                          child: Transform.scale(
                              alignment: alignment,
                              scale: 1 - closed * (right == null ? .06 : .04),
                              child: child),
                        ));
                  },
                ),
              ),
            ),
          ));
    },
    transitionBuilder: (context, animation, _, child) => Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
            child: AnimatedBuilder(
                animation: animation,
                builder: (context, _) {
                  final value = _aTransition.transform(animation.value);
                  final dim = Theme.of(context).brightness == Brightness.dark
                      ? const Color(0x77000000)
                      : const Color(0x24101716);
                  return ClipRect(
                      child: BackdropFilter(
                    filter:
                        ImageFilter.blur(sigmaX: value * 6, sigmaY: value * 6),
                    child:
                        ColoredBox(color: dim.withValues(alpha: dim.a * value)),
                  ));
                })),
        child,
      ],
    ),
  );
  final result = await Navigator.of(context, rootNavigator: true).push(route);
  await route.completed;
  return result;
}

class _MobileGroupReveal extends CustomClipper<RRect> {
  const _MobileGroupReveal({required this.progress, required this.origin});

  final double progress;
  final Rect origin;

  @override
  RRect getClip(Size size) {
    final end = Offset.zero & size;
    final start = origin.intersect(end);
    final rect = Rect.lerp(
        start.isEmpty
            ? Rect.fromLTWH(0, size.height - 1, size.width, 1)
            : start,
        end,
        progress)!;
    return RRect.fromRectAndRadius(rect, const Radius.circular(16));
  }

  @override
  bool shouldReclip(_MobileGroupReveal oldClipper) =>
      progress != oldClipper.progress || origin != oldClipper.origin;
}

class MobileASheet extends StatelessWidget {
  const MobileASheet({
    super.key,
    required this.title,
    required this.child,
    this.footer,
    this.expand = false,
    this.radius = 18,
  });

  final String title;
  final Widget child;
  final Widget? footer;
  final bool expand;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tokens = context.themeTokens;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final fieldBorder = OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: tokens.outline));
    return Theme(
        data: theme.copyWith(
          colorScheme: theme.colorScheme.copyWith(
            primary: dark ? const Color(0xFFD7D7D7) : const Color(0xFF087C73),
            onPrimary: dark ? const Color(0xFF181818) : Colors.white,
            secondaryContainer:
                dark ? tokens.surfaceMuted : const Color(0xFF08786E),
            onSecondaryContainer: dark ? tokens.textPrimary : Colors.white,
          ),
          inputDecorationTheme: theme.inputDecorationTheme.copyWith(
            filled: true,
            fillColor: tokens.canvas,
            border: fieldBorder,
            enabledBorder: fieldBorder,
          ),
          filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
            backgroundColor:
                dark ? const Color(0xFFE8E8E8) : const Color(0xFF087F73),
            foregroundColor: dark ? const Color(0xFF181818) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          )),
        ),
        child: Material(
          elevation: 8,
          shadowColor: tokens.shadow,
          color: tokens.surfaceRaised,
          surfaceTintColor: Colors.transparent,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(color: tokens.outline),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: Column(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ]),
                Flexible(
                    fit: expand ? FlexFit.tight : FlexFit.loose, child: child),
                if (footer != null) ...[const SizedBox(height: 8), footer!],
              ],
            ),
          ),
        ));
  }
}

class MobileAHeader extends StatelessWidget {
  const MobileAHeader(
      {super.key, required this.title, required this.icon, this.options});

  final String title;
  final IconData icon;
  final Widget? options;

  @override
  Widget build(BuildContext context) {
    final tokens = context.themeTokens;
    return Row(children: [
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: tokens.surfaceMuted,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, size: 20),
      ),
      const SizedBox(width: 8),
      Expanded(
          child: Text(title,
              style:
                  const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
      if (options != null) options!,
    ]);
  }
}
