import 'package:flutter/material.dart';

import '../theme.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/account.dart';
import '../../core/metrics.dart';
import '../../data/providers.dart';
import '../../settings/app_settings.dart';
import '../../state/clock.dart';
import '../../state/derived.dart';
import '../../state/entries.dart';
import '../choose_folder.dart';

import '../load_error.dart';
import 'metrics_chart.dart';
import 'period_card.dart';

/// Time per account for the day, week or month chosen at the top, grouped at
/// the level chosen here.
class MetricsPage extends ConsumerWidget {
  const MetricsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasFolder = ref.watch(treeUriProvider) != null;
    final entries = hasFolder ? ref.watch(entriesProvider) : null;

    return Scaffold(
      body: SafeArea(
        child: !hasFolder
            ? const ChooseFolderPrompt()
            : RefreshIndicator(
                onRefresh: () => ref.read(entriesProvider.notifier).reload(),
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    if (entries!.hasError && !entries.hasValue)
                      LoadErrorCard(entries.error),
                    const _PeriodBar(),
                    const _LevelCard(),
                    const PeriodCard(),
                    const MetricsChart(),
                  ].expand((w) => [w, const SizedBox(height: 12)]).toList(),
                ),
              ),
      ),
    );
  }
}

/// How deep accounts are grouped: level 2 turns `work:acme:dev` into
/// `work:acme`.
class _LevelCard extends ConsumerWidget {
  const _LevelCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level = ref.watch(settingsProvider.select((s) => s.metricsLevel));
    final notifier = ref.read(settingsProvider.notifier);

    return Card(
      child: ListTile(
        contentPadding: trailingButtonTilePadding,
        title: const Text('Level'),
        subtitle: Text(
          'Totals are grouped by account depth. '
          'work:acme:dev at level $level is ${truncateAccount('work:acme:dev', level)}.',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: const Key('level-minus'),
              icon: const Icon(Icons.remove),
              onPressed: level > 1
                  ? () => notifier.setMetricsLevel(level - 1)
                  : null,
            ),
            Text('$level', key: const Key('level')),
            IconButton(
              key: const Key('level-plus'),
              icon: const Icon(Icons.add),
              onPressed: () => notifier.setMetricsLevel(level + 1),
            ),
          ],
        ),
      ),
    );
  }
}

/// Day, Week or Month, and which one: previous and next, a date picker and a
/// jump back to the current one.
class _PeriodBar extends ConsumerWidget {
  const _PeriodBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(metricsPeriodProvider);
    final range = ref.watch(metricsRangeProvider);
    final today = ref.watch(nowProvider);
    final notifier = ref.read(metricsPeriodProvider.notifier);
    final isCurrent = !range.end.isBefore(today) && !range.start.isAfter(today);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
        child: Column(
          children: [
            SegmentedButton<PeriodKind>(
              key: const Key('metrics-period'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: PeriodKind.today, label: Text('Day')),
                ButtonSegment(value: PeriodKind.week, label: Text('Week')),
                ButtonSegment(value: PeriodKind.month, label: Text('Month')),
              ],
              selected: {selected.kind},
              onSelectionChanged: (s) => notifier.setKind(s.first),
            ),
            Row(
              children: [
                IconButton(
                  key: const Key('metrics-prev'),
                  tooltip: 'Previous',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => notifier.shift(-1),
                ),
                Expanded(
                  child: TextButton(
                    key: const Key('metrics-date'),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: selected.date,
                        firstDate: DateTime(today.year - 5),
                        lastDate: DateTime(today.year, today.month, today.day),
                      );
                      if (picked != null) notifier.set(picked);
                    },
                    child: Text(
                      periodLabel(selected.kind, range),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('metrics-next'),
                  tooltip: 'Next',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: isCurrent ? null : () => notifier.shift(1),
                ),
                TextButton(
                  key: const Key('metrics-current'),
                  onPressed: isCurrent ? null : notifier.current,
                  child: const Text('Now'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
