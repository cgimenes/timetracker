import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/metrics.dart';
import '../state/derived.dart';
import 'palette.dart';
import 'time_display.dart';

/// A goal with the time done so far: project, done / goal, and a progress
/// bar that is yellow while in progress and green once achieved.
class GoalProgressRow extends ConsumerWidget {
  const GoalProgressRow(
    this.kind,
    this.progress, {
    this.keyPrefix = '',
    super.key,
  });

  final PeriodKind kind;
  final BudgetProgress progress;
  final String keyPrefix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final display = ref.watch(timeDisplayProvider);
    final brightness = Theme.of(context).brightness;
    final achieved = progress.achieved;

    return Padding(
      key: Key('${keyPrefix}budget-${kind.name}-${progress.account}'),
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(progress.account)),
              if (achieved)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.check_circle,
                    key: Key(
                      '${keyPrefix}goal-achieved-${kind.name}-${progress.account}',
                    ),
                    size: 18,
                    color: goalAchievedTextColor(brightness),
                  ),
                ),
              Text(
                display.goalProgress(progress.used, progress.allowed),
                style: achieved
                    ? TextStyle(color: goalAchievedTextColor(brightness))
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            key: Key('${keyPrefix}goal-bar-${kind.name}-${progress.account}'),
            value: progress.fraction,
            color: goalBarColor(achieved: achieved, brightness: brightness),
          ),
        ],
      ),
    );
  }
}
