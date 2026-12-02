import 'package:flutter/material.dart';
import 'package:vnt_app/src/rust/api/vnt_api.dart';
import 'package:vnt_app/theme/app_theme_tokens.dart';

String mobileRouteLatency(RustRoute? route) {
  final delay = route?.rt ?? 0;
  return delay > 0 && delay < 9999 ? '$delay ms' : '—';
}

class MobileRouteBadge extends StatelessWidget {
  const MobileRouteBadge(this.route, {super.key, this.detailed = false});

  final RustRoute? route;
  final bool detailed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.themeTokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final direct = route?.metric == 1;
    final known = route != null;
    final text = !known
        ? '—'
        : direct
            ? (detailed ? 'P2P 直连' : 'P2P')
            : '中继';
    final color = !known
        ? tokens.textSecondary
        : direct
            ? (dark ? const Color(0xFF9BE0CF) : const Color(0xFF09655D))
            : (dark ? const Color(0xFFEFC787) : const Color(0xFF825617));
    final fill = !known
        ? tokens.surfaceMuted
        : direct
            ? (dark ? const Color(0xFF233D36) : const Color(0xFFE1F3EE))
            : (dark ? const Color(0xFF3E3428) : const Color(0xFFF8EEDB));
    return DecoratedBox(
      decoration:
          BoxDecoration(color: fill, borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(text,
            maxLines: 1,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      ),
    );
  }
}
