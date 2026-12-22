import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/adapters.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app.dart';
import 'core/tv_mode.dart';
import 'core/audio_focus.dart';
import 'core/notification_service.dart';
import 'core/web_audio_unlock.dart';
import 'features/settings/data/prefs_repository.dart';
import 'features/settings/presentation/tv_mode_effect.dart';

Future<void> main() async {
  // Flutter framework'ünü başlat ve plugin'lerin hazır olmasını bekle
  WidgetsFlutterBinding.ensureInitialized();
  // TV kumandası: odak her zaman görünür (fare/dokunma ile gizlenmesin).
  if (kTvMode) {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    installTvRemoteFocusStart();
  }
  await Hive.initFlutter();
  await Hive.openBox('web_user_images');
  // Web: don't touch orientation at all. Flutter Web treats the list as a
  // screen lock, and an empty list calls screen.orientation.unlock(), which
  // iOS Safari doesn't have -> startup crash (white screen on iPhone).
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  await configureAudioFocus();

  // SharedPreferences'ı yükle
  final prefs = await SharedPreferences.getInstance();

  // ProviderScope'u hazır SharedPreferences nesnesi ile başlat
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
    ],
  );

  // Sync cached lock-screen widget data without adding any permission.
  await container.read(prefsRepositoryProvider).syncLockWidget();

  // Bildirim servisini de uygulama başlamadan önce başlat
  final notificationService = container.read(notificationServiceProvider);
  await notificationService.init();
  // Bildirim (ve Android 12+ için kesin alarm) izinlerini hemen sor;
  // kullanıcı reddederse namaz vakti alarmları planlanamaz/gösterilemez —
  // bu durum Ayarlar > Bildirimler ekranında ayrıca gösterilir.
  await notificationService.requestPermissions();

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const TvModeEffect(child: WebAudioUnlocker(child: EzanApp())),
    ),
  );
}
