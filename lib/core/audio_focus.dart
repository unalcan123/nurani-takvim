import 'dart:io' show Platform;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';

bool get _android => !kIsWeb && Platform.isAndroid;

/// Ezan ve önizlemeler Android'de *geçici* ses odağı alır. Varsayılan
/// (kalıcı) odak, Spotify gibi uygulamaları tamamen durdurur ve geri
/// başlamazlar; geçici odakta ise odak bırakılınca kaldıkları yerden
/// devam ederler.
Future<void> configureAudioFocus() async {
  if (!_android) return;
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration(
      androidAudioAttributes: AndroidAudioAttributes(
        contentType: AndroidAudioContentType.music,
        usage: AndroidAudioUsage.media,
      ),
      androidAudioFocusGainType: AndroidAudioFocusGainType.gainTransient,
      androidWillPauseWhenDucked: true,
    ));
  } catch (e) {
    debugPrint('Ses odağı ayarlanamadı: $e');
  }
}

/// Ses odağını bırakır; diğer uygulamalar (Spotify vb.) çalmaya devam eder.
Future<void> releaseAudioFocus() async {
  if (!_android) return;
  try {
    await (await AudioSession.instance).setActive(false);
  } catch (e) {
    debugPrint('Ses odağı bırakılamadı: $e');
  }
}
