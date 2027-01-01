import 'dart:collection';

import 'package:classipod/core/models/music_metadata.dart';
import 'package:classipod/core/providers/filtered_audio_files_provider.dart';
import 'package:classipod/core/sync/sync_data.dart';
import 'package:classipod/core/sync/sync_store.dart';
import 'package:classipod/core/utils/name_order.dart';
import 'package:classipod/features/music/album/providers/album_details_provider.dart';
import 'package:classipod/features/music/artists/providers/artist_names_provider.dart';
import 'package:classipod/features/music/songs/provider/songs_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('names in the order iTunes showed them', () {
    // (name, sort name), as seen in iTunes 10.7. The last two are artists.
    const inOrder = <(String, String?)>[
      ('¿A Cambio De Qué?', 'a Cambio De Qué?'),
      ('A Lo Loco', 'a Lo Loco'),
      ("Ain't Your Mama", "Ain't Your Mama"),
      ('Assassin', null),
      ('*~Asterisk~  (Bleach Openning)', null),
      ("Baby's got a temper", null),
      ('Baby Baby Baby', null),
      ('Chá-Chá-Chá', null),
      ('Cha Cha', null),
      ("Don't You Worry Child", null),
      ('Don Federico', null),
      ('Don’t Stop The Party', null),
      ('100 Million Miles', 'HUNDRED MILLION MILES'),
      ("¿Qué Te'tá Pasando?", null),
      ('Que Te Lo Empujen', null),
      ('¿Qué Te Pica?', null),
      ('Que Te Pongo', null),
      ("Rock 'n' Roll Train", null),
      ('Rock & Roll All Night', null),
      ('Simoriah', null),
      ('(You Make Me Feel Like) A Natural Woman', null),
      ('You Make Me Sick', null),
      ('Zombie', null),
      ('술래잡기', null),
      ('7HORSE', null),
      ('!!!', null),
    ];
    final keys = [for (final (name, sort) in inOrder) sortKey(name, sort)];
    expect(keys, [...keys]..sort());
    expect(keys.toSet(), hasLength(keys.length));
  });

  test('articles only count when the sort name has them', () {
    expect(sortKey('The Killers'), sortKey('Killers'));
    expect(sortKey('A Dios Le Pido', 'a Dios'), startsWith(sortKey('a', 'a')));
    expect(sortKey('A'), sortKey('a'));
    expect(sortKey('The !!!'), sortKey('the', 'the !!!'));
  });

  test('the letter shown while scrolling', () {
    expect(sortInitial('¿Qué?'), 'Q');
    expect(sortInitial('Ñejo'), 'N');
    expect(sortInitial('100 Miles', 'Hundred'), 'H');
    expect(sortInitial('100 Miles'), '1');
    expect(sortInitial(''), '');
  });

  test('songs, artists and albums use the sort names from the PC', () async {
    final data = SyncData()
      ..musicFolder = '/m'
      ..files = {
        for (final n in ['1', '2', '3', '4']) '$n.mp3': SyncedFile(n, 1),
      }
      ..sortNames = {
        '1': const SortNames(
          name: 'HUNDRED',
          artist: 'Fifty Cent',
          album: 'Zebra',
        ),
        '2': const SortNames(artist: 'PRODIGY ft. Bee'),
      };
    final saved = SyncData.decode(data.encode());
    expect(saved.sortNames, data.sortNames);

    MusicMetadata song(String id, String name, List<String> artists) =>
        SyncStore.adjust(
          saved,
          MusicMetadata(
            filePath: '/m/$id.mp3',
            trackName: name,
            trackArtistNames: artists,
            albumName: 'Album $id',
          ),
        );
    final container = ProviderContainer(
      overrides: [
        filteredAudioFilesProvider.overrideWith(
          (_) async => UnmodifiableListView([
            song('1', '100 Miles', ['50 CENT']),
            song('2', '¡Joder!', ['THE PRODIGY', 'BEE']),
            song('3', 'Gato', ['ZZ TOP']),
            song('4', 'Gato', ['ABBA']),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(filteredAudioFilesProvider.future);

    expect(
      container
          .read(songsProvider)
          .map((s) => '${s.trackName} ${s.trackArtistNames!.first}'),
      ['Gato ABBA', 'Gato ZZ TOP', '100 Miles 50 CENT', '¡Joder! THE PRODIGY'],
    );
    expect(container.read(artistNamesProvider), [
      'ABBA',
      '50 CENT',
      'THE PRODIGY',
      'ZZ TOP',
    ]);
    expect(container.read(albumDetailsProvider).map((a) => a.albumName), [
      'Album 2',
      'Album 3',
      'Album 4',
      'Album 1',
    ]);
  });
}
