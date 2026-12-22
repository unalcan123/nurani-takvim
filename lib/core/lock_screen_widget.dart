import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../features/locations/data/models.dart';

/// Android only; a private snapshot for the standard system AppWidget.
class LockScreenWidgetBridge {
  static const _channel = MethodChannel('com.tvaap/lock_widget');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> sync({
    required SavedLocation? location,
    required List<Vakit>? rows,
    required bool showAyet,
  }) async {
    if (!supported) return false;
    try {
      final result = await _channel.invokeMethod<bool>('sync', jsonEncode({
        'location': location?.ilce.ilceAdi ?? '',
        'rows': rows?.map((row) => row.toJson()).toList() ?? [],
        'showAyet': showAyet,
      }));
      return result == true;
    } catch (error) {
      // The widget must never prevent prayer times or other features from working.
      debugPrint('Kilit ekranı veri eşitleme: $error');
      return false;
    }
  }
}
