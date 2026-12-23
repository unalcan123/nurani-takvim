import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../theme.dart';
import '../../settings/data/prefs_repository.dart';

// v2: the large countdown is the default again; the old v1 key defaulted to compact.
const webCompactPrayerKey = 'web_compact_prayer_v2';

/// Local preference only, so users can return to the original large countdown.
final webCompactPrayerProvider = StateProvider<bool>(
  (ref) => ref.watch(sharedPrefsProvider).getBool(webCompactPrayerKey) ?? false,
);

class WebCompactPrayerPanel extends StatelessWidget {
  const WebCompactPrayerPanel({
    super.key,
    required this.next,
    required this.now,
    required this.unavailable,
  });

  final ({String name, DateTime time})? next;
  final DateTime now;
  final String unavailable;

  static String _two(int value) => value.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final prayer = next;
    final difference = prayer?.time.difference(now) ?? Duration.zero;
    final seconds = difference.isNegative ? 0 : difference.inSeconds;
    final remaining = '${_two(seconds ~/ 3600)}:${_two(seconds ~/ 60 % 60)}:${_two(seconds % 60)}';
    final ink = dashboardInk(brightness);
    final muted = dashboardMuted(brightness);
    return Container(
      key: const ValueKey('home-mini-countdown'),
      decoration: BoxDecoration(
        color: dashboardCardGreen(brightness),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: dashboardBorder(brightness)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Center(
        child: prayer == null
            ? Text(unavailable, textAlign: TextAlign.center, maxLines: 2,
                overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 14))
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${prayer.name} ${_two(prayer.time.hour)}:${_two(prayer.time.minute)}',
                        style: TextStyle(color: ink, fontSize: 19, fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()])),
                    Text('$remaining kaldı',
                        style: TextStyle(color: muted, fontSize: 15, fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()])),
                  ],
                ),
              ),
      ),
    );
  }
}
