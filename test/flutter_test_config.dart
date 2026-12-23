import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs around every test file. Saving a location or prayer times also syncs
/// the Android lock-screen widget and awaits its reply. Without a mock that
/// message goes to the real engine, whose answer never arrives inside
/// `testWidgets`, so the test hangs until it times out.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.tvaap/lock_widget'), (_) async => true);
  });
  await testMain();
}
