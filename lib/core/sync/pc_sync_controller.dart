import 'dart:async';
import 'dart:io';

import 'package:classipod/core/models/music_metadata.dart';
import 'package:classipod/core/providers/filtered_audio_files_provider.dart';
import 'package:classipod/core/services/audio_files_service.dart';
import 'package:classipod/core/services/audio_player_service.dart';
import 'package:classipod/core/sync/sync_data.dart';
import 'package:classipod/core/sync/sync_engine.dart';
import 'package:classipod/core/sync/sync_store.dart';
import 'package:classipod/features/music/playlist/providers/playlists_provider.dart';
import 'package:classipod/features/now_playing/provider/now_playing_details_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// What the PC Sync screen shows.
class PcSyncView {
  final bool ready;
  final bool paired;
  final String? pcName;
  final String? musicFolder;
  final bool connected;
  final bool viaUsb;
  final bool busy;
  final SyncProgress? progress;
  final String? message;
  final bool messageIsError;
  final DateTime? lastSync;
  final int songsFromPc;
  final int playlistsFromPc;
  final int pendingStats;

  const PcSyncView({
    this.ready = false,
    this.paired = false,
    this.pcName,
    this.musicFolder,
    this.connected = false,
    this.viaUsb = false,
    this.busy = false,
    this.progress,
    this.message,
    this.messageIsError = false,
    this.lastSync,
    this.songsFromPc = 0,
    this.playlistsFromPc = 0,
    this.pendingStats = 0,
  });
}

final pcSyncProvider = NotifierProvider<PcSyncController, PcSyncView>(
  PcSyncController.new,
);

class PcSyncController extends Notifier<PcSyncView> {
  SyncData? _data;
  SyncEngine? _engine;
  FoundPc? _pc;
  Timer? _timer;
  bool _busy = false;
  bool _probing = false;
  bool _autoSyncedThisConnection = false;
  SyncProgress? _progress;
  String? _message;
  bool _error = false;
  Timer? _saveTimer;

  @override
  PcSyncView build() {
    ref.onDispose(() {
      _timer?.cancel();
      _engine?.close();
    });
    unawaited(_init());
    return const PcSyncView();
  }

