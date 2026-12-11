import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/metrics.dart';
import '../../state/derived.dart';
import '../format.dart';
import '../time_display.dart';

/// `2026-10-30`, `2026-10-26 - 2026-11-01` or `Oct 2026`.
String periodLabel(PeriodKind kind, DateRange range) {
  switch (kind) {
    case PeriodKind.today:
      return formatDate(range.start);
    case PeriodKind.week:
      final last = DateTime(range.end.year, range.end.month, range.end.day - 1);
      return '${formatDate(range.start)} - ${formatDate(last)}';
    case PeriodKind.month:
      return '${monthNames[range.start.month - 1]} ${range.start.year}';
  }
}

/// Time per account for the selected period.
class PeriodCard extends ConsumerWidget {
  const PeriodCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(selectedMetricsProvider);
    final textTheme = Theme.of(context).textTheme;
    final display = ref.watch(timeDisplayProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('Total', style: textTheme.titleMedium)),
                Text(
                  display.time(metrics.total),
                  key: const Key('total'),
                  style: textTheme.titleMedium,
                ),
              ],
            ),
            if (metrics.rows.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('No time tracked'),
              ),
            for (final row in metrics.rows)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(child: Text(row.account)),
                    Text(display.time(row.duration)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
