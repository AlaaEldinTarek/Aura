import 'package:flutter/widgets.dart';

/// How often a visible Windows app asks Firestore for changes made on another
/// device. Gaining focus refreshes too (`main_wrapper_screen.dart`). Every
/// refresh reads the whole list again, so keep this slow (F47g).
const kDesktopRefreshInterval = Duration(minutes: 5);

/// False while the window is minimized or hidden in the tray.
bool isAppVisible() => switch (WidgetsBinding.instance.lifecycleState) {
      null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
      _ => false,
    };

/// One event per [interval] while [visible].
Stream<void> desktopRefreshTicks({
  Duration interval = kDesktopRefreshInterval,
  bool Function() visible = isAppVisible,
}) =>
    Stream<void>.periodic(interval).where((_) => visible());
