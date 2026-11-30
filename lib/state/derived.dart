import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/account.dart';
import '../core/budget.dart';
import '../core/frecency.dart';
import '../core/metrics.dart';
import '../core/timeclock.dart';
import '../data/timeclock_repository.dart';
import '../settings/app_settings.dart';
import 'budgets.dart';
import 'clock.dart';
import 'entries.dart';

List<StoredEntry> _entries(Ref ref) =>
    ref.watch(entriesProvider).value?.entries ?? const [];

/// Running entries, newest first.
final runningProvider = Provider<List<StoredEntry>>(
  (ref) => _entries(ref).where((e) => e.entry.isRunning).toList(),
);

/// Time per account at the configured level, for Today, This week and This
/// month.
final metricsProvider = Provider.family<Metrics, PeriodKind>((ref, kind) {
  final now = nowOf(ref);
  final settings = ref.watch(settingsProvider);
  return computeMetrics(
    _entries(ref).map((e) => e.entry),
    periodRange(kind, now, weekStart: settings.weekStart),
    level: settings.metricsLevel,
    now: now,
  );
});

/// Time per account for a period, grouped at a fixed `level` whatever the
/// Metrics level is.
final levelMetricsProvider = Provider.family<Metrics, (PeriodKind, int)>((
  ref,
  key,
) {
  final now = nowOf(ref);
  final settings = ref.watch(settingsProvider);
  return computeMetrics(
    _entries(ref).map((e) => e.entry),
    periodRange(key.$1, now, weekStart: settings.weekStart),
    level: key.$2,
    now: now,
  );
});

/// Accounts to suggest when starting an entry, best first.
final accountSuggestionsProvider = Provider<List<String>>(
  (ref) => rankAccounts(_entries(ref).map((e) => e.entry), nowOf(ref)),
);

/// How many projects Quick start lists.
const quickStartCount = 3;

/// How many accounts the Quick start modal of a project lists.
const projectRecentCount = 5;

/// Projects for Quick start: the most used ones, by frecency.
final quickStartProjectsProvider = Provider<List<String>>(
  (ref) => rankProjects(
    _entries(ref).map((e) => e.entry),
    nowOf(ref),
  ).take(quickStartCount).toList(),
);

/// The last accounts of a project, newest first, each once with the start of
/// its latest entry, leaving out the ones running now.
final projectRecentAccountsProvider =
    Provider.family<List<({String account, DateTime start})>, String>(
      (ref, project) => recentUses(
        _entries(ref)
            .map((e) => e.entry)
            .where((e) => projectOf(e.account) == project),
        projectRecentCount,
        exclude: {for (final r in ref.watch(runningProvider)) r.entry.account},
      ),
    );

/// Account to prefill in the add form: the last one closed.
final lastAccountProvider = Provider<String?>(
  (ref) => lastClosedAccount(_entries(ref).map((e) => e.entry)),
);

/// Problems found while reading the files (malformed lines, orphan clock-outs).
final warningsProvider = Provider<List<FileWarning>>(
  (ref) => ref.watch(entriesProvider).value?.warnings ?? const [],
);

/// How much of a budget is used.
class BudgetProgress {
  const BudgetProgress(this.budget, this.used, {this.daily});

  final Budget budget;
  final Duration used;

  /// Daily goal of the same account, when days progress is wanted.
  final Duration? daily;

  /// Days of the daily goal: done and needed. Null without a daily goal.
  ({int done, int total})? get days {
    final perDay = daily;
    if (perDay == null || perDay <= Duration.zero) return null;
    return (
      done: used.inSeconds ~/ perDay.inSeconds,
      total: (allowed.inSeconds / perDay.inSeconds).ceil(),
    );
  }

  String get account => budget.account;
  Duration get allowed => budget.amount;

  /// The time asked for was reached.
  bool get achieved => allowed > Duration.zero && used >= allowed;

  /// 0 to 1, for a progress bar.
  double get fraction => allowed == Duration.zero
      ? 0
      : (used.inSeconds / allowed.inSeconds).clamp(0, 1);
}

