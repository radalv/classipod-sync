import 'dart:math';

import 'package:classipod/core/constants/assets.dart';
import 'package:classipod/core/widgets/artwork_image.dart';
import 'package:classipod/features/music/album/providers/album_details_provider.dart';
import 'package:classipod/features/now_playing/provider/now_playing_details_provider.dart';
import 'package:classipod/features/now_playing/widgets/song_stats_bar.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The current song's album art, large, standing on its own reflection. The
/// song's statistics are halfway between the artwork and the bottom.
class NowPlayingArtPanel extends ConsumerWidget {
  /// Height of the reflection compared to the artwork.
  static const double reflectionRatio = 0.3;

  static const double _statsGap = 12;

  const NowPlayingArtPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(
      nowPlayingDetailsProvider.select((value) => value.currentMetadata),
    );
    if (song == null) return const SizedBox.shrink();
    final path = ref.watch(songAlbumArtworkProvider(song));

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = min(
          constraints.maxWidth,
          (constraints.maxHeight - _statsGap - SongStatsBar.height) /
              (1 + reflectionRatio),
        );
        final below = side * reflectionRatio + _statsGap + SongStatsBar.height;
        return Center(
          child: SizedBox(
            width: side,
            height: side + below,
            child: Stack(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: _ReflectedArt(
                    // Songs of one album share the picture, so it stays still.
                    key: ValueKey(path),
                    image: artworkImage(ref, path),
                    side: side,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: side + (below - SongStatsBar.height) / 2,
                  child: SongStatsBar(song: song),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ReflectedArt extends StatelessWidget {
  final ImageProvider image;
  final double side;

  const _ReflectedArt({super.key, required this.image, required this.side});

  @override
  Widget build(BuildContext context) {
    final artwork = Image(
      image: image,
      width: side,
      height: side,
      fit: BoxFit.contain,
      // Covers that aren't square must still touch their reflection.
      alignment: Alignment.bottomCenter,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => Image.asset(
        Assets.defaultAlbumCoverImage,
        width: side,
        height: side,
        fit: BoxFit.contain,
        alignment: Alignment.bottomCenter,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        artwork,
        ExcludeSemantics(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x80FFFFFF), Color(0x00FFFFFF)],
            ).createShader(bounds),
            child: ClipRect(
              child: SizedBox(
                width: side,
                height: side * NowPlayingArtPanel.reflectionRatio,
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: side,
                  maxHeight: side,
                  child: Transform.flip(flipY: true, child: artwork),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
