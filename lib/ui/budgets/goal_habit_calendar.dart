import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/budget.dart';
import '../../settings/app_settings.dart';
import '../../state/clock.dart';
import '../../state/derived.dart';
import '../format.dart';
import '../palette.dart';
import '../time_display.dart';

const _weekdayInitials = {
  DateTime.monday: 'M',
  DateTime.tuesday: 'T',
  DateTime.wednesday: 'W',
  DateTime.thursday: 'T',
  DateTime.friday: 'F',
  DateTime.saturday: 'S',
  DateTime.sunday: 'S',
};

/// Habit tracker of a daily goal: the days of the current month, each shaded
/// by how much of the goal was reached.
class GoalHabitCalendar extends ConsumerWidget {
  const GoalHabitCalendar(this.budget, {super.key});

  final Budget budget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habit = ref.watch(goalHabitProvider(budget));
    final weekStart = ref.watch(settingsProvider.select((s) => s.weekStart));
    final now = ref.watch(nowProvider);
    final today = DateTime(now.year, now.month, now.day);
    final textTheme = Theme.of(context).textTheme;
    final display = ref.watch(timeDisplayProvider);

    final days = habit.days;
    final reached = days.where((d) => d.achieved).length;
    final passed = days.where((d) => d.done != null).length;
    final blanks = (days.first.day.weekday - weekStart.weekday + 7) % 7;
    final weekdays = [
      for (var i = 0; i < 7; i++) (weekStart.weekday - 1 + i) % 7 + 1,
    ];

    return Padding(
      key: Key('goal-habit-${budget.account}'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final weekday in weekdays)
                Expanded(
                  child: Center(
                    child: Text(
                      _weekdayInitials[weekday]!,
                      style: textTheme.labelSmall,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            children: [
              for (var i = 0; i < blanks; i++) const SizedBox.shrink(),
              for (final day in days)
                _DayCell(
                  budget.account,
                  day,
                  display: display,
                  isToday: day.day == today,
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Streak: ${habit.streak} ${habit.streak == 1 ? 'day' : 'days'}'
              ' · $reached/$passed days this month',
              key: Key('goal-habit-summary-${budget.account}'),
              style: textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell(
    this.account,
    this.habit, {
    required this.display,
    required this.isToday,
  });

  final String account;
  final HabitDay habit;
  final TimeDisplay display;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final future = habit.done == null;

    final fill = habit.achieved
        ? goalBarColor(achieved: true, brightness: brightness)
        : goalBarColor(
            achieved: false,
            brightness: brightness,
          ).withValues(alpha: habit.fraction);
    final textColor = habit.achieved
        ? onPalette(fill)
        : future
        ? scheme.onSurface.withValues(alpha: 0.38)
        : scheme.onSurface;

    return Tooltip(
      message:
          '${formatDate(habit.day)}\n'
          '${display.goalProgress(habit.done ?? Duration.zero, habit.goal)}',
      triggerMode: TooltipTriggerMode.tap,
      child: Container(
        key: Key('goal-habit-day-$account-${habit.day.day}'),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: future ? null : fill,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isToday ? scheme.outline : scheme.outlineVariant,
            width: isToday ? 2 : 1,
          ),
        ),
        child: Text(
          '${habit.day.day}',
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: textColor),
        ),
      ),
    );
  }
}
