import 'package:classipod/core/models/music_metadata.dart';
import 'package:classipod/core/sync/pc_sync_controller.dart';
import 'package:classipod/core/sync/sync_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// iTunes' counts for a song plus what happened here since the last sync.
/// Null for songs that didn't come from the PC: nobody counts those.
final songStatsProvider = Provider.autoDispose
    .family<SongStats?, MusicMetadata>((ref, song) {
      return ref.watch(
        pcSyncProvider.select(
          (_) => ref.read(pcSyncProvider.notifier).statsOf(song),
        ),
      );
    });
