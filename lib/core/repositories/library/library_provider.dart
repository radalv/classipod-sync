import 'dart:io';
import 'dart:isolate';

import 'package:classipod/core/providers/device_directory_provider.dart';
import 'package:classipod/core/repositories/library/library_repository.dart';
import 'package:classipod/core/repositories/library/library_source.dart';
import 'package:classipod/core/repositories/library/metadata_worker_stub.dart'
    if (dart.library.io) 'package:classipod/core/repositories/library/metadata_worker.dart';
import 'package:classipod/core/repositories/library/sources/file_access.dart';
import 'package:classipod/core/repositories/library/sources/file_library_source.dart';
import 'package:classipod/core/repositories/library/sources/media_store_source.dart';
import 'package:classipod/core/sync/sync_store.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  final directory = ref.read(deviceDirectoryProvider).requireValue;
  final files = FileLibrarySource(
    authorize: authorizeFileLocations,
    pickLocations: () async {
      if (Platform.isIOS || Platform.isMacOS) {
        return pickMusicDirectory();
      }
      final path = await FilePicker.getDirectoryPath(
        dialogTitle: 'Select Music Directory',
        windowsOptions: const WindowsOptions(lockParentWindow: true),
        linuxOptions: const LinuxOptions(lockParentWindow: true),
        initialDirectory: directory.musicFolderPath,
      );
      return path == null ? null : {'directory': path};
    },
  );
  MetadataWorker? worker;
  return LibraryRepository(
    artworkDirectory:
        '${directory.documentsDirectory.path}/ClassiPod/artwork-v1',
    // With a music folder chosen for PC sync, the library is that folder
    // (read directly, so songs appear without waiting for Android's index).
    discover: Platform.isAndroid
        ? () async {
            final folder = (await SyncStore.load()).musicFolder;
            if (folder == null) return discoverMediaStore();
            final found = await Isolate.run(
              () => discoverFileLocations({'directory': folder}),
            );
            return LibrarySnapshot(
              songs: found.songs,
              volumes: found.volumes,
              complete: true,
            );
          }
        : files.discover,
    selectSource: Platform.isAndroid ? null : files.selectAgain,
    adjust: () async {
      final data = await SyncStore.load();
      if (!data.paired && data.ratings.isEmpty) return null;
      return (song) => SyncStore.adjust(data, song);
    },
    afterLoad: (songs) async {
      final data = await SyncStore.load();
      if (data.playlists.isEmpty && !data.paired) return;
      await SyncStore.applyPlaylists(data, songs);
    },
    readTags: (uri, {artworkDirectory}) async {
      worker ??= await MetadataWorker.start();
      return worker!.read(uri, artworkDirectory: artworkDirectory);
    },
    closeReader: () async {
      final previous = worker;
      worker = null;
      await previous?.close();
    },
  );
});
