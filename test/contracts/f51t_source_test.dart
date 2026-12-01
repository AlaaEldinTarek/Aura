import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Source-text test for F51t (docs/designs/fix-focus-done-task-card.md, decision 2).
/// "Done" in Focus Mode only completes: when the Tasks screen applies the completion that native Focus Mode saved, it
/// must pass `onlyComplete: true`, so a task already completed (card Done, widget) is not un-completed. The rule
/// itself (`shouldApplyDone`) is tested in the pending-task-done tests.
void main() {
  test('_checkFocusTaskCompleted completes only (never toggles a completed task back)', () {
    final s = File('lib/features/tasks/tasks_screen.dart').readAsStringSync().replaceAll('\r\n', '\n');
    final start = s.indexOf('Future<void> _checkFocusTaskCompleted() async {');
    expect(start, isNot(-1), reason: '_checkFocusTaskCompleted not found');
    final end = s.indexOf("static const _sortPrefKey", start);
    expect(end, isNot(-1));
    final body = s.substring(start, end);
    final call = body.indexOf('toggleTaskCompletion(');
    expect(call, isNot(-1), reason: 'the completion call is gone');
    final callText = body.substring(call, body.indexOf(');', call));
    expect(callText.contains('onlyComplete: true'), isTrue,
        reason: 'the call must pass onlyComplete: true');
    expect(callText.contains('taskId: completedTaskId'), isTrue);
  });
}
