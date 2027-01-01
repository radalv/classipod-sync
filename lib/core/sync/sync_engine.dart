// Talks to the Music Sync PC app (docs/sync-protocol.md, version 1).
// Pure Dart (dart:io only), so it runs in tests and tool/ scripts too.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:classipod/core/sync/sync_data.dart';
import 'package:classipod/core/utils/name_order.dart';

const syncPort = 47800;
const discoveryPort = 47801;

class FoundPc {
  final String host;
  final int port;
  final String pcId;
  final String name;
  final bool pairing;
  final bool viaUsb;
  const FoundPc({
    required this.host,
    required this.port,
    required this.pcId,
    required this.name,
    required this.pairing,
    required this.viaUsb,
  });

  Uri api(String path, [Map<String, String>? query]) => Uri(
    scheme: 'http',
    host: host,
    port: port,
    path: '/api/v1/$path',
    queryParameters: query,
  );
}

class SyncProgress {
  final String stage; // stats, manifest, files, playlists, done
  final int done;
  final int total;
  final int bytes;
  final String? current;
  const SyncProgress(
    this.stage, {
    this.done = 0,
    this.total = 0,
    this.bytes = 0,
    this.current,
  });
}

class SyncResult {
  final int downloaded;
  final int deleted;
  final int songsOnPhone;
  final int statsSent;
  final List<String> failed;
  const SyncResult({
    required this.downloaded,
    required this.deleted,
    required this.songsOnPhone,
    required this.statsSent,
    required this.failed,
  });

  bool get changedFiles => downloaded > 0 || deleted > 0;
}

class SyncException implements Exception {
  final String message;
  final bool unpaired;
  const SyncException(this.message, {this.unpaired = false});
  @override
  String toString() => message;
}

class SyncEngine {
  final SyncData data;
  final Future<void> Function() save;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..idleTimeout = const Duration(seconds: 10);
  bool _cancelled = false;
  WebSocket? _ws;
  String? _wsHost;

  /// Called when the PC asks for a sync ("Sync now" there).
  void Function()? onSyncRequest;

  SyncEngine(this.data, {required this.save, this.onSyncRequest});

  void cancel() => _cancelled = true;
  bool get listening => _ws != null;

  void close() {
    _ws?.close();
    _ws = null;
    _http.close(force: true);
  }

  // ---------------------------------------------------------------- finding

  Future<FoundPc?> hello(String host, {int port = syncPort}) async {
    try {
      final usb = host == '127.0.0.1';
      final j = await _getJson(
        Uri(scheme: 'http', host: host, port: port, path: '/api/v1/hello'),
        timeout: Duration(milliseconds: usb ? 1500 : 3000),
      );
      if (j['app'] != 'MusicSync') return null;
      return FoundPc(
        host: host,
        port: port,
        pcId: j['pcId'] as String,
        name: j['name'] as String? ?? host,
        pairing: j['pairing'] == true,
        viaUsb: usb,
      );
    } catch (_) {
      return null;
    }
  }

