import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../dashboard/presentation/app_shell.dart';
import '../../favorites/data/favorites_repository.dart';
import '../../favorites/data/models.dart';
import '../../media/player/media_player_controller.dart';
import '../../media/player/now_playing_bar.dart';
import '../data/hadith_audio_cache.dart';
import '../data/hadith_audio_library.dart';

const _favoriteRefPrefix = 'hadith_audio:';

class HadithLibraryPage extends ConsumerStatefulWidget {
  const HadithLibraryPage({super.key});

  @override
  ConsumerState<HadithLibraryPage> createState() => _HadithLibraryPageState();
}

class _HadithLibraryPageState extends ConsumerState<HadithLibraryPage> {
  final _library = HadithAudioLibraryService();
  final _cache = HadithAudioCache();
  final _searchController = TextEditingController();
  late Future<HadithAudioManifest> _future;
  String _query = '';
  final Map<String, double> _downloadProgress = {};
  final Set<String> _cachedIds = {};

  @override
  void initState() {
    super.initState();
    _future = _library.loadManifest().then((manifest) async {
      final results = await Future.wait(
        manifest.entries.map((e) async => MapEntry(e.id, await _cache.isCached(e))),
      );
      if (mounted) {
        setState(() {
          _cachedIds.addAll(results.where((r) => r.value).map((r) => r.key));
        });
      }
      return manifest;
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _play(HadithAudioManifest manifest, HadithAudioEntry entry) async {
    final controller = ref.read(mediaPlayerControllerProvider);
    // Go home immediately on a single tap — resolving the cached path
    // previously ran before navigating, which made the tap feel
    // unresponsive (and tempted a second tap) while it was still working.
    // Playback now starts in the background instead of blocking the
    // transition.
    ref.read(dashboardSelectedTabProvider.notifier).state = 0;
    Navigator.of(context).popUntil((route) => route.isFirst);
    // Tüm hadisler çalma listesi olur: biri bitince sıradaki otomatik
    // başlar, oynatıcının ileri/geri düğmeleri de hadisler arasında geçer.
    final entries = manifest.entries;
    final tracks = await Future.wait(entries.map((e) async {
      final cachedPath = await _cache.cachedFilePath(e);
      // Henüz indirilmemişse doğrudan archive.org'dan akışla çal.
      final source = cachedPath != null
          ? Uri.file(cachedPath)
          : Uri.parse(Uri.encodeFull('${manifest.baseUrl}${e.fileName}'));
      return MediaTrack(id: e.id, title: e.title, subtitle: manifest.narrator, source: source);
    }));
    final start = entries.indexWhere((e) => e.id == entry.id);
    await controller.playPlaylist(tracks, startIndex: start < 0 ? 0 : start);
  }

  Future<void> _download(HadithAudioManifest manifest, HadithAudioEntry entry) async {
    setState(() => _downloadProgress[entry.id] = 0.0);
    try {
      await _cache.ensureDownloaded(
        entry,
        baseUrl: manifest.baseUrl,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress[entry.id] = p);
        },
      );
      if (mounted) setState(() => _cachedIds.add(entry.id));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('İndirme başarısız: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _downloadProgress.remove(entry.id));
    }
  }

  void _toggleFavorite(HadithAudioManifest manifest, HadithAudioEntry entry) {
    ref.read(favoritesProvider.notifier).toggle(
          FavoriteItem(
            type: FavoriteType.hadith,
            refId: '$_favoriteRefPrefix${entry.id}',
            title: entry.title,
            body: 'Riyazüs Salihin — ${entry.title}',
            sourceLine: 'Riyazüs Salihin (İmam Nevevî) — Okuyan: ${manifest.narrator}',
            savedAt: DateTime.now(),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final favorites = ref.watch(favoritesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Hadis Dinle')),
      body: FutureBuilder<HadithAudioManifest>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Liste okunamadı: ${snapshot.error}'));
          }
          final manifest = snapshot.data!;
          final query = _query.trim().toLowerCase();
          final items = query.isEmpty
              ? manifest.entries
              : manifest.entries
                  .where((e) => e.title.toLowerCase().contains(query))
                  .toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Bölüm ara',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Riyazüs Salihin (İmam Nevevî) — Okuyan: ${manifest.narrator} — Kaynak: archive.org',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entry = items[index];
                    final progress = _downloadProgress[entry.id];
                    final cached = _cachedIds.contains(entry.id);
                    final isFavorite = favorites
                        .any((f) => f.refId == '$_favoriteRefPrefix${entry.id}');
                    return ListTile(
                      title: Text(entry.title),
                      subtitle: Text(
                        cached
                            ? 'İndirildi — çevrimdışı hazır'
                            : '${entry.sizeMb.toStringAsFixed(1)} MB',
                      ),
                      onTap: () => _play(manifest, entry),
                      trailing: progress != null
                          ? SizedBox(
                              width: 32,
                              height: 32,
                              child: CircularProgressIndicator(value: progress),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    isFavorite ? Icons.favorite : Icons.favorite_border,
                                    color: isFavorite ? Colors.redAccent : null,
                                  ),
                                  onPressed: () => _toggleFavorite(manifest, entry),
                                ),
                                IconButton(
                                  icon: Icon(
                                    cached
                                        ? Icons.download_done
                                        : Icons.download_outlined,
                                  ),
                                  tooltip: cached
                                      ? 'İndirildi'
                                      : 'Çevrimdışı için indir',
                                  onPressed:
                                      cached ? null : () => _download(manifest, entry),
                                ),
                              ],
                            ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: const NowPlayingBar(),
    );
  }
}
