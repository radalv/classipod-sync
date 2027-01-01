// Everything the phone remembers about the PC it syncs with.
// Pure Dart (no Flutter), so tool/ scripts and tests can use it.

import 'dart:convert';

import 'package:classipod/core/utils/name_order.dart';

/// Plays, skips and rating changes for one PC song since the last upload.
class PendingStat {
  int plays;
  DateTime? lastPlayed;
  int skips;
  DateTime? lastSkipped;

  /// 0-100 in steps of 20, only when changed on the phone.
  int? rating;

  PendingStat({
    this.plays = 0,
    this.lastPlayed,
    this.skips = 0,
    this.lastSkipped,
    this.rating,
  });

  bool get isEmpty => plays == 0 && skips == 0 && rating == null;

  void merge(PendingStat other) {
    plays += other.plays;
    skips += other.skips;
    lastPlayed = _later(lastPlayed, other.lastPlayed);
    lastSkipped = _later(lastSkipped, other.lastSkipped);
    rating = other.rating ?? rating;
  }

  static DateTime? _later(DateTime? a, DateTime? b) =>
      a == null ? b : (b == null || a.isAfter(b) ? a : b);

  /// UTC, whole seconds: 2026-12-03T10:05:43Z.
  static String? _date(DateTime? d) =>
      d == null ? null : '${d.toUtc().toIso8601String().substring(0, 19)}Z';

  Map<String, Object?> toJson([String? id]) => {
    'id': ?id,
    if (plays > 0) 'plays': plays,
    if (lastPlayed != null) 'lastPlayed': _date(lastPlayed),
    if (skips > 0) 'skips': skips,
    if (lastSkipped != null) 'lastSkipped': _date(lastSkipped),
    if (rating != null) 'rating': rating,
  };

  factory PendingStat.fromJson(Map<String, Object?> j) => PendingStat(
    plays: (j['plays'] as num?)?.toInt() ?? 0,
    lastPlayed: DateTime.tryParse(j['lastPlayed'] as String? ?? ''),
    skips: (j['skips'] as num?)?.toInt() ?? 0,
    lastSkipped: DateTime.tryParse(j['lastSkipped'] as String? ?? ''),
    rating: (j['rating'] as num?)?.toInt(),
  );
}

/// What the phone shows for a PC song.
/// [skips] is null until a sync has brought iTunes' count.
typedef SongStats = ({int plays, int? skips, DateTime? lastPlayed});

/// A file this phone got from the PC.
class SyncedFile {
  final String id;
  final int size;
  const SyncedFile(this.id, this.size);
}

class PcPlaylist {
  final String name;
  final List<String> paths;
  const PcPlaylist(this.name, this.paths);
}

class SyncData {
  String? pcId;
  String? pcName;
  String? token;
  String? deviceId;
  String? lastHost;
  int port = 47800;

  /// Absolute path of the folder the user picked for music.
  String? musicFolder;

  /// Relative path (with `/`) -> PC song.
  Map<String, SyncedFile> files = {};

  /// PC song id -> what happened on the phone since the last upload.
  Map<String, PendingStat> log = {};

  /// An upload the PC has not confirmed yet; re-sent as is.
  String? openBatchId;
  Map<String, PendingStat> openBatch = {};

  /// From the last manifest, by id: rating (0-100), counts and last play.
  Map<String, int> ratings = {};
  Map<String, int> playCounts = {};
  Map<String, int> skipCounts = {};
  Map<String, DateTime> playDates = {};

  /// Only songs that iTunes sorts by another name than the one shown.
  Map<String, SortNames> sortNames = {};
  List<PcPlaylist> playlists = [];

  /// .m3u files this app wrote, so it can remove stale ones.
  Set<String> m3uFiles = {};

  /// Options the PC set for this phone.
  bool autoSync = true;
  int scheduleHours = 0;

  DateTime? lastSync;
  String? lastResult;

  bool get paired => token != null;

  String? idForPath(String relative) => files[relative]?.id;

  /// Path inside [musicFolder] with `/`, or null when outside it.
  String? relativePath(String? absolute) {
    final root = musicFolder;
    if (absolute == null || root == null) return null;
    final a = absolute.replaceAll('\\', '/');
    var r = root.replaceAll('\\', '/');
    if (!r.endsWith('/')) r = '$r/';
    return a.startsWith(r) ? a.substring(r.length) : null;
  }

  /// Rating shown on the phone for a PC song, in half stars (0-10).
  int? halfStarsFor(String id) {
    final pending = log[id]?.rating ?? openBatch[id]?.rating;
    final r = pending ?? ratings[id];
    return r == null ? null : (r / 10).round().clamp(0, 10);
  }

  /// iTunes' numbers plus what the PC hasn't confirmed yet.
  SongStats statsFor(String id) {
    final sum = PendingStat(
      plays: playCounts[id] ?? 0,
      skips: skipCounts[id] ?? 0,
      lastPlayed: playDates[id],
    );
    for (final pending in [openBatch[id], log[id]]) {
      if (pending != null) sum.merge(pending);
    }
    return (
      plays: sum.plays,
      skips: skipCounts.containsKey(id) ? sum.skips : null,
      lastPlayed: sum.lastPlayed,
    );
  }

