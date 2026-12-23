import 'core/auto_location_updater.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/bg_music_service.dart';
import 'core/responsive.dart';
import 'core/tv_mode.dart';
import 'core/prayer_alarm_coordinator.dart';
import 'core/prayer_alarm_watcher.dart';
import 'features/dashboard/presentation/app_shell.dart';
import 'features/settings/data/prefs_repository.dart';
import 'features/settings/presentation/alert_settings_controller.dart';
import 'features/settings/presentation/mode_controller.dart';
import 'features/settings/presentation/theme_controller.dart';
import 'features/times/presentation/times_page.dart';
import 'theme.dart';

/// ✅ Ana uygulama widget'ı — müzik servisi burada başlatılır
class EzanApp extends ConsumerStatefulWidget {
  const EzanApp({super.key});

  @override
  ConsumerState<EzanApp> createState() => _EzanAppState();
}

class _EzanAppState extends ConsumerState<EzanApp> {
  @override
  void initState() {
    super.initState();
    // Müzik servisini uygulama başlar başlamaz başlat
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(bgMusicServiceProvider).init();
      ref.read(prayerAlarmCoordinatorProvider).handleInitialNotificationLaunch();
      // Follow the user to a new city (only with permission already given).
      ref.read(autoLocationUpdaterProvider).start();
    });
  }

  @override
  Widget build(BuildContext context) {
    final recentLocations =
        ref.watch(prefsRepositoryProvider).getRecentLocations();
    final lastLocation =
        recentLocations.isNotEmpty ? recentLocations.first : null;

    final themeMode = ref.watch(themeProvider);
    final isMuted = ref.watch(bgMusicMutedProvider);
    final settings = ref.watch(alertSettingsProvider);
    final appMode = ref.watch(modeProvider);

    // TV Modu: mevcut kiosk ekranı (yalnızca bir konum seçiliyken anlamlı).
    // Normal mod: yeni "Nurani Takvim" dashboard'u — konum olmasa da açılır.
    final homePage = appMode == AppMode.tv && lastLocation != null
        ? TimesPage(
            ulke: lastLocation.ulke,
            sehir: lastLocation.sehir,
            ilce: lastLocation.ilce,
          )
        : const AppShell();

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [previewRouteObserver],
      debugShowCheckedModeBanner: false,
      title: 'Nurani Takvim',
      theme: kTvMode ? tvFocusTheme(lightTheme) : lightTheme,
      darkTheme: kTvMode ? tvFocusTheme(darkTheme) : darkTheme,
      themeMode: themeMode,
      shortcuts: kTvMode ? {...WidgetsApp.defaultShortcuts, ..._tvShortcuts} : null,
      builder: (outerContext, child) => _PhoneWebScale(child: Builder(builder: (context) {
        // Telefon genişliğinde (mantıksal en kısa kenar < 600) tüm alt
        // sayfalar için varsayılan metin boyutlarına bir taban uygulanır —
        // tablet/web görünümü bu koşulun dışında kaldığı için değişmez.
        Widget content = child ?? const SizedBox.shrink();
        if (isPhoneContext(context)) {
          final ambientTheme = Theme.of(context);
          content = Theme(
            data: ambientTheme.copyWith(
              textTheme: phoneTextTheme(ambientTheme.textTheme),
              primaryTextTheme: phoneTextTheme(ambientTheme.primaryTextTheme),
            ),
            child: content,
          );
        }
        // ✅ Tüm sayfaların üstüne mute butonu ekle
        return Stack(
          children: [
            content,
            // ✅ Müzik açıksa mute butonu göster — her yerde görünür
            if (settings.bgMusicEnabled)
              Positioned(
                left: 8,
                bottom: 58,
                child: SafeArea(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () =>
                          ref.read(bgMusicServiceProvider).toggleMute(),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          isMuted ? Icons.volume_off : Icons.volume_up,
                          color: Colors.white70,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      })),
      home: PrayerAlarmWatcher(child: homePage),
    );
  }
}

const Map<ShortcutActivator, Intent> _tvShortcuts = {
  SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(TraversalDirection.up),
  SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(TraversalDirection.down),
  SingleActivator(LogicalKeyboardKey.arrowLeft): DirectionalFocusIntent(TraversalDirection.left),
  SingleActivator(LogicalKeyboardKey.arrowRight): DirectionalFocusIntent(TraversalDirection.right),
  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.browserBack): DismissIntent(),
  SingleActivator(LogicalKeyboardKey.goBack): DismissIntent(),
};

/// Web on a phone: mobile browsers in "desktop site" mode, page zoom or some
/// installed-PWA setups report a far larger viewport than the phone really
/// is, so every page, sheet and dialog looks tiny. On a phone (Android/iOS,
/// phone-shaped: long/short side >= 1.75, unlike tablets) whose short side
/// is larger than a real phone's, lay the whole app out with a phone-sized
/// short side ([_phoneSide]) and scale it up to fill the screen, in portrait
/// and landscape alike, so it looks exactly like the phone app. Native apps,
/// desktops and tablets are untouched.
class _PhoneWebScale extends StatelessWidget {
  const _PhoneWebScale({required this.child});
  final Widget child;

  static const double _phoneSide = 412;

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return child;
    final mobileOs = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    final mq = MediaQuery.of(context);
    final s = mq.size;
    if (!mobileOs || s.isEmpty) return child;
    final phoneShaped = s.longestSide / s.shortestSide >= 1.75;
    if (!phoneShaped || s.shortestSide <= 500) return child;
    final k = s.shortestSide / _phoneSide;
    final logical = Size(s.width / k, s.height / k);
    return FittedBox(
      fit: BoxFit.fill,
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(
        size: logical,
        child: MediaQuery(
          data: mq.copyWith(
            size: logical,
            devicePixelRatio: mq.devicePixelRatio * k,
            padding: mq.padding / k,
            viewPadding: mq.viewPadding / k,
            viewInsets: mq.viewInsets / k,
          ),
          child: child,
        ),
      ),
    );
  }
}
