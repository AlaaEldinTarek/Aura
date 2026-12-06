// consistency_80 ("Regular Prayer", 80% or more for 30 days) needs real tracking:
// a fresh account with one logged prayer (1 of 1 = 100%) must not earn it.
import 'package:aura_app/core/services/achievement_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one logged prayer is not enough, even at 100%', () {
    expect(consistency80Qualifies(completionRate: 1.0, completedPrayers: 1), isFalse);
  });

  test('a few days of perfect tracking is not enough', () {
    expect(consistency80Qualifies(completionRate: 1.0, completedPrayers: 25), isFalse);
  });

  test('119 completed prayers is still short', () {
    expect(consistency80Qualifies(completionRate: 0.9, completedPrayers: 119), isFalse);
  });

  test('30 days at 80% qualifies', () {
    expect(consistency80Qualifies(completionRate: 0.8, completedPrayers: 120), isTrue);
  });

  test('enough prayers but a rate below 80% does not qualify', () {
    expect(consistency80Qualifies(completionRate: 0.79, completedPrayers: 150), isFalse);
  });
}
