import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvaap_clean/features/dashboard/presentation/web_compact_prayer_panel.dart';

void main() {
  testWidgets('compact prayer panel renders correct next time and live remaining time', (tester) async {
    final next = (name: 'İmsak', time: DateTime(2026, 12, 24, 6, 43));
    Future<void> render(DateTime now) => tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(width: 220, height: 70,
        child: WebCompactPrayerPanel(next: next, now: now, unavailable: 'Bekleniyor'),
      ))),
    ));
    await render(DateTime(2026, 12, 24, 0, 25, 8));
    expect(find.text('İmsak 06:43'), findsOneWidget);
    expect(find.text('06:17:52 kaldı'), findsOneWidget);
    await render(DateTime(2026, 12, 24, 0, 25, 9));
    expect(find.text('06:17:51 kaldı'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact panel does not invent an unavailable time', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(
      width: 220, height: 70,
      child: WebCompactPrayerPanel(next: null, now: DateTime(2026, 12, 23, 23),
        unavailable: 'Yarının vakitleri bekleniyor'),
    )))));
    expect(find.text('Yarının vakitleri bekleniyor'), findsOneWidget);
    expect(find.textContaining('kaldı'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