  /// PCs answering on Wi-Fi (UDP broadcast).
  static Future<List<FoundPc>> discover({
    Duration wait = const Duration(seconds: 2),
  }) async {
    final found = <String, FoundPc>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final done = Completer<void>();
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final d = socket!.receive();
        if (d == null) return;
        try {
          final j = jsonDecode(utf8.decode(d.data)) as Map<String, Object?>;
          if (j['app'] != 'MusicSync') return;
          final id = j['pcId'] as String;
          found[id] = FoundPc(
            host: d.address.address,
            port: (j['port'] as num?)?.toInt() ?? syncPort,
            pcId: id,
            name: j['name'] as String? ?? d.address.address,
            pairing: j['pairing'] == true,
            viaUsb: false,
          );
        } catch (_) {}
      });
      final ask = utf8.encode('MUSICSYNC?');
      for (var i = 0; i < 3 && !done.isCompleted; i++) {
        socket.send(ask, InternetAddress('255.255.255.255'), discoveryPort);
        await Future<void>.delayed(wait ~/ 3);
      }
    } catch (_) {
      // No network: nothing found.
    } finally {
      socket?.close();
    }
    return found.values.toList();
  }

  /// The paired PC, preferring USB, then the last Wi-Fi address, then a
  /// broadcast. Null when it cannot be reached.
  Future<FoundPc?> findPairedPc({bool broadcast = true}) async {
    if (!data.paired) return null;
    final usb = await hello('127.0.0.1', port: data.port);
    if (usb != null && usb.pcId == data.pcId) return usb;
    final last = data.lastHost;
    if (last != null && last != '127.0.0.1') {
      final pc = await hello(last, port: data.port);
      if (pc != null && pc.pcId == data.pcId) return pc;
    }
    if (!broadcast) return null;
    for (final pc in await discover()) {
      if (pc.pcId == data.pcId) {
        final checked = await hello(pc.host, port: pc.port);
        if (checked != null) return checked;
      }
    }
    return null;
  }

  /// PCs that could be paired with now (USB first).
  Future<List<FoundPc>> findPairablePcs() async {
    final usb = await hello('127.0.0.1');
    return [if (usb != null) usb, ...await discover()];
  }

  // ---------------------------------------------------------------- pairing

  Future<void> pair(
    FoundPc pc,
    String code, {
    required String name,
    String? phoneId,
  }) async {
    // Pairing again with the same PC: show the current pairing so the PC
    // updates that phone instead of adding another one.
    final again = data.pcId == pc.pcId && data.token != null;
    final res = await _send(
      'POST',
      pc.api('pair'),
      body: {
        'code': code.trim(),
        'name': name,
        'model': name,
        'phoneId': ?phoneId,
        if (again) 'deviceId': data.deviceId,
        if (again) 'token': data.token,
      },
      auth: false,
    );
    if (res.$1 == 403) {
      throw const SyncException(
        'Wrong code, or pairing is closed on the PC. '
        'Click "Pair a phone" there and try again.',
      );
    }
    if (res.$1 != 200) throw SyncException('Pairing failed (${res.$1}).');
    final j = jsonDecode(res.$2) as Map<String, Object?>;
    final samePc = data.pcId == j['pcId'];
    if (!samePc) {
      // A different PC: its song ids mean nothing here.
      data
        ..log = {}
        ..openBatch = {}
        ..openBatchId = null
        ..ratings = {}
        ..playCounts = {}
        ..skipCounts = {}
        ..playDates = {}
        ..sortNames = {};
    }
    data
      ..pcId = j['pcId'] as String
      ..pcName = j['pcName'] as String? ?? pc.name
      ..deviceId = j['deviceId'] as String?
      ..token = j['token'] as String
      ..lastHost = pc.host
      ..port = pc.port;
    await save();
  }

  // ---------------------------------------------------------------- stats

  /// Records a listen on the phone for a PC song (by absolute file path).
  bool record(String? filePath, PlayOutcome outcome, {DateTime? at}) {
    if (outcome == PlayOutcome.none) return false;
    final rel = data.relativePath(filePath);
    final id = rel == null ? null : data.idForPath(rel);
    if (id == null) return false;
    final when = (at ?? DateTime.now()).toUtc();
    final s = data.log.putIfAbsent(id, PendingStat.new);
    if (outcome == PlayOutcome.play) {
      s.plays++;
      s.lastPlayed = when;
    } else {
      s.skips++;
      s.lastSkipped = when;
    }
    return true;
  }

  /// Records a rating set on the phone for a PC song, in half stars
  /// (0-10; iTunes keeps 0-100, 10 per half star).
  bool recordRating(String? filePath, int halfStars) {
    final rel = data.relativePath(filePath);
    final id = rel == null ? null : data.idForPath(rel);
    if (id == null) return false;
    data.log.putIfAbsent(id, PendingStat.new).rating =
        halfStars.clamp(0, 10) * 10;
    return true;
  }

  Future<int> uploadStats(FoundPc pc) async {
    if (data.openBatchId == null && data.log.values.any((s) => !s.isEmpty)) {
      data
        ..openBatchId = _randomId()
        ..openBatch = {
          for (final e in data.log.entries)
            if (!e.value.isEmpty) e.key: e.value,
        }
        ..log = {};
      await save();
    }
    final batchId = data.openBatchId;
    if (batchId == null) return 0;
    final res = await _send(
      'POST',
      pc.api('stats'),
      body: {
        'batchId': batchId,
        'changes': [
          for (final e in data.openBatch.entries) e.value.toJson(e.key),
        ],
      },
    );
    if (res.$1 == 503) {
      throw const SyncException(
        'iTunes is not responding on the PC; plays will be sent next time.',
      );
    }
    _check(res.$1);
    final sent = data.openBatch.length;
    data
      ..addConfirmed(data.openBatch)
      ..openBatchId = null
      ..openBatch = {};
    await save();
    return sent;
  }

  // ---------------------------------------------------------------- sync

  Future<SyncResult> sync(
    FoundPc pc, {
    void Function(SyncProgress)? onProgress,
    String? freeSpaceOf,
  }) async {
    _cancelled = false;
    final root = data.musicFolder;
    if (root == null) {
      throw const SyncException('Choose a music folder on the phone first.');
    }
    if (!await Directory(root).exists()) {
      throw SyncException('The music folder $root is not available.');
    }
    data.lastHost = pc.host;
    await listen(pc);
    void progress(SyncProgress p) {
      onProgress?.call(p);
      _ws?.add(
        jsonEncode({
          'type': 'progress',
          'stage': p.stage,
          'done': p.done,
          'total': p.total,
          'bytes': p.bytes,
          'current': ?p.current,
        }),
      );
    }

    try {
      progress(const SyncProgress('stats'));
      final statsSent = await uploadStats(pc);

      progress(const SyncProgress('manifest'));
      final res = await _send('GET', pc.api('manifest'), timeout: 120);
      _check(res.$1);
      final manifest = jsonDecode(res.$2) as Map<String, Object?>;
      final tracks = (manifest['tracks'] as List).cast<Map<String, Object?>>();
      final options = (manifest['options'] as Map?) ?? {};
      final deleteRemoved = options['deleteRemoved'] != false;
      final writeM3u = options['writeM3u'] != false;
      data
        ..autoSync = options['autoSync'] != false
        ..scheduleHours = (options['scheduleHours'] as num?)?.toInt() ?? 0;

      // What needs copying.
      final wanted = <String, Map<String, Object?>>{};
      final todo = <Map<String, Object?>>[];
      var todoBytes = 0;
      for (final t in tracks) {
        final path = _safePath(t['path'] as String?);
        if (path == null) continue;
        wanted[path] = t;
        final f = File(_abs(root, path));
        final size = (t['size'] as num).toInt();
        if (!await f.exists() || await f.length() != size) {
          todo.add(t);
          todoBytes += size;
        } else {
          data.files[path] = SyncedFile(t['id'] as String, size);
        }
      }

      final failed = <String>[];
      var downloaded = 0;
      var bytes = 0;
      for (final t in todo) {
        if (_cancelled) throw const SyncException('Sync cancelled.');
        final path = _safePath(t['path'] as String?)!;
        final label = '${t['artist'] ?? ''} - ${t['name'] ?? path}';
        progress(
          SyncProgress(
            'files',
            done: downloaded,
            total: todo.length,
            bytes: bytes,
            current: label,
          ),
        );
        try {
          await _download(pc, t['id'] as String, _abs(root, path), (n) {
            bytes += n;
          });
          data.files[path] = SyncedFile(
            t['id'] as String,
            (t['size'] as num).toInt(),
          );
          downloaded++;
          if (downloaded % 20 == 0) await save();
        } on SyncException {
          rethrow;
        } catch (e) {
          failed.add('$label: $e');
        }
      }
      progress(
        SyncProgress(
          'files',
          done: downloaded,
          total: todo.length,
          bytes: todoBytes,
        ),
      );

      // Remove what the PC no longer sends (only files we got from it).
      var deleted = 0;
      for (final path in data.files.keys.toList()) {
        if (wanted.containsKey(path)) continue;
        if (!deleteRemoved) continue;
        final f = File(_abs(root, path));
        try {
          if (await f.exists()) await f.delete();
          deleted++;
          await _removeEmptyParents(f.parent, root);
        } catch (_) {}
        data.files.remove(path);
      }

      // Playlists.
      progress(const SyncProgress('playlists'));
      final playlists = (manifest['playlists'] as List? ?? [])
          .cast<Map<String, Object?>>();
      final pathById = {
        for (final e in wanted.entries) e.value['id'] as String: e.key,
      };
      data.playlists = [
        for (final p in playlists)
          PcPlaylist(p['name'] as String, [
            for (final id in (p['trackIds'] as List).cast<String>())
              ?pathById[id],
          ]),
      ];
      final written = <String>{};
      if (writeM3u) {
        for (final p in playlists) {
          final file = _safePath(p['file'] as String?);
          if (file == null || file.contains('/')) continue;
          await File(_abs(root, file)).writeAsString(p['m3u'] as String? ?? '');
          written.add(file);
        }
      }
      for (final old in data.m3uFiles.difference(written)) {
        try {
          await File(_abs(root, old)).delete();
        } catch (_) {}
      }
      data.m3uFiles = written;

      data
        ..ratings = {
          for (final t in tracks)
            if (t['rating'] != null)
              t['id'] as String: (t['rating'] as num).toInt(),
        }
        ..playCounts = {
          for (final t in tracks)
            t['id'] as String: (t['playCount'] as num?)?.toInt() ?? 0,
        }
        ..skipCounts = {
          for (final t in tracks)
            t['id'] as String: (t['skipCount'] as num?)?.toInt() ?? 0,
        }
        ..playDates = {
          for (final t in tracks)
            t['id'] as String: ?DateTime.tryParse(
              t['playDate'] as String? ?? '',
            ),
        }
        ..sortNames = {
          for (final t in tracks)
            if (SortNames(
                  name: t['sortName'] as String?,
                  artist: t['sortArtist'] as String?,
                  albumArtist: t['sortAlbumArtist'] as String?,
                  album: t['sortAlbum'] as String?,
                )
                case final names when !names.isEmpty)
              t['id'] as String: names,
        }
        ..lastSync = DateTime.now().toUtc()
        ..lastResult = failed.isEmpty
            ? 'ok'
            : '${failed.length} songs failed: ${failed.first}';
      await save();

      final space = freeSpaceOf == null ? null : await diskSpace(freeSpaceOf);
      await _send(
        'POST',
        pc.api('report'),
        body: {
          'result': failed.isEmpty ? 'ok' : 'error',
          'message': failed.isEmpty
              ? 'Copied $downloaded, removed $deleted'
              : data.lastResult,
          'songsOnPhone': data.files.length,
          'freeBytes': ?space?.$1,
          'totalBytes': ?space?.$2,
        },
      );
      progress(SyncProgress('done', done: downloaded, total: todo.length));
      return SyncResult(
        downloaded: downloaded,
        deleted: deleted,
        songsOnPhone: data.files.length,
        statsSent: statsSent,
        failed: failed,
      );
    } catch (e) {
      data.lastResult = e.toString();
      await save();
      if (e is! SyncException || !e.unpaired) {
        try {
          await _send(
            'POST',
            pc.api('report'),
            body: {'result': 'error', 'message': e.toString()},
          );
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Opens the events channel (one per phone: the PC drops older ones), so
  /// the PC shows this phone as connected and can ask it to sync.
  Future<bool> listen(FoundPc pc) async {
    if (_ws != null && _wsHost == pc.host) return true;
    await _ws?.close();
    _ws = null;
    try {
      final ws = await WebSocket.connect(
        pc
            .api('events', {'token': data.token!})
            .replace(scheme: 'ws')
            .toString(),
      ).timeout(const Duration(seconds: 5));
      ws.pingInterval = const Duration(seconds: 20);
      _ws = ws;
      _wsHost = pc.host;
      ws.listen(
        (m) {
          try {
            final j = jsonDecode(m as String) as Map<String, Object?>;
            if (j['type'] == 'syncRequest') onSyncRequest?.call();
          } catch (_) {}
        },
        onDone: () {
          if (identical(_ws, ws)) _ws = null;
        },
        onError: (Object _) {},
        cancelOnError: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------- helpers

  Future<void> _download(
    FoundPc pc,
    String id,
    String target,
    void Function(int) onBytes,
  ) async {
    final part = File('$target.part');
    await part.parent.create(recursive: true);
    var have = await part.exists() ? await part.length() : 0;
    final req = await _http
        .getUrl(pc.api('file/$id'))
        .timeout(const Duration(seconds: 10));
    req.headers.set('Authorization', 'Bearer ${data.token}');
    if (have > 0) req.headers.set('Range', 'bytes=$have-');
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode == 401) {
      await res.drain<void>();
      _check(401);
    }
    if (res.statusCode == 416) {
      // Partial file is already complete or bigger than the source.
      await res.drain<void>();
      await part.delete();
      return _download(pc, id, target, onBytes);
    }
    if (res.statusCode != 200 && res.statusCode != 206) {
      await res.drain<void>();
      throw HttpException('HTTP ${res.statusCode}');
    }
    if (res.statusCode == 200) have = 0;
    final sink = part.openWrite(
      mode: have > 0 ? FileMode.append : FileMode.write,
    );
    try {
      await for (final chunk in res.timeout(const Duration(seconds: 30))) {
        if (_cancelled) throw const SyncException('Sync cancelled.');
        sink.add(chunk);
        onBytes(chunk.length);
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    final dest = File(target);
    if (await dest.exists()) await dest.delete();
    await part.rename(target);
  }

  Future<Map<String, Object?>> _getJson(
    Uri uri, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final req = await _http.getUrl(uri).timeout(timeout);
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join().timeout(timeout);
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    return jsonDecode(body) as Map<String, Object?>;
  }

  Future<(int, String)> _send(
    String method,
    Uri uri, {
    Object? body,
    bool auth = true,
    int timeout = 30,
  }) async {
    final t = Duration(seconds: timeout);
    final req = await _http.openUrl(method, uri).timeout(t);
    if (auth) req.headers.set('Authorization', 'Bearer ${data.token}');
    req.headers.set('Accept-Encoding', 'gzip');
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      req.headers.contentType = ContentType.json;
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close().timeout(t);
    final text = await res.transform(utf8.decoder).join().timeout(t);
    return (res.statusCode, text);
  }

  void _check(int status) {
    if (status == 401) {
      throw const SyncException(
        'The PC no longer knows this phone. Pair again.',
        unpaired: true,
      );
    }
    if (status != 200) throw SyncException('The PC answered HTTP $status.');
  }

  static String _abs(String root, String rel) =>
      '${root.endsWith('/') ? root.substring(0, root.length - 1) : root}/$rel';

  /// Rejects paths that would leave the music folder.
  static String? _safePath(String? p) {
    if (p == null || p.isEmpty || p.startsWith('/') || p.contains('\\')) {
      return null;
    }
    final parts = p.split('/');
    if (parts.any((s) => s.isEmpty || s == '.' || s == '..')) return null;
    return p;
  }

  static Future<void> _removeEmptyParents(Directory dir, String root) async {
    final stop = Directory(root).absolute.path.replaceAll('\\', '/');
    var d = dir.absolute;
    while (d.path.replaceAll('\\', '/').length > stop.length &&
        d.path.replaceAll('\\', '/').startsWith(stop)) {
      try {
        if (!await d.list().isEmpty) return;
        await d.delete();
      } catch (_) {
        return;
      }
      d = d.parent;
    }
  }

  static String _randomId() {
    final r = Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  /// (free, total) bytes of the volume holding [path], via `df`.
  static Future<(int, int)?> diskSpace(String path) async {
    if (!Platform.isAndroid && !Platform.isLinux) return null;
    try {
      final r = await Process.run('df', ['-k', path]);
      final lines = (r.stdout as String).trim().split('\n');
      final cols = lines.last.trim().split(RegExp(r'\s+'));
      // Filesystem 1K-blocks Used Available Use% Mounted
      final total = int.parse(cols[1]) * 1024;
      final free = int.parse(cols[3]) * 1024;
      return (free, total);
    } catch (_) {
      return null;
    }
  }
}
