import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/app_settings.dart';
import 'format.dart';

/// How Goals and Metrics write time. Only what is shown changes: stored times
/// and goals stay real.
class TimeDisplay {
  const TimeDisplay({this.goalsAs = GoalsShowAs.hours, this.multiplier = 1});

  final GoalsShowAs goalsAs;
  final double multiplier;

  bool get goalsAsPercent => goalsAs == GoalsShowAs.percent;

  /// Whether goals show something other than the hours typed for them.
  bool get changesGoals => goalsAsPercent || multiplier != 1;

  Duration _scaled(Duration d) =>
      Duration(microseconds: (d.inMicroseconds * multiplier).round());

  /// `3:05`, multiplied.
  String time(Duration d) => formatHm(_scaled(d));

  /// Multiplied hours, for chart values.
  double hours(Duration d) => _scaled(d).inSeconds / 3600;

  /// `50%` or `75:00 / 150:00`.
  String goalProgress(Duration used, Duration goal) =>
      goalsAsPercent ? goalAmount(used, goal) : '${time(used)} / ${time(goal)}';

  /// One amount of a goal: its share of the goal, or the time. The multiplier
  /// does not change a share.
  String goalAmount(Duration d, Duration goal) =>
      goalsAsPercent ? '${_percent(d, goal).truncate()}%' : time(d);

  /// [goalAmount] with a sign, for how far ahead or behind a goal is.
  String goalDifference(Duration d, Duration goal) =>
      '${d.isNegative ? '-' : '+'}${goalAmount(d.abs(), goal)}';

  /// [goalAmount] as a chart value.
  double goalValue(Duration d, Duration goal) =>
      goalsAsPercent ? _percent(d, goal) : hours(d);

  String goalAxisLabel(double v) =>
      '${hoursLabel(v)}${goalsAsPercent ? '%' : 'h'}';

  double _percent(Duration d, Duration goal) =>
      goal == Duration.zero ? 0 : d.inSeconds * 100 / goal.inSeconds;
}

final timeDisplayProvider = Provider<TimeDisplay>(
  (ref) => TimeDisplay(
    goalsAs: ref.watch(settingsProvider.select((s) => s.goalsShowAs)),
    multiplier: ref.watch(settingsProvider.select((s) => s.multiplier)),
  ),
);