/// Every budget with the time its account used inside the budget's window. A
/// recurring budget is measured against the current day, week or month.
final budgetProgressProvider = Provider<List<BudgetProgress>>((ref) {
  final budgets = ref.watch(budgetsProvider).value?.budgets ?? const [];
  if (budgets.isEmpty) return const [];
  final now = nowOf(ref);
  final weekStart = ref.watch(settingsProvider.select((s) => s.weekStart));
  final entries = _entries(ref).map((e) => e.entry).toList();
  final showDays = ref.watch(settingsProvider.select((s) => s.showGoalDays));
  final dailyGoals = ref.watch(settingsProvider.select((s) => s.dailyGoals));

  return [
    for (final b in budgets)
      BudgetProgress(
        b,
        _usedBy(entries, b, now, weekStart),
        daily: showDays && b.period != BudgetPeriod.daily
            ? dailyGoals[b.account]
            : null,
      ),
  ];
});

DateRange _rangeOf(Budget b, DateTime now, WeekStart weekStart) {
  final w = b.window;
  return w.recurring
      ? periodRange(w.period.kind, now, weekStart: weekStart)
      : DateRange(w.from!, w.to!);
}

Duration _usedBy(
  List<Entry> entries,
  Budget b,
  DateTime now,
  WeekStart weekStart,
) => accountTime(entries, b.account, _rangeOf(b, now, weekStart), now);

/// Day by day pace of a budget: time done and time expected. The expected time
/// follows the daily goal of the account in Settings, when there is one, and
/// stays flat on weekends when Settings asks for it.
final goalPaceProvider = Provider.family<List<PaceDay>, Budget>((ref, budget) {
  final weekStart = ref.watch(settingsProvider.select((s) => s.weekStart));
  final skipWeekends = ref.watch(
    settingsProvider.select((s) => s.skipGoalWeekends),
  );
  final daily = ref.watch(
    settingsProvider.select((s) => s.dailyGoals[budget.account]),
  );
  final now = nowOf(ref);
  return goalPace(
    _entries(ref).map((e) => e.entry),
    budget,
    _rangeOf(budget, now, weekStart),
    now,
    daily: daily,
    skipWeekends: skipWeekends,
  );
});

/// Habit of a daily goal: each day of the current month against the goal, and
/// the streak of days that reached it.
final goalHabitProvider =
    Provider.family<({List<HabitDay> days, int streak}), Budget>((ref, budget) {
      final weekStart = ref.watch(settingsProvider.select((s) => s.weekStart));
      final skipWeekends = ref.watch(
        settingsProvider.select((s) => s.skipGoalWeekends),
      );
      final now = nowOf(ref);
      final entries = _entries(ref).map((e) => e.entry).toList();
      return (
        days: goalHabit(
          entries,
          budget.account,
          budget.amount,
          periodRange(PeriodKind.month, now, weekStart: weekStart),
          now,
        ),
        streak: goalStreak(
          entries,
          budget.account,
          budget.amount,
          now,
          skipWeekends: skipWeekends,
        ),
      );
    });

/// How the Metrics chart groups time. Not saved: it starts on days.
final chartGroupingProvider = NotifierProvider<ChartGroupingNotifier, Grouping>(
  ChartGroupingNotifier.new,
);

class ChartGroupingNotifier extends Notifier<Grouping> {
  @override
  Grouping build() => Grouping.day;

  void set(Grouping grouping) => state = grouping;
}

/// Time per day, week or month for the chart, at the Metrics level.
final chartBucketsProvider = Provider<List<Bucket>>((ref) {
  final settings = ref.watch(settingsProvider);
  return bucketTotals(
    _entries(ref).map((e) => e.entry),
    ref.watch(chartGroupingProvider),
    nowOf(ref),
    level: settings.metricsLevel,
    weekStart: settings.weekStart,
  );
});

/// The daily goals of Settings with the time each account did today. Not the
/// goals of `budget.journal`. Sorted by account.
final dailyGoalProgressProvider = Provider<List<BudgetProgress>>((ref) {
  final goals = ref.watch(settingsProvider.select((s) => s.dailyGoals));
  if (goals.isEmpty) return const [];
  Duration usedBy(String account) => ref
      .watch(levelMetricsProvider((PeriodKind.today, accountDepth(account))))
      .rows
      .where((r) => r.account == account)
      .fold(Duration.zero, (sum, r) => sum + r.duration);
  return [
    for (final e in goals.entries)
      BudgetProgress(
        Budget(
          e.key,
          const BudgetWindow.recurring(BudgetPeriod.daily),
          e.value,
        ),
        usedBy(e.key),
      ),
  ]..sort((a, b) => a.account.compareTo(b.account));
});
