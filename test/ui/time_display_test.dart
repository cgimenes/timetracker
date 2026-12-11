import 'package:flutter_test/flutter_test.dart';
import 'package:timetracker/settings/app_settings.dart';
import 'package:timetracker/ui/time_display.dart';

void main() {
  const goal = Duration(hours: 100);
  const used = Duration(hours: 50);

  test('shows real hours by default', () {
    const display = TimeDisplay();
    expect(display.goalProgress(used, goal), '50:00 / 100:00');
    expect(display.changesGoals, isFalse);
  });

  test('the multiplier scales times and chart values', () {
    const display = TimeDisplay(multiplier: 1.5);
    expect(display.goalProgress(used, goal), '75:00 / 150:00');
    expect(display.time(const Duration(hours: 2)), '3:00');
    expect(display.hours(used), 75);
    expect(display.goalDifference(-const Duration(hours: 2), goal), '-3:00');
  });

  test('percent is the share of the goal, whatever the multiplier', () {
    const display = TimeDisplay(goalsAs: GoalsShowAs.percent, multiplier: 1.5);
    expect(display.goalProgress(used, goal), '50%');
    expect(display.goalProgress(const Duration(hours: 120), goal), '120%');
    expect(display.goalDifference(-const Duration(hours: 10), goal), '-10%');
    expect(display.goalValue(used, goal), 50);
    // Hours that are not about a goal are still multiplied.
    expect(display.time(used), '75:00');
  });

  test('percent is rounded down, so 100% means reached', () {
    const display = TimeDisplay(goalsAs: GoalsShowAs.percent);
    expect(
      display.goalProgress(goal - const Duration(minutes: 1), goal),
      '99%',
    );
  });

  test('a goal of zero is 0%', () {
    const display = TimeDisplay(goalsAs: GoalsShowAs.percent);
    expect(display.goalProgress(used, Duration.zero), '0%');
  });
}
