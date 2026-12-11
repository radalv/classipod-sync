// Runs the phone's sync engine from a PC, for testing against the Music
// Sync app without a phone.
//
//   dart run tool/sync_cli.dart pair <code> <state.json> <musicFolder> [host]
//   dart run tool/sync_cli.dart sync <state.json> [--play <relPath>]...
//                                     [--skip <relPath>]... [--rate <relPath>=<halfStars 0-10>]
//   dart run tool/sync_cli.dart listen <state.json>   (waits for "Sync now")

import 'dart:io';

import 'package:classipod/core/sync/sync_data.dart';
import 'package:classipod/core/sync/sync_engine.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: pair|sync|listen ...');
    exit(2);
  }
  final stateFile = File(args[args[0] == 'pair' ? 2 : 1]);
  final data = SyncData.decode(
    stateFile.existsSync() ? stateFile.readAsStringSync() : null,
  );
  late SyncEngine engine;
  engine = SyncEngine(
    data,
    save: () => stateFile.writeAsString(data.encode()),
  );

  switch (args[0]) {
    case 'pair':
      data.musicFolder = Directory(args[3]).absolute.path;
      final pcs = args.length > 4
          ? [?await engine.hello(args[4])]
          : await engine.findPairablePcs();
      final pc = pcs.where((p) => p.pairing).firstOrNull;
      if (pc == null) {
        stderr.writeln('No PC with pairing open (found ${pcs.length}).');
        exit(1);
      }
      await engine.pair(pc, args[1], name: 'sync_cli');
      print('Paired with ${data.pcName} at ${pc.host} (usb: ${pc.viaUsb})');
    case 'sync':
      final pc = await engine.findPairedPc();
      if (pc == null) {
        stderr.writeln('Paired PC not reachable.');
        exit(1);
      }
      for (var i = 2; i + 1 < args.length; i += 2) {
        final path = '${data.musicFolder}/${args[i + 1]}';
        final ok = switch (args[i]) {
          '--play' => engine.record(path, PlayOutcome.play),
          '--skip' => engine.record(path, PlayOutcome.skip),
          '--rate' => engine.recordRating(
            '${data.musicFolder}/${args[i + 1].split('=').first}',
            int.parse(args[i + 1].split('=').last),
          ),
          _ => false,
        };
        print('${args[i]} ${args[i + 1]}: ${ok ? 'logged' : 'not a PC song'}');
      }
      await stateFile.writeAsString(data.encode());
      final sw = Stopwatch()..start();
      final r = await engine.sync(
        pc,
        onProgress: (p) {
          if (p.stage != 'files' || p.done % 10 == 0) {
            print('${p.stage} ${p.done}/${p.total} ${p.current ?? ''}');
          }
        },
        freeSpaceOf: data.musicFolder,
      );
      print(
        'Done in ${sw.elapsedMilliseconds} ms: downloaded ${r.downloaded}, '
        'deleted ${r.deleted}, on phone ${r.songsOnPhone}, '
        'stats sent ${r.statsSent}, failed ${r.failed.length}',
      );
    case 'listen':
      final pc = await engine.findPairedPc();
      if (pc == null) exit(1);
      engine.onSyncRequest = () => print('PC asked for a sync');
      print('Listening: ${await engine.listen(pc)}');
      await Future<void>.delayed(const Duration(minutes: 2));
  }
  engine.close();
}
