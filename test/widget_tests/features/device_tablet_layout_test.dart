import 'dart:io';

import 'package:classipod/core/models/music_metadata.dart';
import 'package:classipod/core/models/playback_shuffle_mode.dart';
import 'package:classipod/core/sync/song_stats.dart';
import 'package:classipod/core/sync/sync_data.dart';
import 'package:classipod/features/device/widgets/device_controls.dart';
import 'package:classipod/features/device/widgets/device_frame.dart';
import 'package:classipod/features/device/widgets/device_orientation_policy.dart';
import 'package:classipod/features/device/widgets/device_screen.dart';
import 'package:classipod/features/now_playing/models/now_playing_model.dart';
import 'package:classipod/features/now_playing/provider/now_playing_details_provider.dart';
import 'package:classipod/features/now_playing/widgets/now_playing_art_panel.dart';
import 'package:classipod/features/now_playing/widgets/song_stats_bar.dart';
import 'package:classipod/features/settings/controller/settings_preferences_controller.dart';
import 'package:classipod/features/settings/models/click_wheel_sensitivity.dart';
import 'package:classipod/features/settings/models/click_wheel_size.dart';
import 'package:classipod/features/settings/models/device_color.dart';
import 'package:classipod/features/settings/models/settings_preferences_model.dart';
import 'package:classipod/l10n/generated/app_localizations.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _covers = [
  '${Directory.current.path}/test/test_files/ClassiPod/thumbnails/FadedbyAlanWalker.jpg',
  '${Directory.current.path}/test/test_files/ClassiPod/thumbnails/SpectrebyAlanWalker.jpg',
];

class _Details extends NowPlayingDetailsNotifier {
  _Details(this.hasSong);

  final bool hasSong;

  @override
  NowPlayingModel build() => NowPlayingModel(
    currentIndex: 0,
    isPlaying: true,
    nowPlayingType: NowPlayingType.songs,
    currentMetadata: hasSong
        ? MusicMetadata(trackName: 'One', thumbnailPath: _covers[0], rating: 7)
        : null,
    metadataList: const [],
    shuffleMode: PlaybackShuffleMode.off,
    loopMode: .off,
  );

  void next() => state = state.copyWith(
    currentMetadata: MusicMetadata(trackName: 'Two', thumbnailPath: _covers[1]),
  );
}

class _SettingsModel extends Fake implements SettingsPreferencesModel {
  @override
  DeviceColor get deviceColor => DeviceColor.silver;

  @override
  ClickWheelSize get clickWheelSize => ClickWheelSize.large;

  @override
  ClickWheelSensitivity get clickWheelSensitivity =>
      ClickWheelSensitivity.medium;

  @override
  bool get isTouchScreenEnabled => true;
}

class _Settings extends SettingsPreferencesControllerNotifier {
  @override
  SettingsPreferencesModel build() => _SettingsModel();
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => setState(() => taps++),
    child: Center(child: Text('taps $taps')),
  );
}

