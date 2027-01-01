import 'package:classipod/core/models/music_metadata.dart';
import 'package:classipod/core/providers/filtered_audio_files_provider.dart';
import 'package:classipod/core/utils/name_order.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final songsProvider = Provider<List<MusicMetadata>>((ref) {
  final songs =
      ref.watch(filteredAudioFilesProvider).value ?? <MusicMetadata>[];
  // Like iTunes: songs with the same name go by artist.
  return sortedByKeys(
    songs,
    (song) => [
      sortKey(song.getTrackName, song.sortNames.name),
      sortKey(song.trackArtistNames?.join(' ') ?? '', song.sortNames.artist),
      sortKey(song.albumName ?? '', song.sortNames.album),
    ],
  );
});
