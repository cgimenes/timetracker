import 'package:flutter/material.dart';

import 'theme.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/budget.dart';
import '../settings/app_settings.dart';
import '../state/derived.dart';
import 'palette.dart';
import 'budgets/goal_habit_calendar.dart';
import 'goal_dialog.dart';
import 'time_display.dart';
import 'ui_actions.dart';

const _everyDay = BudgetWindow.recurring(BudgetPeriod.daily);

/// Daily goals in Settings: hours to reach every day, one per account. They
/// are saved in the app settings, not in `budget.journal`, and shown on the
/// Track screen.
class DailyGoalsSection extends ConsumerWidget {
  const DailyGoalsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Sorted by account, with the time done today.
    final goals = ref.watch(dailyGoalProgressProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            'Daily goals',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Hours to reach every day for a account, shown on the Track '
            'screen. Kept in the app, not in the files.',
          ),
        ),
        if (goals.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('No daily goals'),
          ),
        for (final g in goals)
          _DailyGoalTile(
            g,
            onEdit: () => _edit(context, ref, g.budget),
            onRemove: () => _confirmRemove(context, ref, g.account),
          ),
        // Same button as "Add goal" in the cards below.
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: TextButton.icon(
              key: const Key('add-daily-goal'),
              icon: const Icon(Icons.add),
              label: const Text('Add daily goal'),
              onPressed: () => _edit(context, ref, null),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, Budget? old) async {
    final result = await showDialog<Budget>(
      context: context,
      builder: (_) => GoalDialog(
        window: _everyDay,
        old: old,
        lockPeriod: true,
        title: old == null ? 'Add daily goal' : 'Edit daily goal',
      ),
    );
    if (result == null || !context.mounted) return;
    final settings = ref.read(settingsProvider.notifier);
    await guard(context, () async {
      await settings.setDailyGoal(result.account, result.amount);
      if (old != null && old.account != result.account) {
        await settings.removeDailyGoal(old.account);
      }
    });
  }

  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    String account,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove daily goal?'),
        content: Text(account),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('daily-goal-remove-confirm'),
            style: destructiveFilledStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await ref.read(settingsProvider.notifier).removeDailyGoal(account);
  }
}

class _DailyGoalTile extends ConsumerStatefulWidget {
  const _DailyGoalTile(
    this.goal, {
    required this.onEdit,
    required this.onRemove,
  });

  final BudgetProgress goal;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  ConsumerState<_DailyGoalTile> createState() => _DailyGoalTileState();
}

class _DailyGoalTileState extends ConsumerState<_DailyGoalTile> {
  bool _showHabit = false;

  @override
  Widget build(BuildContext context) {
    final g = widget.goal;
    final display = ref.watch(timeDisplayProvider);
    final brightness = Theme.of(context).brightness;

    return ListTile(
      key: Key('daily-goal-${g.account}'),
      contentPadding: compactTrailingButtonsTilePadding,
      horizontalTitleGap: 8,
      onTap: widget.onEdit,
      title: Row(
        children: [
          Expanded(child: Text(g.account)),
          if (g.achieved)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(
                Icons.check_circle,
                key: Key('daily-goal-achieved-${g.account}'),
                size: 18,
                color: goalAchievedTextColor(brightness),
              ),
            ),
          Text(
            display.goalProgress(g.used, g.allowed),
            style: g.achieved
                ? TextStyle(color: goalAchievedTextColor(brightness))
                : null,
          ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: LinearProgressIndicator(
              key: Key('daily-goal-bar-${g.account}'),
              value: g.fraction,
              color: goalBarColor(achieved: g.achieved, brightness: brightness),
            ),
          ),
          if (_showHabit) GoalHabitCalendar(g.budget),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: Key('daily-goal-habit-toggle-${g.account}'),
            tooltip: _showHabit ? 'Hide habit' : 'Show habit',
            visualDensity: VisualDensity.compact,
            icon: Icon(_showHabit ? Icons.expand_less : Icons.calendar_month),
            onPressed: () => setState(() => _showHabit = !_showHabit),
          ),
          IconButton(
            key: Key('daily-goal-remove-${g.account}'),
            tooltip: 'Remove',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.delete_outline, color: destructiveColor(context)),
            onPressed: widget.onRemove,
          ),
        ],
      ),
    );
  }
}