void main() {
  const landscape = Size(1280, 800);
  const portrait = Size(800, 1280);

  void resize(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
  }

  Future<ProviderContainer> mount(
    WidgetTester tester,
    Size size, {
    bool hasSong = true,
    SongStats? stats,
  }) async {
    addTearDown(tester.view.reset);
    resize(tester, size);
    final container = ProviderContainer(
      overrides: [
        nowPlayingDetailsProvider.overrideWith(() => _Details(hasSong)),
        settingsPreferencesControllerProvider.overrideWith(_Settings.new),
        songStatsProvider.overrideWith((ref, song) => stats),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const CupertinoApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DeviceFrame(child: _Counter()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  List<String> shownCovers(WidgetTester tester) => tester
      .widgetList<Image>(
        find.descendant(
          of: find.byType(NowPlayingArtPanel),
          matching: find.byType(Image),
        ),
      )
      .map((image) => (image.image as FileImage).file.path)
      .toList();

  for (final size in const [
    Size(960, 600),
    Size(1138, 712),
    landscape,
    Size(1024, 768),
  ]) {
    testWidgets('iPod left, album art right at $size', (tester) async {
      await mount(tester, size);

      final middle = size.width / 2;
      final screen = tester.getRect(find.byType(DeviceScreen));
      final wheel = tester.getRect(find.byType(DeviceControls));
      final art = tester.getRect(
        find.descendant(
          of: find.byType(NowPlayingArtPanel),
          matching: find.byType(AnimatedSwitcher),
        ),
      );
      final stats = tester.getRect(find.byType(SongStatsBar));
      // The artwork's reflection is 0.3 of its height.
      final artBottom = art.top + art.height / 1.3;
      expect(stats.top, greaterThan(artBottom));
      expect(
        stats.center.dy - artBottom,
        closeTo((art.height / 1.3 * 0.3 + 12 + SongStatsBar.height) / 2, 1),
      );
      expect(stats.bottom, lessThan(size.height));
      expect(screen.right, lessThan(middle));
      expect(wheel.right, lessThan(middle));
      expect(screen.bottom, lessThan(wheel.top));
      expect(wheel.bottom, lessThan(size.height));
      expect(art.left, greaterThan(middle));
      expect(art.right, lessThan(size.width));
      expect(art.bottom, lessThan(size.height));
      // The artwork and its mirror image.
      expect(shownCovers(tester), [_covers[0], _covers[0]]);
    });
  }

  for (final size in const [portrait, Size(400, 850)]) {
    testWidgets('no art panel at $size', (tester) async {
      await mount(tester, size);
      expect(find.byType(NowPlayingArtPanel), findsNothing);
      expect(find.byType(DeviceControls), findsOne);
    });
  }

  testWidgets('the art follows the song', (tester) async {
    final container = await mount(tester, landscape);
    (container.read(nowPlayingDetailsProvider.notifier) as _Details).next();
    await tester.pumpAndSettle();
    expect(shownCovers(tester), [_covers[1], _covers[1]]);
  });

  testWidgets('shows the statistics of the song', (tester) async {
    await mount(
      tester,
      landscape,
      stats: (plays: 42, skips: 3, lastPlayed: DateTime(2026, 12, 24, 17)),
    );
    for (final text in ['42', '3', 'Dec 24, 2026', 'Plays', 'Skips']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.bySemanticsLabel(RegExp('3.5')), findsOneWidget);
  });

  testWidgets('songs that are not from the PC show dashes', (tester) async {
    await mount(tester, landscape);
    expect(find.text('–'), findsNWidgets(3));
  });

  test('last played text', () {
    final now = DateTime(2026, 12, 31, 18);
    String text(DateTime? date, {int? skips = 0, String locale = 'en'}) =>
        lastPlayedText((plays: 1, skips: skips, lastPlayed: date), now, locale);
    expect(text(DateTime(2026, 12, 31, 9, 5)), startsWith('Today 9:05'));
    expect(text(DateTime(2026, 12, 30, 23)), 'Dec 30, 2026');
    expect(text(DateTime(2026, 12, 30), locale: 'btx'), 'Dec 30, 2026');
    expect(text(null), 'Never');
    expect(text(null, skips: null), '–');
  });

  testWidgets('without a song the right half stays empty', (tester) async {
    await mount(tester, landscape, hasSong: false);
    expect(shownCovers(tester), isEmpty);
    expect(find.byType(DeviceScreen), findsOne);
  });

  testWidgets('turning the tablet keeps the screen where it was', (
    tester,
  ) async {
    await mount(tester, portrait);
    await tester.tap(find.byType(_Counter));
    await tester.pumpAndSettle();
    resize(tester, landscape);
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingArtPanel), findsOne);
    expect(find.text('taps 1'), findsOne);
  });

  testWidgets('phones stay upright, tablets may turn', (tester) async {
    final calls = <List<Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          calls.add(call.arguments as List<Object?>);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    addTearDown(tester.view.reset);
    resize(tester, const Size(400, 850));
    await tester.pumpWidget(const DeviceOrientationPolicy(child: SizedBox()));
    resize(tester, portrait);
    await tester.pump();
    resize(tester, landscape);
    await tester.pump();
    expect(calls, [
      ['DeviceOrientation.portraitUp', 'DeviceOrientation.portraitDown'],
      <Object?>[],
    ]);
  });
}
