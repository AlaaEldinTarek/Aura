import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// A34-5 (docs/designs/fix-a34-ui.md): the full-screen adhan keeps its buttons
/// off the navigation bar on edge-to-edge Android 15+, and nothing else changes.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  final activity = read(
      'android/app/src/main/kotlin/com/aura/hala/AdhanFullScreenActivity.kt');
  final layout =
      read('android/app/src/main/res/layout/activity_adhan_fullscreen.xml');

  test('the layout keeps its own 48 dp bottom and 16 dp top margins', () {
    expect(layout, contains('android:layout_marginBottom="48dp"'));
    expect(layout, contains('android:layout_marginTop="16dp"'));
  });

  test('insets are registered after setContentView and only on Android 15+',
      () {
    expect(
        activity.indexOf('applySystemBarInsets()'),
        greaterThan(activity
            .indexOf('setContentView(R.layout.activity_adhan_fullscreen)')));
    expect(activity, contains('setOnApplyWindowInsetsListener'));
    expect(
        activity, contains('private const val EDGE_TO_EDGE_FORCED_SDK = 35'));
    expect(
        activity,
        contains(
            'if (Build.VERSION.SDK_INT < EDGE_TO_EDGE_FORCED_SDK) return'));
  });

  test('the insets are added to the base margins, not replacing them', () {
    expect(activity, contains('dismissLp.topMargin = baseTop + top'));
    expect(activity, contains('buttonsLp.bottomMargin = baseBottom + bottom'));
  });

  test('launch flags and button actions are untouched', () {
    expect(activity, contains('FLAG_SHOW_WHEN_LOCKED'));
    expect(activity, contains('FLAG_TURN_SCREEN_ON'));
    expect(activity, contains('R.id.btnVibrateAlways'));
    expect(activity, contains('R.id.btnKeepVibrate'));
  });
}
