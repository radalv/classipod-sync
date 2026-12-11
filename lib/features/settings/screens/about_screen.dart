import 'package:classipod/core/constants/credits.dart';
import 'package:classipod/core/extensions/build_context_extensions.dart';
import 'package:classipod/core/extensions/go_router_extensions.dart';
import 'package:classipod/core/navigation/routes.dart';
import 'package:classipod/core/theme/ipod_typography.dart';
import 'package:classipod/core/providers/filtered_audio_files_provider.dart';
import 'package:classipod/features/device/models/device_action.dart';
import 'package:classipod/features/device/services/device_buttons_service_provider.dart';
import 'package:classipod/features/music/album/providers/album_details_provider.dart';
import 'package:classipod/features/music/artists/providers/artist_names_provider.dart';
import 'package:classipod/features/settings/widgets/about_list_tile.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(deviceButtonsServiceProvider, (prevState, newState) {
      if (newState == null ||
          context.router.locationNamed != Routes.about.name) {
        return;
      } else if (newState == DeviceAction.menu) {
        context.pop();
      }
    });

    // Shrinks to fit the screen, so the credits at the bottom always show.
    return CupertinoPageScaffold(
      child: LayoutBuilder(
        builder: (context, box) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: box.maxWidth,
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.localization.appTitle,
                    style: CupertinoTheme.of(context).textTheme.textStyle
                        .copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: context.appPrimaryTextColor,
                        ),
                  ),
                  const SizedBox(height: 10),
                  AboutListTile(
                    titleText: context.localization.songsScreenTitle,
                    valueText:
                        "${ref.read(filteredAudioFilesProvider).requireValue.length}",
                  ),
                  AboutListTile(
                    titleText: context.localization.artistsScreenTitle,
                    valueText: "${ref.read(artistNamesProvider).length}",
                  ),
                  AboutListTile(
                    titleText: context.localization.albumsScreenTitle,
                    valueText: "${ref.read(albumDetailsProvider).length}",
                  ),
                  AboutListTile(
                    titleText: context.localization.versionAboutScreenTitle,
                    valueText: Credits.version,
                  ),
                  const AboutListTile(
                    titleText: "Made by",
                    valueText: Credits.author,
                  ),
                  const AboutListTile(
                    titleText: "Based on",
                    valueText: Credits.basedOn,
                  ),
                  const AboutListTile(
                    titleText: "Original app by",
                    valueText: Credits.originalAuthor,
                  ),
                  const AboutListTile(
                    titleText: "Licence",
                    valueText: Credits.licenceName,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    "${Credits.authorCopyright}\n${Credits.acknowledgement}\n${Credits.copyright}",
                    textAlign: TextAlign.center,
                    style: IpodTypography.title.copyWith(
                      fontSize: 11,
                      color: context.appPrimaryTextColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