  /// The PC has these now: count them in until the next manifest arrives,
  /// so that the numbers don't drop during a sync.
  void addConfirmed(Map<String, PendingStat> batch) {
    for (final MapEntry(key: id, value: sent) in batch.entries) {
      playCounts[id] = (playCounts[id] ?? 0) + sent.plays;
      if (skipCounts[id] case final skips?) skipCounts[id] = skips + sent.skips;
      if (PendingStat._later(playDates[id], sent.lastPlayed) case final date?) {
        playDates[id] = date;
      }
      if (sent.rating case final rating?) ratings[id] = rating;
    }
  }

  void forgetPc() {
    pcId = pcName = token = deviceId = lastHost = null;
    openBatchId = null;
    openBatch = {};
    log = {};
    lastSync = null;
    lastResult = null;
  }

  Map<String, Object?> toJson() => {
    'pcId': pcId,
    'pcName': pcName,
    'token': token,
    'deviceId': deviceId,
    'lastHost': lastHost,
    'port': port,
    'musicFolder': musicFolder,
    'files': {
      for (final e in files.entries) e.key: [e.value.id, e.value.size],
    },
    'log': {for (final e in log.entries) e.key: e.value.toJson()},
    'openBatchId': openBatchId,
    'openBatch': {for (final e in openBatch.entries) e.key: e.value.toJson()},
    'ratings': ratings,
    'playCounts': playCounts,
    'skipCounts': skipCounts,
    'playDates': {
      for (final e in playDates.entries) e.key: PendingStat._date(e.value),
    },
    'sortNames': {for (final e in sortNames.entries) e.key: e.value.toList()},
    'playlists': [
      for (final p in playlists) {'name': p.name, 'paths': p.paths},
    ],
    'm3uFiles': m3uFiles.toList(),
    'autoSync': autoSync,
    'scheduleHours': scheduleHours,
    'lastSync': lastSync?.toIso8601String(),
    'lastResult': lastResult,
  };

  String encode() => jsonEncode(toJson());

  static SyncData decode(String? text) {
    final d = SyncData();
    if (text == null || text.isEmpty) return d;
    final j = jsonDecode(text) as Map<String, Object?>;
    Map<String, PendingStat> stats(Object? m) => {
      for (final e in (m as Map? ?? {}).entries)
        e.key as String: PendingStat.fromJson(
          (e.value as Map).cast<String, Object?>(),
        ),
    };
    d
      ..pcId = j['pcId'] as String?
      ..pcName = j['pcName'] as String?
      ..token = j['token'] as String?
      ..deviceId = j['deviceId'] as String?
      ..lastHost = j['lastHost'] as String?
      ..port = (j['port'] as num?)?.toInt() ?? 47800
      ..musicFolder = j['musicFolder'] as String?
      ..files = {
        for (final e in (j['files'] as Map? ?? {}).entries)
          e.key as String: SyncedFile(
            (e.value as List)[0] as String,
            ((e.value as List)[1] as num).toInt(),
          ),
      }
      ..log = stats(j['log'])
      ..openBatchId = j['openBatchId'] as String?
      ..openBatch = stats(j['openBatch'])
      ..ratings = (j['ratings'] as Map? ?? {}).map(
        (k, v) => MapEntry(k as String, (v as num).toInt()),
      )
      ..playCounts = (j['playCounts'] as Map? ?? {}).map(
        (k, v) => MapEntry(k as String, (v as num).toInt()),
      )
      ..skipCounts = (j['skipCounts'] as Map? ?? {}).map(
        (k, v) => MapEntry(k as String, (v as num).toInt()),
      )
      ..playDates = {
        for (final e in (j['playDates'] as Map? ?? {}).entries)
          e.key as String: ?DateTime.tryParse(e.value as String? ?? ''),
      }
      ..sortNames = {
        for (final e in (j['sortNames'] as Map? ?? {}).entries)
          e.key as String: SortNames.fromList(e.value as List),
      }
      ..playlists = [
        for (final p in j['playlists'] as List? ?? [])
          PcPlaylist(
            (p as Map)['name'] as String,
            (p['paths'] as List).cast<String>(),
          ),
      ]
      ..m3uFiles = {...(j['m3uFiles'] as List? ?? []).cast<String>()}
      ..autoSync = j['autoSync'] as bool? ?? true
      ..scheduleHours = (j['scheduleHours'] as num?)?.toInt() ?? 0
      ..lastSync = DateTime.tryParse(j['lastSync'] as String? ?? '')
      ..lastResult = j['lastResult'] as String?;
    return d;
  }
}

enum PlayOutcome { play, skip, none }

/// Decides what a song that stopped counts as, the way iTunes does:
/// a play when it reached the end (or nearly: the last 10 %), a skip
/// when the user pressed Next after 2 s but within the first 20 s.
PlayOutcome classifyListen({
  required Duration position,
  required Duration? duration,
  bool completed = false,
  bool skippedNext = false,
}) {
  if (completed) return PlayOutcome.play;
  final length = duration ?? Duration.zero;
  if (length > const Duration(seconds: 5) &&
      position.inMilliseconds >= length.inMilliseconds * 0.9) {
    return PlayOutcome.play;
  }
  if (skippedNext &&
      position >= const Duration(seconds: 2) &&
      position <= const Duration(seconds: 20)) {
    return PlayOutcome.skip;
  }
  return PlayOutcome.none;
}
