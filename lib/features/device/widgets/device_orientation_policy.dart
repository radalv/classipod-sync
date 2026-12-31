import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether a window of this size belongs to a tablet, the usual Android limit.
bool isTabletSize(Size size) => size.shortestSide >= 600;

/// Whether to show the iPod on the left half and the album art on the right.
bool useSideBySideLayout(Size size) =>
    isTabletSize(size) && size.width > size.height;

/// Keeps phones upright and lets tablets turn.
///
/// Decided from the window, not once at startup, so that foldables follow.
class DeviceOrientationPolicy extends StatefulWidget {
  final Widget child;

  const DeviceOrientationPolicy({super.key, required this.child});

  @override
  State<DeviceOrientationPolicy> createState() =>
      _DeviceOrientationPolicyState();
}

class _DeviceOrientationPolicyState extends State<DeviceOrientationPolicy> {
  bool? _isTablet;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final isMobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    // The window has no size yet on the very first frame.
    if (!isMobile || size.isEmpty) return;
    final isTablet = isTabletSize(size);
    if (isTablet == _isTablet) return;
    _isTablet = isTablet;
    unawaited(
      SystemChrome.setPreferredOrientations(
        // Empty follows the system, including the user's rotation lock.
        isTablet
            ? const []
            : const [
                DeviceOrientation.portraitUp,
                DeviceOrientation.portraitDown,
              ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
