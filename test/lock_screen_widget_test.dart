import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvaap_clean/core/lock_screen_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.tvaap/lock_widget');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('Android without a selected location syncs empty, non-guessed data', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    MethodCall? sent;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent = call;
      return true;
    });

    final ok = await LockScreenWidgetBridge.sync(
      location: null, rows: null, showAyet: false,
    );
    expect(ok, true);
    expect(sent?.method, 'sync');
    final payload = jsonDecode(sent!.arguments as String) as Map<String, dynamic>;
    expect(payload['location'], '');
    expect(payload['rows'], isEmpty);
    expect(payload['showAyet'], false);
  });

  test('non-Android does not call the Android widget channel', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    var called = false;
    messenger.setMockMethodCallHandler(channel, (_) async {
      called = true;
      return true;
    });
    final ok = await LockScreenWidgetBridge.sync(
      location: null, rows: null, showAyet: true,
    );
    expect(ok, false);
    expect(called, false);
  });

  test('platform failure does not propagate to prayer data persistence', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'test');
    });
    final ok = await LockScreenWidgetBridge.sync(
      location: null, rows: null, showAyet: true,
    );
    expect(ok, false);
  });
}
