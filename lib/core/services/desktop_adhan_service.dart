import 'dart:async' show StreamSubscription;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io' show Platform, File;
import 'package:path_provider/path_provider.dart';

/// Plays adhan audio on Windows/macOS/Linux using audioplayers
class DesktopAdhanService {
  DesktopAdhanService._();
  static final DesktopAdhanService instance = DesktopAdhanService._();

  final AudioPlayer _player = AudioPlayer();
  bool _isEnabled = true;
  bool _isInitialized = false;
  StreamSubscription<PlayerState>? _stateSubscription;

  /// True while the adhan is actually playing (from the player's own state
  /// events: true when playback starts, false after stop() or when the file
  /// ends). The tray "Stop Adhan" item follows it.
  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);

  static bool get isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  Future<void> initialize() async {
    if (!isDesktop || _isInitialized) return;
    final prefs = await SharedPreferences.getInstance();
    _isEnabled = prefs.getBool('adhan_enabled') ?? true;
    _isInitialized = true;
    _listenToPlayerState();
    debugPrint('DesktopAdhanService: Initialized (enabled: $_isEnabled)');
  }

  /// Subscribes once to the player state. Also called from [playAdhan], so the
  /// flag works even if [initialize] has not run yet (e.g. a tray test adhan).
  void _listenToPlayerState() {
    _stateSubscription ??= _player.onPlayerStateChanged.listen(
      (state) => isPlaying.value = state == PlayerState.playing,
      onError: (Object e) =>
          debugPrint('DesktopAdhanService: Player state error - $e'),
    );
  }

  Future<void> playAdhan(String prayerName) async {
    if (!isDesktop) return;
    _listenToPlayerState();
    if (!_isEnabled) {
      debugPrint('DesktopAdhanService: Adhan disabled, skipping');
      return;
    }

    try {
      await _player.stop();

      // Try downloaded adhan file first (same path audioplayers would use on desktop)
      final docDir = await getApplicationDocumentsDirectory();
      final downloadedFile = File('${docDir.path}/adhans/$prayerName.mp3');
      if (await downloadedFile.exists()) {
        await _player.play(DeviceFileSource(downloadedFile.path));
        debugPrint('DesktopAdhanService: Playing downloaded adhan for $prayerName');
        return;
      }

      // Fallback to bundled adhan asset
      await _player.play(AssetSource('audio/adhan.mp3'));
      debugPrint('DesktopAdhanService: Playing bundled adhan for $prayerName');
    } catch (e) {
      debugPrint('DesktopAdhanService: Error playing adhan - $e');
    }
  }

  Future<void> stop() async {
    try {
      // No seek here: with the default ReleaseMode.release, stop() releases the
      // source on Windows, so a following seek never gets its "seeked" event and
      // times out after 30 s. The next play() sets a new source and starts at 0.
      await _player.stop();
    } catch (e) {
      debugPrint('DesktopAdhanService: Error stopping adhan - $e');
    }
  }

  void setEnabled(bool enabled) {
    _isEnabled = enabled;
  }

  void dispose() {
    _stateSubscription?.cancel();
    _player.dispose();
  }
}
