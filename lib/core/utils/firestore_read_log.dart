import 'package:flutter/foundation.dart';

/// F47g measurement helper. Logs how many Firestore documents a query returned
/// so reads per user action can be counted from logcat.
///
/// Debug builds only: `kDebugMode` is a compile-time false in release builds,
/// so nothing is logged there. Read the numbers with
/// `adb logcat -s flutter | Select-String F47g`.
/// Remove with the F47g fix (docs/designs/measure-f47g.md).
class FirestoreReadLog {
  const FirestoreReadLog._();

  /// One query result: [label] names the query, [docs] is the document count.
  static void note(String label, int docs) {
    if (kDebugMode) debugPrint('[F47g] $label docs=$docs');
  }

  /// A marker line so a reader can group the query lines of one user action.
  static void start(String label) {
    if (kDebugMode) debugPrint('[F47g] --- $label start');
  }
}