  Future<void> _init() async {
    final data = await SyncStore.load();
    if (!ref.mounted) return;
    _data = data;
    _engine = SyncEngine(
      data,
      save: SyncStore.save,
      onSyncRequest: () => unawaited(syncNow()),
    );
    _publish();
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => _probe());
    unawaited(_probe());
  }

  void _publish() {
    final d = _data;
    if (d == null) return;
    state = PcSyncView(
      ready: true,
      paired: d.paired,
      pcName: d.pcName,
      musicFolder: d.musicFolder,
      connected: _pc != null,
      viaUsb: _pc?.viaUsb ?? false,
      busy: _busy,
      progress: _progress,
      message: _message ?? d.lastResult,
      messageIsError: _error || (d.lastResult != null && d.lastResult != 'ok'),
      lastSync: d.lastSync,
      songsFromPc: d.files.length,
      playlistsFromPc: d.playlists.length,
      pendingStats: d.log.length + d.openBatch.length,
    );
  }

  /// Looks for the paired PC; syncs when the PC's options say so.
  Future<void> _probe() async {
    final engine = _engine;
    final data = _data;
    if (engine == null || data == null || !data.paired || _busy || _probing) {
      return;
    }
    _probing = true;
    try {
      final was = _pc;
      _pc = await engine.findPairedPc();
      if (_pc == null) {
        _autoSyncedThisConnection = false;
      } else {
        await engine.listen(_pc!);
      }
      if ((was == null) != (_pc == null)) _publish();
      if (_pc == null || data.musicFolder == null) return;
      final due =
          data.scheduleHours > 0 &&
          (data.lastSync == null ||
              DateTime.now().toUtc().difference(data.lastSync!) >
                  Duration(hours: data.scheduleHours));
      if ((data.autoSync && !_autoSyncedThisConnection) || due) {
        _autoSyncedThisConnection = true;
        unawaited(syncNow());
      }
    } finally {
      _probing = false;
    }
  }

  // ------------------------------------------------------------ actions

  Future<void> syncNow() async {
    final engine = _engine;
    final data = _data;
    if (engine == null || data == null || _busy) return;
    if (!data.paired) return _say('Pair with your PC first.', error: true);
    if (data.musicFolder == null) {
      return _say('Choose a music folder first.', error: true);
    }
    if (!await _hasStorageAccess()) {
      return _say(
        'Allow "All files access" for Classipod to sync music.',
        error: true,
      );
    }
    _busy = true;
    _progress = const SyncProgress('connect');
    _message = null;
    _error = false;
    _publish();
    final ratingsBefore = mapEquals<String, int>;
    final oldRatings = Map<String, int>.of(data.ratings);
    final oldSortNames = data.sortNames;
    final oldPlaylists = data.playlists
        .map((p) => '${p.name}:${p.paths.join('|')}')
        .join('\n');
    try {
      _pc ??= await engine.findPairedPc();
      final pc = _pc;
      if (pc == null) {
        throw const SyncException(
          'PC not found. Plug in USB (with USB debugging) or turn on '
          'Wi-Fi sync in iTunes Bridge on the PC.',
        );
      }
      final r = await engine.sync(
        pc,
        onProgress: (p) {
          _progress = p;
          _publish();
        },
        freeSpaceOf: data.musicFolder,
      );
      _message = r.failed.isEmpty
          ? 'Synced: ${r.downloaded} copied, ${r.deleted} removed'
                '${r.statsSent > 0 ? ', ${r.statsSent} songs\' plays sent' : ''}.'
          : '${r.failed.length} songs failed. ${r.failed.first}';
      _error = r.failed.isNotEmpty;
      final playlistsNow = data.playlists
          .map((p) => '${p.name}:${p.paths.join('|')}')
          .join('\n');
      if (r.changedFiles ||
          !ratingsBefore(oldRatings, data.ratings) ||
          !mapEquals(oldSortNames, data.sortNames) ||
          playlistsNow != oldPlaylists) {
        _reloadLibrary();
      }
    } on SyncException catch (e) {
      _message = e.message;
      _error = true;
      if (e.unpaired) {
        data.forgetPc();
        await SyncStore.save();
      }
      _pc = null;
    } catch (e) {
      _message = 'Sync failed: $e';
      _error = true;
      _pc = null;
    } finally {
      _busy = false;
      _progress = null;
      _publish();
    }
  }

  void cancel() => _engine?.cancel();

  /// PCs ready to pair (pairing window open), USB first.
  Future<List<FoundPc>> findPcs({String? address}) async {
    final engine = _engine;
    if (engine == null) return [];
    if (address != null && address.trim().isNotEmpty) {
      final pc = await engine.hello(address.trim());
      return [?pc];
    }
    return engine.findPairablePcs();
  }

  Future<void> pair(FoundPc pc, String code) async {
    final engine = _engine!;
    await engine.pair(
      pc,
      code,
      name: await _deviceName(),
      phoneId: await _phoneId(),
    );
    _pc = pc;
    _autoSyncedThisConnection = false;
    _message = 'Paired with ${_data!.pcName}.';
    _error = false;
    _publish();
    await engine.listen(pc);
  }

  Future<void> forgetPc() async {
    _data?.forgetPc();
    await SyncStore.save();
    _engine?.close();
    final data = _data!;
    _engine = SyncEngine(
      data,
      save: SyncStore.save,
      onSyncRequest: () => unawaited(syncNow()),
    );
    _pc = null;
    _message = null;
    _publish();
  }

  /// Lets the user pick where music goes. Returns false if cancelled.
  Future<bool> chooseMusicFolder() async {
    final data = _data;
    if (data == null) return false;
    if (!await _hasStorageAccess(ask: true)) {
      _say(
        'Classipod needs "All files access" to keep music in a folder you '
        'choose. Allow it, then pick the folder again.',
        error: true,
      );
      return false;
    }
    final path = await FilePicker.getDirectoryPath(
      dialogTitle: 'Folder for music from the PC',
      initialDirectory: data.musicFolder ?? '/storage/emulated/0/Music',
    );
    if (path == null) return false;
    if (path != data.musicFolder) {
      // Songs synced into the old folder are not there any more.
      data
        ..musicFolder = path
        ..files = {}
        ..m3uFiles = {};
      await SyncStore.save();
      _reloadLibrary();
    }
    _say('Music folder: $path');
    return true;
  }

  // ------------------------------------------------------------ stats

  void onSongEnded(
    MusicMetadata song,
    Duration position,
    Duration? duration, {
    required bool completed,
    required bool skippedNext,
  }) {
    final engine = _engine;
    if (engine == null || song.isSubsonic) return;
    final outcome = classifyListen(
      position: position,
      duration: duration,
      completed: completed,
      skippedNext: skippedNext,
    );
    if (engine.record(song.filePath, outcome)) _saveSoon();
  }

  /// Null when the song didn't come from the PC.
  SongStats? statsOf(MusicMetadata song) {
    final data = _data;
    final path = data?.relativePath(song.filePath);
    final id = path == null ? null : data!.idForPath(path);
    return id == null ? null : data!.statsFor(id);
  }

  void onRatingChanged(MusicMetadata song) {
    final engine = _engine;
    if (engine == null || song.isSubsonic) return;
    if (engine.recordRating(song.filePath, song.rating)) _saveSoon();
  }

  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () {
      unawaited(SyncStore.save());
      _publish();
    });
  }

  // ------------------------------------------------------------ helpers

  void _say(String message, {bool error = false}) {
    _message = message;
    _error = error;
    _publish();
  }

  void _reloadLibrary() {
    ref.invalidate(localLibraryProvider);
    ref.invalidate(audioFilesServiceProvider);
    Future<void>.delayed(const Duration(seconds: 1), () async {
      try {
        await ref.read(audioFilesServiceProvider.future);
        ref.invalidate(playlistsProvider);
        // The queue keeps its own copies of songs: swap in the new ones
        // (same songs, new ratings) so Now Playing shows them too.
        final library = await ref.read(filteredAudioFilesProvider.future);
        final byId = {for (final s in library) s.identity: s};
        final now = ref.read(nowPlayingDetailsProvider);
        final fresh = [for (final s in now.metadataList) byId[s.identity] ?? s];
        if (!listEquals(fresh, now.metadataList)) {
          ref.read(nowPlayingDetailsProvider.notifier).reconcileMetadata(fresh);
          await ref.read(libraryAudioHandlerProvider).reconcileSongs(fresh);
        }
      } catch (_) {}
    });
  }

  static Future<bool> _hasStorageAccess({bool ask = false}) async {
    if (!Platform.isAndroid) return true;
    final p = Permission.manageExternalStorage;
    if (await p.isGranted) return true;
    if (!ask) return false;
    return (await p.request()).isGranted;
  }

  static Future<String?> _phoneId() async {
    if (!Platform.isAndroid) return null;
    try {
      return await const MethodChannel('classipod/pc_sync')
          .invokeMethod<String>('phoneId');
    } catch (_) {
      return null;
    }
  }

  static Future<String> _deviceName() async {
    if (!Platform.isAndroid) return Platform.localHostname;
    try {
      final r = await Process.run('getprop', ['ro.product.model']);
      final name = (r.stdout as String).trim();
      if (name.isNotEmpty) return name;
    } catch (_) {}
    return 'Android phone';
  }
}
