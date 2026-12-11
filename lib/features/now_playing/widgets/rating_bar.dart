import 'package:classipod/core/extensions/build_context_extensions.dart';
import 'package:classipod/core/theme/ipod_gradients.dart';
import 'package:classipod/core/widgets/subtle_reflection.dart';
import 'package:cupertino_ui/cupertino_ui.dart';

/// Left half of a star, for half-star ratings.
Widget halfStar(Widget star) => ClipRect(
  child: Align(
    alignment: Alignment.centerLeft,
    widthFactor: 0.5,
    child: star,
  ),
);

class RatingBar extends StatelessWidget {
  /// In half stars (0-10).
  final int currentRating;
  final ValueChanged<int?> onRatingClicked;

  const RatingBar({
    super.key,
    required this.currentRating,
    required this.onRatingClicked,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    Widget star() => SubtleReflection(
      height: 24,
      child: isDark
          ? Icon(
              CupertinoIcons.star_fill,
              size: 24,
              color: context.appRatingIconColor,
            )
          : ShaderMask(
              shaderCallback: IpodGradients.selection.createShader,
              blendMode: BlendMode.srcIn,
              child: const Icon(
                CupertinoIcons.star_fill,
                size: 24,
                color: CupertinoColors.white,
              ),
            ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        5,
        (index) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GestureDetector(
            onTap: () => onRatingClicked((index + 1) * 2),
            child: (currentRating >= (index + 1) * 2)
                ? star()
                : currentRating == index * 2 + 1
                ? SizedBox(
                    width: 24,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: halfStar(star()),
                    ),
                  )
                : SizedBox(
                    height: 24,
                    width: 24,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: context.appSecondaryTextColor,
                          shape: const CircleBorder(),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
