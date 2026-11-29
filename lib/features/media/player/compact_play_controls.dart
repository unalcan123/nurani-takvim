import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../presentation/media_hub_page.dart';
import 'full_player_sheet.dart';
import 'media_player_controller.dart';

/// Ana sayfadaki "Menü" düğmesinin yanına konan, bir parça çalarken görünen
/// küçük başlat/durdur kontrolü. Hiçbir parça çalmıyorsa hiçbir şey göstermez.
class CompactPlayControls extends ConsumerWidget {
  const CompactPlayControls({super.key, this.compact = false});

  /// A landscape phone doesn't have room for this bar's full 48px buttons
  /// next to the home menu button — shrink the tap targets a bit (still a
  /// reasonable ~40px, above the WCAG AA 44px-ish minimum is preferred but
  /// not always possible in this tight spot) so both fit without crowding.
  /// The full-size controls are always one tap away via the player sheet.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(mediaPlayerControllerProvider);
    return ValueListenableBuilder<MediaTrack?>(
      valueListenable: controller.currentTrack,
      builder: (context, track, _) {
        // Hiçbir şey çalmıyorsa: Kuran/Hadis dinleme sayfasını açan "Dinle".
        if (track == null) return _ListenButton(compact: compact);
        final buttonConstraints = compact
            ? const BoxConstraints(minWidth: 40, minHeight: 40)
            : const BoxConstraints(minWidth: 48, minHeight: 48);
        final iconSize = compact ? 20.0 : 24.0;
        return Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: const Color(0xFF242B30),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: track.title,
                constraints: buttonConstraints,
                padding: EdgeInsets.zero,
                iconSize: iconSize,
                icon: const Icon(Icons.graphic_eq, color: Color(0xFFE9C981)),
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const FullPlayerSheet(),
                ),
              ),
              StreamBuilder<PlayerState>(
                stream: controller.playerStateStream,
                builder: (context, snapshot) {
                  final playing = snapshot.data?.playing ?? false;
                  return IconButton(
                    tooltip: playing ? 'Duraklat' : 'Devam Et',
                    constraints: buttonConstraints,
                    padding: EdgeInsets.zero,
                    iconSize: iconSize,
                    icon: Icon(
                      playing ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                    ),
                    onPressed: () =>
                        playing ? controller.pause() : controller.resume(),
                  );
                },
              ),
              if (!compact)
                IconButton(
                  tooltip: 'Durdur',
                  constraints: buttonConstraints,
                  padding: EdgeInsets.zero,
                  iconSize: iconSize,
                  icon: const Icon(Icons.stop, color: Colors.white),
                  onPressed: controller.stop,
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Ana sayfada, Menü'nün yanında: ayet/hadis dinlemek için Dinle sayfasını
/// (Kuran, Hadis, Kabe Canlı TV) açar. Bir parça çalınca yerini başlat/durdur
/// kontrollerine bırakır.
class _ListenButton extends StatelessWidget {
  const _ListenButton({required this.compact});
  final bool compact;

  void _open(BuildContext context) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => const MediaHubPage()));

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF242B30);
    const gold = Color(0xFFE9C981);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    return SizedBox(
      height: double.infinity,
      child: compact
          ? FilledButton(
              key: const ValueKey('home-listen-button'),
              onPressed: () => _open(context),
              style: FilledButton.styleFrom(backgroundColor: bg, shape: shape,
                  padding: EdgeInsets.zero, minimumSize: const Size(52, 48)),
              child: const Icon(Icons.play_arrow_rounded, color: gold, size: 28),
            )
          : FilledButton.icon(
              key: const ValueKey('home-listen-button'),
              onPressed: () => _open(context),
              style: FilledButton.styleFrom(backgroundColor: bg, foregroundColor: Colors.white,
                  shape: shape, padding: const EdgeInsets.symmetric(horizontal: 18),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              icon: const Icon(Icons.play_arrow_rounded, color: gold, size: 28),
              label: const Text('Dinle'),
            ),
    );
  }
}
