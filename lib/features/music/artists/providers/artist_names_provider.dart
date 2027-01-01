import 'package:classipod/core/providers/filtered_audio_files_provider.dart';
import 'package:classipod/core/utils/artist_name_utils.dart';
import 'package:classipod/core/utils/name_order.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final artistNamesProvider = Provider<List<String>>((ref) {
  final artistNamesSet = <String>{};
  for (final audioFile in ref.watch(filteredAudioFilesProvider).value ?? []) {
    if (audioFile.songId != null) {
      artistNamesSet.addAll(audioFile.trackArtistNames ?? []);
      artistNamesSet.addAll(audioFile.albumArtistNames ?? []);
    } else {
      artistNamesSet.add(audioFile.getMainArtistName);
    }
  }

  final sortNames = ref.watch(artistSortNamesProvider);
  return sortedByKeys(
    artistNamesSet,
    (name) => [sortKey(name, sortNames[name])],
  );
});

/// Artist -> the name iTunes sorts it by, when that is another one.
final artistSortNamesProvider = Provider<Map<String, String>>((ref) {
  final sortNames = <String, String>{};
  void add(List<String> shown, String? sorted) {
    if (sorted == null || shown.isEmpty) return;
    // "A ft. B" is two artists here, and so is its sort name.
    final parts = shown.length == 1 ? [sorted] : splitArtistNames(sorted);
    if (parts.length != shown.length) return;
    for (var i = 0; i < parts.length; i++) {
      sortNames.putIfAbsent(shown[i], () => parts[i]);
    }
  }

  final songs = ref.watch(filteredAudioFilesProvider).value ?? [];
  // Songs by one artist say it best.
  for (final alone in [true, false]) {
    for (final song in songs) {
      final artists = song.trackArtistNames ?? [];
      if ((artists.length == 1) == alone) add(artists, song.sortNames.artist);
      final albumArtists =
          song.albumArtistNames ??
          (song.albumArtistName == null
              ? <String>[]
              : splitArtistNames(song.albumArtistName!));
      if ((albumArtists.length == 1) == alone) {
        add(albumArtists, song.sortNames.albumArtist);
      }
    }
  }
  return sortNames;
});
