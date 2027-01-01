import 'package:classipod/core/constants/assets.dart';
import 'package:classipod/core/constants/keys.dart';
import 'package:classipod/features/device/widgets/device_controls.dart';
import 'package:classipod/features/device/widgets/device_orientation_policy.dart';
import 'package:classipod/features/device/widgets/device_screen.dart';
import 'package:classipod/features/now_playing/widgets/now_playing_art_panel.dart';
import 'package:classipod/features/settings/controller/settings_preferences_controller.dart';
import 'package:classipod/features/settings/models/device_color.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DeviceFrame extends ConsumerWidget {
  /// Room for the screen and the largest click wheel.
  static const Size _sideBySideDeviceSize = Size(450, 730);

  /// Behind the album art on tablets, whatever the iPod's color.
  static const _darkBackground = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF2A2A2D), Color(0xFF0C0C0E)],
  );

  final Widget child;

  const DeviceFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    final DeviceColor deviceColor = ref.watch(
      settingsPreferencesControllerProvider.select((e) => e.deviceColor),
    );
    final deviceColorStyle = deviceColor.style;
    final solidFrameColor = deviceColorStyle.solidFrameColor;

    // The global keys keep the screen's state when a tablet is turned.
    final device = Column(
      children: [
        DeviceScreen(key: deviceScreenGlobalKey, child: child),
        const Spacer(flex: 2),
        DeviceControls(key: deviceControlsGlobalKey),
        const Spacer(),
      ],
    );

    final sideBySide = useSideBySideLayout(size);
    final deviceCase = DecoratedBox(
      decoration: BoxDecoration(
        color: solidFrameColor,
        image: solidFrameColor == null
            ? DecorationImage(
                image: const AssetImage(Assets.noiseImage),
                fit: BoxFit.cover,
                opacity: deviceColorStyle.noiseOpacity,
              )
            : null,
        gradient: solidFrameColor == null
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: deviceColorStyle.frameGradientColors,
              )
            : null,
      ),
      child: const _EdgeShadows(),
    );

    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        if (sideBySide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: ClipRect(child: deviceCase)),
              const Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: _darkBackground),
                ),
              ),
            ],
          )
        else
          deviceCase,
        SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 30, 20, 20),
          child: sideBySide
              ? Row(
                  children: [
                    Expanded(
                      // Scaled as one piece, so that the largest wheel fits
                      // on short tablets too.
                      child: FittedBox(
                        child: SizedBox(
                          width: _sideBySideDeviceSize.width,
                          height: _sideBySideDeviceSize.height,
                          child: device,
                        ),
                      ),
                    ),
                    const SizedBox(width: 40),
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24),
                        child: NowPlayingArtPanel(),
                      ),
                    ),
                  ],
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxHeight: 960,
                      maxWidth: 450,
                    ),
                    child: device,
                  ),
                ),
        ),
      ],
    );
  }
}

/// The dark rim that makes the case look rounded.
class _EdgeShadows extends StatelessWidget {
  const _EdgeShadows();

  static const _shadow = SizedBox(
    width: 20,
    height: 20,
    child: DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: [BoxShadow(blurRadius: 100, spreadRadius: 1)],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => const Stack(
    fit: StackFit.expand,
    clipBehavior: Clip.none,
    children: [
      Positioned(top: 0, left: 0, right: 0, child: _shadow),
      Positioned(bottom: 0, left: 0, right: 0, child: _shadow),
      Positioned(left: 0, top: 0, bottom: 0, child: _shadow),
      Positioned(right: 0, top: 0, bottom: 0, child: _shadow),
    ],
  );
}
