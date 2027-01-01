import 'dart:convert';
import 'dart:io';

import 'package:classipod/core/sync/sync_data.dart';
import 'package:classipod/core/sync/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart';

const s = Duration(seconds: 1);

void main() {
  group('classifyListen', () {
    const len = Duration(minutes: 4);
    test('finished or nearly finished is a play', () {
      expect(
        classifyListen(position: s, duration: len, completed: true),
        PlayOutcome.play,
      );
      expect(
        classifyListen(position: len * 0.95, duration: len, skippedNext: true),
        PlayOutcome.play,
      );
    });
    test('Next between 2 and 20 seconds is a skip', () {
      expect(
        classifyListen(position: s * 10, duration: len, skippedNext: true),
        PlayOutcome.skip,
      );
      expect(
        classifyListen(position: s, duration: len, skippedNext: true),
        PlayOutcome.none,
      );
      expect(
        classifyListen(position: s * 60, duration: len, skippedNext: true),
        PlayOutcome.none,
      );
      // Picking another song is not a skip.
      expect(
        classifyListen(position: s * 10, duration: len),
        PlayOutcome.none,
      );
    });
  });

  test('only PC songs are logged, and the log survives a restart', () {
    final data = SyncData()
      ..musicFolder = '/storage/emulated/0/Music/PC'
      ..token = 't'
      ..files = {'A/B/01 X.mp3': const SyncedFile('ABCDEF0123456789', 10)};
    final engine = SyncEngine(data, save: () async {});
    const path = '/storage/emulated/0/Music/PC/A/B/01 X.mp3';
    expect(engine.record(path, PlayOutcome.play), isTrue);
    expect(engine.record(path, PlayOutcome.play), isTrue);
    expect(engine.record(path, PlayOutcome.skip), isTrue);
    expect(engine.recordRating(path, 7), isTrue);
    expect(engine.record('/sdcard/Other/y.mp3', PlayOutcome.play), isFalse);
    engine.close();

    final again = SyncData.decode(data.encode());
    final stat = again.log['ABCDEF0123456789']!;
    expect((stat.plays, stat.skips, stat.rating), (2, 1, 70));
    expect(again.halfStarsFor('ABCDEF0123456789'), 7);
    final json = stat.toJson('ABCDEF0123456789');
    expect(json['lastPlayed'], isNot(contains('.')), reason: 'whole seconds');
  });

  test('stats batch is re-sent unchanged until the PC confirms it', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map<String, Object?>>[];
    var answer = 503;
    server.listen((req) async {
      bodies.add(
        jsonDecode(await utf8.decodeStream(req)) as Map<String, Object?>,
      );
      req.response.statusCode = answer;
      req.response.write('{}');
      await req.response.close();
    });
    addTearDown(server.close);
    final pc = FoundPc(
      host: '127.0.0.1',
      port: server.port,
      pcId: 'pc',
      name: 'PC',
      pairing: false,
      viaUsb: true,
    );
    final data = SyncData()
      ..musicFolder = '/m'
      ..token = 't'
      ..files = {'a.mp3': const SyncedFile('1111111111111111', 1)};
    final engine = SyncEngine(data, save: () async {});
    addTearDown(engine.close);
    engine.record('/m/a.mp3', PlayOutcome.play);

    await expectLater(engine.uploadStats(pc), throwsA(isA<SyncException>()));
    // A play after the failed upload goes into a new log, not the batch.
    engine.record('/m/a.mp3', PlayOutcome.play);
    answer = 200;
    expect(await engine.uploadStats(pc), 1);
    expect(bodies[1]['batchId'], bodies[0]['batchId']);
    expect(bodies[1]['changes'], bodies[0]['changes']);
    expect(data.openBatchId, isNull);
    // The second play goes up next time, in a new batch.
    expect(await engine.uploadStats(pc), 1);
    expect(bodies[2]['batchId'], isNot(bodies[0]['batchId']));
    expect(await engine.uploadStats(pc), 0);
  });

  test('shown numbers are iTunes\' plus what happened since', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      await req.drain<void>();
      req.response.write('{}');
      await req.response.close();
    });
    addTearDown(server.close);
    final old = DateTime.utc(2026, 12, 1);
    final now = DateTime.utc(2026, 12, 31, 18);
    final data = SyncData()
      ..musicFolder = '/m'
      ..token = 't'
      ..files = {'a.mp3': const SyncedFile('1', 1)}
      ..playCounts = {'1': 9, '2': 4}
      ..skipCounts = {'1': 2}
      ..playDates = {'1': old};
    final engine = SyncEngine(data, save: () async {});
    addTearDown(engine.close);
    expect(data.statsFor('1'), (plays: 9, skips: 2, lastPlayed: old));
    // Data saved by an older version has no skips.
    expect(data.statsFor('2'), (plays: 4, skips: null, lastPlayed: null));

    engine
      ..record('/m/a.mp3', PlayOutcome.play, at: now)
      ..record('/m/a.mp3', PlayOutcome.skip, at: now);
    final expected = (plays: 10, skips: 3, lastPlayed: now);
    expect(data.statsFor('1'), expected);
    expect(SyncData.decode(data.encode()).statsFor('1'), expected);

    // Sent, but the new manifest isn't here yet: the numbers stay.
    await engine.uploadStats(
      FoundPc(
        host: '127.0.0.1',
        port: server.port,
        pcId: 'pc',
        name: 'PC',
        pairing: false,
        viaUsb: true,
      ),
    );
    expect(data.log, isEmpty);
    expect(data.statsFor('1'), expected);
    expect(SyncData.decode(data.encode()).statsFor('1'), expected);
  });

  test('relativePath stays inside the music folder', () {
    final data = SyncData()..musicFolder = '/m/PC/';
    expect(data.relativePath('/m/PC/a/b.mp3'), 'a/b.mp3');
    expect(data.relativePath('/m/PCX/b.mp3'), isNull);
    expect(data.relativePath('/other/b.mp3'), isNull);
  });
}
