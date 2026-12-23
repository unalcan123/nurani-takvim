import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../features/locations/data/location_providers.dart';
import '../features/locations/data/models.dart';
import '../features/locations/presentation/district_page.dart';
import '../features/settings/data/prefs_repository.dart';
import 'prayer_alarm_coordinator.dart' show rootNavigatorKey;
import 'tv_mode.dart';

const autoLocationEnabledKey = 'auto_location_enabled_v1';
const _lastLatKey = 'auto_location_last_lat';
const _lastLonKey = 'auto_location_last_lon';

/// "Otomatik konum": on by default, switchable in Settings > Konum.
final autoLocationEnabledProvider = StateProvider<bool>(
  (ref) => ref.watch(sharedPrefsProvider).getBool(autoLocationEnabledKey) ?? true,
);

final autoLocationUpdaterProvider = Provider<AutoLocationUpdater>((ref) {
  final updater = AutoLocationUpdater(ref);
  ref.onDispose(updater.dispose);
  return updater;
});

/// Follows the user to a new city: on app start and every time the app comes
/// back to the foreground it reads the position (only if location permission
/// was already granted — it never prompts by itself) and, when the district
/// changed, switches to it and says so with an undo action.
///
/// Nothing is guessed: if only the city matches, the user is asked to pick
/// the district. Moves under [_minMoveMeters] cost no network request.
class AutoLocationUpdater with WidgetsBindingObserver {
  AutoLocationUpdater(this._ref);

  final Ref _ref;
  static const _minInterval = Duration(minutes: 15);
  static const _minMoveMeters = 3000.0;

  bool _started = false;
  bool _running = false;
  DateTime? _lastRun;

  bool get _supported => !kTvMode;

  void start() {
    if (_started || !_supported) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    check();
  }

  void dispose() {
    if (_started) WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) check();
  }

  /// [force] skips the 15-minute throttle and the "barely moved" shortcut
  /// (used right after the user turns the setting on).
  Future<void> check({bool force = false}) async {
    if (!_supported || _running) return;
    if (!_ref.read(autoLocationEnabledProvider)) return;
    final now = DateTime.now();
    if (!force && _lastRun != null && now.difference(_lastRun!) < _minInterval) return;
    _running = true;
    _lastRun = now;
    try {
      await _run(force);
    } catch (e) {
      // Silent by design: the user can always pick a location by hand.
      debugPrint('Otomatik konum: $e');
    } finally {
      _running = false;
    }
  }

  Future<void> _run(bool force) async {
    if (!await Geolocator.isLocationServiceEnabled()) return;
    final permission = await Geolocator.checkPermission();
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      return;
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 20),
      ),
    );

    final prefs = _ref.read(sharedPrefsProvider);
    final repo = _ref.read(prefsRepositoryProvider);
    final recent = repo.getRecentLocations();
    final current = recent.isEmpty ? null : recent.first;
    final lastLat = prefs.getDouble(_lastLatKey);
    final lastLon = prefs.getDouble(_lastLonKey);
    if (!force && current != null && lastLat != null && lastLon != null &&
        Geolocator.distanceBetween(lastLat, lastLon, position.latitude, position.longitude) <
            _minMoveMeters) {
      return;
    }

    final result = await _ref
        .read(autoLocationServiceProvider)
        .detectAt(position.latitude, position.longitude);
    // Only remember the point once it has been looked up successfully.
    await prefs.setDouble(_lastLatKey, position.latitude);
    await prefs.setDouble(_lastLonKey, position.longitude);

    final sehir = result.sehir;
    final ilce = result.ilce;
    if (sehir == null) return;

    if (ilce == null) {
      if (current?.sehir.sehirId == sehir.sehirId) return;
      _snack(
        '${sehir.sehirAdi} bölgesindesiniz. İlçenizi seçin.',
        actionLabel: 'Seç',
        onAction: () => rootNavigatorKey.currentState?.push(MaterialPageRoute(
          builder: (_) => DistrictPage(ulke: result.ulke, sehir: sehir),
        )),
      );
      return;
    }

    if (current?.ilce.ilceId == ilce.ilceId) return;

    final saved = SavedLocation(ulke: result.ulke, sehir: sehir, ilce: ilce);
    await _apply(saved);
    _snack(
      'Konum güncellendi: ${ilce.ilceAdi}, ${sehir.sehirAdi}',
      actionLabel: current == null ? null : 'Geri al',
      onAction: current == null ? null : () => _apply(current),
    );
  }

  Future<void> _apply(SavedLocation location) async {
    await _ref.read(prefsRepositoryProvider).addRecentLocation(location);
    // Everything that reads the current location (home page, alarm
    // scheduling, daily content) watches this provider: rebuild them.
    _ref.invalidate(prefsRepositoryProvider);
  }

  void _snack(String message, {String? actionLabel, VoidCallback? onAction}) {
    final context = rootNavigatorKey.currentContext;
    if (context == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 6),
      action: actionLabel == null || onAction == null
          ? null
          : SnackBarAction(label: actionLabel, onPressed: onAction),
    ));
  }
}
