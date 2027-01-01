import 'dart:convert';

import 'package:classipod/core/constants/constants.dart';
import 'package:classipod/core/models/music_metadata.dart';
import 'package:classipod/core/sync/sync_data.dart';
import 'package:classipod/core/utils/name_order.dart';
import 'package:classipod/features/music/playlist/models/playlist_model.dart';
import 'package:hive_ce/hive.dart';

/// Keeps [SyncData] in a Hive box. One shared instance for the whole app.
class SyncStore {
  SyncStore._();

  static const _boxName = 'pc_sync';
  static SyncData? _data;
  static Future<SyncData>? _loading;
  static Future<void> _saving = Future.value();

  static Future<Box<String>> _box() => Hive.isBoxOpen(_boxName)
      ? Future.value(Hive.box<String>(_boxName))
      : Hive.openBox<String>(_boxName);

  /// Everyone gets the same instance, even when called at the same time
  /// (the library and the sync controller both load at startup; with two
  /// instances, changes went to one and the other was saved).
  static Future<SyncData> load() {
    return _loading ??= _box()
        .then((box) => _data = SyncData.decode(box.get('data')))
        // No storage (tests without Hive): start empty instead of failing.
        .catchError((Object _) => _data = SyncData());
  }

  static Future<void> save() {
    final data = _data;
    if (data == null) return Future.value();
    return _saving = _saving.then((_) async {
      final box = await _box();
      await box.put('data', data.encode());
      await box.flush();
    });
  }

  /// For songs that came from the PC: sets how iTunes sorts them, and the
  /// rating (the phone's own unsent change if there is one, else the PC's).
  static MusicMetadata adjust(SyncData data, MusicMetadata song) {
    final rel = data.relativePath(song.filePath);
    final id = rel == null ? null : data.idForPath(rel);
    final stars = id == null ? null : data.halfStarsFor(id);
    final sortNames = data.sortNames[id] ?? SortNames.none;
    return (stars == null || stars == song.rating) &&
            sortNames == song.sortNames
        ? song
        : song.copyWith(rating: stars, sortNames: sortNames);
  }

  /// Creates or updates the PC's playlists in Classipod's playlists.
  static Future<void> applyPlaylists(
    SyncData data,
    Iterable<MusicMetadata> songs,
  ) async {
    if (!Hive.isBoxOpen(Constants.playlistBoxName)) return;
    final playlists = Hive.box<PlaylistModel>(Constants.playlistBoxName);
    final box = await _box();
    final keys = Map<String, Object?>.from(
      jsonDecode(box.get('playlistKeys') ?? '{}') as Map,
    );
    final byPath = <String, MusicMetadata>{};
    for (final s in songs) {
      final rel = data.relativePath(s.filePath);
      if (rel != null) byPath[rel] = s;
    }
    final next = <String, Object?>{};
    for (final p in data.playlists) {
      final list = [
        for (final path in p.paths)
          if (byPath[path] != null) byPath[path]!,
      ];
      final model = PlaylistModel(name: p.name, songs: list);
      final key = keys[p.name];
      if (key != null && playlists.containsKey(key)) {
        await playlists.put(key, model);
        next[p.name] = key;
      } else {
        next[p.name] = await playlists.add(model);
      }
    }
    for (final e in keys.entries) {
      if (!next.containsKey(e.key) && playlists.containsKey(e.value)) {
        await playlists.delete(e.value);
      }
    }
    await playlists.flush();
    await box.put('playlistKeys', jsonEncode(next));
  }
}
