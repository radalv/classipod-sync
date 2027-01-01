import 'package:classipod/core/models/music_metadata.dart';
import 'package:classipod/core/sync/song_stats.dart';
import 'package:classipod/core/sync/sync_data.dart';
import 'package:classipod/core/theme/ipod_typography.dart';
import 'package:classipod/features/now_playing/widgets/rating_bar.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// Plays, skips, last played and rating of a song, in white on the dark side of a tablet.
class SongStatsBar extends ConsumerWidget {
  static const double height = 44;

  final MusicMetadata song;

  const SongStatsBar({super.key, required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(songStatsProvider(song));
    const color = CupertinoColors.white;
    final locale = Localizations.localeOf(context).toString();

    return SizedBox(
      height: height,
      child: Row(
        children: [
          _Stat(label: 'Plays', color: color, value: _count(stats?.plays)),
          _Stat(label: 'Skips', color: color, value: _count(stats?.skips)),
          _Stat(
            label: 'Last Played',
            color: color,
            flex: 3,
            value: Text(lastPlayedText(stats, DateTime.now(), locale)),
          ),
          _Stat(
            label: 'Rating',
            color: color,
            flex: 3,
            value: _Stars(halfStars: song.rating, color: color),
          ),
        ],
      ),
    );
  }

  static Widget _count(int? value) => Text(value == null ? '–' : '$value');
}

/// "Today 5:42 PM", "Dec 24, 2026", "Never", or a dash when not known yet.
String lastPlayedText(SongStats? stats, DateTime now, String locale) {
  if (stats == null) return '–';
  final played = stats.lastPlayed?.toLocal();
  // Without a sync since the app learned to keep dates, there's no telling.
  if (played == null) return stats.skips == null ? '–' : 'Never';
  String format(String locale) => _sameDay(played, now)
      ? 'Today ${DateFormat.jm(locale).format(played)}'
      : DateFormat.yMMMd(locale).format(played);
  try {
    return format(locale);
  } catch (_) {
    // The app has languages that the date library doesn't know.
    return format('en_US');
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final Widget value;
  final Color color;
  final int flex;

  const _Stat({
    required this.label,
    required this.value,
    required this.color,
    this.flex = 2,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: MergeSemantics(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DefaultTextStyle(
                    style: IpodTypography.title.copyWith(color: color),
                    child: value,
                  ),
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: IpodTypography.caption.copyWith(
                  color: color.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stars extends StatelessWidget {
  final int halfStars;
  final Color color;

  const _Stars({required this.halfStars, required this.color});

  @override
  Widget build(BuildContext context) {
    final star = Icon(CupertinoIcons.star_fill, size: 18, color: color);
    return Semantics(
      label: '${halfStars / 2}',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Stack(
                children: [
                  Icon(
                    CupertinoIcons.star_fill,
                    size: 18,
                    color: color.withValues(alpha: 0.2),
                  ),
                  if (halfStars >= i * 2)
                    star
                  else if (halfStars == i * 2 - 1)
                    halfStar(star),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
