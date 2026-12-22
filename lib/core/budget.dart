import 'account.dart';
import 'file_naming.dart';
import 'metrics.dart';
import 'timeclock.dart';

/// Period of a budget. Maps to the hledger periodic transaction keyword and
/// to the Metrics period it is measured against.
enum BudgetPeriod {
  daily(PeriodKind.today),
  weekly(PeriodKind.week),
  monthly(PeriodKind.month);

  const BudgetPeriod(this.kind);
  final PeriodKind kind;
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Where a budget applies: every [period] (recurring), or one day, week or
/// month, `[from, to)`, matching a slice of the files.
///
/// Written as the hledger rule header: `~ monthly` or
/// `~ monthly from 2026-10-01 to 2026-11-01`.
class BudgetWindow {
  const BudgetWindow(this.period, {this.from, this.to})
    : assert((from == null) == (to == null));

  /// Every day, week or month.
  const BudgetWindow.recurring(this.period) : from = null, to = null;

  /// The slice of [split] that holds [date]. Null when files are not split.
  static BudgetWindow? of(DateTime date, SplitMethod split) {
    final day = DateTime(date.year, date.month, date.day);
    switch (split) {
      case SplitMethod.none:
        return null;
      case SplitMethod.day:
        return BudgetWindow(
          BudgetPeriod.daily,
          from: day,
          to: DateTime(day.year, day.month, day.day + 1),
        );
      case SplitMethod.week:
        final monday = DateTime(
          day.year,
          day.month,
          day.day - (day.weekday - 1),
        );
        return BudgetWindow(
          BudgetPeriod.weekly,
          from: monday,
          to: DateTime(monday.year, monday.month, monday.day + 7),
        );
      case SplitMethod.month:
        return BudgetWindow(
          BudgetPeriod.monthly,
          from: DateTime(day.year, day.month),
          to: DateTime(day.year, day.month + 1),
        );
    }
  }

  final BudgetPeriod period;
  final DateTime? from;

  /// Exclusive.
  final DateTime? to;

  bool get recurring => from == null;

  bool contains(DateTime t) =>
      recurring || (!t.isBefore(from!) && t.isBefore(to!));

  /// The hledger header line.
  String get header => recurring
      ? '~ ${period.name}'
      : '~ ${period.name} from ${_ymd(from!)} to ${_ymd(to!)}';

  /// Short name for lists: `2026-W44`, `2026-10`, `2026-10-30`, or the dates
  /// when the window is not one of those.
  String get label {
    if (recurring) {
      return switch (period) {
        BudgetPeriod.daily => 'Every day',
        BudgetPeriod.weekly => 'Every week',
        BudgetPeriod.monthly => 'Every month',
      };
    }
    final f = from!;
    final t = to!;
    switch (period) {
      case BudgetPeriod.daily:
        if (t == DateTime(f.year, f.month, f.day + 1)) return _ymd(f);
      case BudgetPeriod.weekly:
        if (f.weekday == DateTime.monday &&
            t == DateTime(f.year, f.month, f.day + 7)) {
          final w = isoWeek(f);
          return '${w.year}-W${w.week.toString().padLeft(2, '0')}';
        }
      case BudgetPeriod.monthly:
        if (f.day == 1 && t == DateTime(f.year, f.month + 1)) {
          return _ymd(f).substring(0, 7);
        }
    }
    return '${_ymd(f)} to ${_ymd(t)}';
  }

  @override
  bool operator ==(Object other) =>
      other is BudgetWindow &&
      other.period == period &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(period, from, to);

  @override
  String toString() => header;
}

/// Time allowed for one account, at any level, in a [window]. It counts the
/// account and its sub-accounts.
class Budget {
  const Budget(this.account, this.window, this.amount);

  final String account;
  final BudgetWindow window;
  final Duration amount;

  BudgetPeriod get period => window.period;

  @override
  bool operator ==(Object other) =>
      other is Budget &&
      other.account == account &&
      other.window == window &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(account, window, amount);

  @override
  String toString() => '$account $window ${formatHours(amount)}h';
}

/// Time of [account], and its sub-accounts, inside [range].
Duration accountTime(
  Iterable<Entry> entries,
  String account,
  DateRange range,
  DateTime now,
) {
  final metrics = computeMetrics(
    entries,
    range,
    level: accountDepth(account),
    now: now,
  );
  return metrics.rows
      .where((r) => r.account == account)
      .fold(Duration.zero, (sum, r) => sum + r.duration);
}

/// One day of a goal's pace, counting from the start of the window to the end
/// of [day].
class PaceDay {
  const PaceDay(this.day, this.expected, this.current, {this.skipped = false});

  final DateTime day;

  /// A weekend day left out of the pace, so it has no difference.
  final bool skipped;

  /// Time that should be done by the end of the day.
  final Duration expected;

  /// Time done by the end of the day. Null for days after today.
  final Duration? current;

  /// How far ahead (positive) or behind (negative) the goal is. Null for days
  /// after today and for skipped weekend days.
  Duration? get difference {
    final done = current;
    return done == null || skipped ? null : done - expected;
  }
}

bool _isWeekend(DateTime d) =>
    d.weekday == DateTime.saturday || d.weekday == DateTime.sunday;

/// Pace of [budget] in [range], one item per day. Expected time grows by
/// [daily] each day up to the goal, or evenly over the days without it. With
/// [skipWeekends] it does not grow on Saturdays and Sundays, and those days
/// have no difference, unless the range has no other day.
List<PaceDay> goalPace(
  Iterable<Entry> entries,
  Budget budget,
  DateRange range,
  DateTime now, {
  Duration? daily,
  bool skipWeekends = false,
}) {
  final goal = budget.amount;
  final perDay = daily != null && daily > Duration.zero ? daily : null;
  final today = DateTime(now.year, now.month, now.day);
  final list = entries.toList();

  final days = <DateTime>[];
  for (
    var d = range.start;
    d.isBefore(range.end);
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    days.add(d);
  }

  final skipped = skipWeekends && !days.every(_isWeekend);
  final paceDays = skipped
      ? days.where((d) => !_isWeekend(d)).length
      : days.length;

  var current = Duration.zero;
  var counted = 0;
  return [
    for (final day in days)
      () {
        final next = DateTime(day.year, day.month, day.day + 1);
        final isFuture = day.isAfter(today);
        if (!isFuture) {
          current += accountTime(
            list,
            budget.account,
            DateRange(day, next),
            now,
          );
        }
        final isSkipped = skipped && _isWeekend(day);
        if (!isSkipped) counted++;
        final paced = perDay != null
            ? perDay * counted
            : goal * counted ~/ paceDays;
        return PaceDay(
          day,
          paced > goal ? goal : paced,
          isFuture ? null : current,
          skipped: isSkipped,
        );
      }(),
  ];
}

/// Where a goal stands today, in days of the daily goal of its account.
class GoalDays {
  const GoalDays({
    required this.done,
    required this.total,
    required this.expected,
    required this.difference,
  });

  /// Whole days done. Can go past [total].
  final int done;

  /// Days needed to reach the goal.
  final int total;

  /// Days that should be done by the end of today.
  final int expected;

  /// How far ahead (positive) or behind (negative) the goal is.
  final Duration difference;
}

/// Sums up the [pace] of a [goal] up to today, or up to its last day when it is
/// over. Null without a [daily] goal.
GoalDays? goalDays(List<PaceDay> pace, Duration goal, Duration daily) {
  if (daily <= Duration.zero) return null;
  int daysNeeded(Duration time) => (time.inSeconds / daily.inSeconds).ceil();

  final latest = pace.where((d) => d.current != null).lastOrNull;
  final current = latest?.current ?? Duration.zero;
  final expected = latest?.expected ?? Duration.zero;
  return GoalDays(
    done: current.inSeconds ~/ daily.inSeconds,
    total: daysNeeded(goal),
    expected: daysNeeded(expected),
    // Not PaceDay.difference: that one is null on skipped weekend days.
    difference: current - expected,
  );
}

/// One day of a habit: the time done against the daily [goal].
class HabitDay {
  const HabitDay(this.day, this.done, this.goal);

  final DateTime day;

  /// Time done in the day. Null for days after today.
  final Duration? done;

  final Duration goal;

  bool get achieved {
    final time = done;
    return time != null && goal > Duration.zero && time >= goal;
  }

  /// 0 to 1.
  double get fraction {
    final time = done;
    if (time == null || goal <= Duration.zero) return 0;
    return (time.inSeconds / goal.inSeconds).clamp(0, 1);
  }
}

/// Time of [account] against the daily [goal], one item per day of [range].
List<HabitDay> goalHabit(
  Iterable<Entry> entries,
  String account,
  Duration goal,
  DateRange range,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final list = entries.toList();
  final days = <HabitDay>[];
  for (
    var d = range.start;
    d.isBefore(range.end);
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    final next = DateTime(d.year, d.month, d.day + 1);
    days.add(
      HabitDay(
        d,
        d.isAfter(today)
            ? null
            : accountTime(list, account, DateRange(d, next), now),
        goal,
      ),
    );
  }
  return days;
}

/// Days in a row, up to today, that reached the daily [goal]. Today does not
/// break the streak while it is not reached yet. With [skipWeekends],
/// Saturdays and Sundays neither count nor break it.
int goalStreak(
  Iterable<Entry> entries,
  String account,
  Duration goal,
  DateTime now, {
  bool skipWeekends = false,
}) {
  final list = entries.toList();
  if (goal <= Duration.zero || list.isEmpty) return 0;
  final first = list
      .map((e) => e.start)
      .reduce((a, b) => a.isBefore(b) ? a : b);
  final firstDay = DateTime(first.year, first.month, first.day);
  final today = DateTime(now.year, now.month, now.day);
  var streak = 0;
  for (
    var d = today;
    !d.isBefore(firstDay);
    d = DateTime(d.year, d.month, d.day - 1)
  ) {
    if (skipWeekends && _isWeekend(d)) continue;
    final next = DateTime(d.year, d.month, d.day + 1);
    final reached = accountTime(list, account, DateRange(d, next), now) >= goal;
    if (reached) {
      streak++;
    } else if (d != today) {
      break;
    }
  }
  return streak;
}

/// `40`, `1.5` or `0.25`: hours with at most two decimals, no trailing zeros.
String formatHours(Duration d) {
  final hours = (d.inSeconds / 3600 * 100).round() / 100;
  final text = hours.toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Returns an error message, or null when the budget can be saved.
String? validateBudget({required String account, required double hours}) {
  final error = validateAccount(account);
  if (error != null) return error;
  if (!(hours > 0)) return 'Hours must be more than 0';
  if ((hours * 100 - (hours * 100).round()).abs() > 1e-6) {
    return 'Hours can have at most 2 decimals';
  }
  return null;
}

/// A line in a recognised budget block that could not be read.
class BudgetWarning {
  const BudgetWarning(this.line, this.text);

  /// 1-based.
  final int line;
  final String text;

  @override
  String toString() => 'line $line: cannot read "$text"';
}

final _header = RegExp(
  r'^~\s+(daily|weekly|monthly)'
  r'(?:\s+from\s+(\d{4}-\d{2}-\d{2})\s+to\s+(\d{4}-\d{2}-\d{2}))?\s*$',
  caseSensitive: false,
);
final _posting = RegExp(r'^\s+\(([^()]+)\)\s{2,}(\d+(?:\.\d+)?)\s*h\s*$');

DateTime _date(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

class _Posting {
  _Posting(this.line, this.budget);
  final int line;
  final Budget budget;
}

/// The text of `budget.journal`: hledger periodic transactions such as
///
///     ~ monthly from 2026-10-01 to 2026-11-01
///         (work)    40h
///
/// A block without dates applies every day, week or month. Only
/// `~ daily|weekly|monthly` blocks (with optional `from` and `to` dates)
/// holding `(account)  Nh` postings are understood. Every other line is kept
/// exactly as it is.
class BudgetDocument {
  BudgetDocument._(this._lines);

  factory BudgetDocument.parse(String text) =>
      BudgetDocument._(text.isEmpty ? <String>[] : text.split('\n'));

  /// Lines, with an empty last piece after a final newline.
  final List<String> _lines;

  bool _indented(String line) => line.startsWith(' ') || line.startsWith('\t');

  /// Postings, the header line of each block (last one wins), and warnings.
  (List<_Posting>, Map<BudgetWindow, int>, List<BudgetWarning>) _scan() {
    final postings = <_Posting>[];
    final headers = <BudgetWindow, int>{};
    final warnings = <BudgetWarning>[];
    BudgetWindow? current;
    for (var i = 0; i < _lines.length; i++) {
      final line = _lines[i];
      final h = _header.firstMatch(line);
      if (h != null) {
        final period = BudgetPeriod.values.byName(h.group(1)!.toLowerCase());
        current = h.group(2) == null
            ? BudgetWindow.recurring(period)
            : BudgetWindow(
                period,
                from: _date(h.group(2)!),
                to: _date(h.group(3)!),
              );
        headers[current] = i;
        continue;
      }
      if (!_indented(line) || line.trim().isEmpty) {
        current = null;
        continue;
      }
      if (current == null || line.trim().startsWith(';')) continue;
      final m = _posting.firstMatch(line);
      if (m == null) {
        warnings.add(BudgetWarning(i + 1, line.trim()));
        continue;
      }
      final account = m.group(1)!;
      final hours = double.parse(m.group(2)!);
      postings.add(
        _Posting(
          i,
          Budget(account, current, Duration(seconds: (hours * 3600).round())),
        ),
      );
    }
    return (postings, headers, warnings);
  }

  List<Budget> get budgets => [for (final p in _scan().$1) p.budget];

  List<BudgetWarning> get warnings => _scan().$3;

  String _line(String account, Duration amount) =>
      '    ($account)    ${formatHours(amount)}h';

  /// Sets the budget of [account] in [window], replacing the old amount.
  void setBudget(String account, BudgetWindow window, Duration amount) {
    final (postings, headers, _) = _scan();
    for (final p in postings) {
      if (p.budget.account == account && p.budget.window == window) {
        _lines[p.line] = _line(account, amount);
        return;
      }
    }
    final header = headers[window];
    if (header != null) {
      var at = header;
      while (at + 1 < _lines.length &&
          _lines[at + 1].trim().isNotEmpty &&
          _indented(_lines[at + 1])) {
        at++;
      }
      _lines.insert(at + 1, _line(account, amount));
      return;
    }
    if (_lines.isNotEmpty && _lines.last.isEmpty) _lines.removeLast();
    if (_lines.isNotEmpty) _lines.add('');
    _lines
      ..add(window.header)
      ..add(_line(account, amount));
  }

  /// Renames [from], and its sub-accounts, to [to] in every budget. When the
  /// new name already has a budget in the same window, that one is kept and
  /// the old one is dropped. Returns how many budgets were renamed or dropped.
  int renameAccount(String from, String to) {
    final postings = _scan().$1;
    final taken = {
      for (final p in postings) (p.budget.account, p.budget.window),
    };
    final dropped = <Budget>[];
    var count = 0;
    for (final p in postings) {
      final name = renamedAccount(p.budget.account, from, to);
      if (name == null) continue;
      count++;
      if (taken.contains((name, p.budget.window))) {
        dropped.add(p.budget);
      } else {
        _lines[p.line] = _line(name, p.budget.amount);
        taken.add((name, p.budget.window));
      }
    }
    for (final b in dropped) {
      removeBudget(b.account, b.window);
    }
    return count;
  }

  /// Removes the budget; its block goes too when nothing else is in it.
  void removeBudget(String account, BudgetWindow window) {
    final (postings, headers, _) = _scan();
    final match = postings.where(
      (p) => p.budget.account == account && p.budget.window == window,
    );
    if (match.isEmpty) return;
    final at = match.first.line;
    _lines.removeAt(at);
    final header = headers[window]!;
    final empty =
        header + 1 >= _lines.length ||
        !_indented(_lines[header + 1]) ||
        _lines[header + 1].trim().isEmpty;
    if (empty && header < at) {
      _lines.removeAt(header);
      if (header < _lines.length && _lines[header].isEmpty) {
        _lines.removeAt(header);
      }
    }
  }

  String serialize() {
    if (_lines.isEmpty) return '';
    final text = _lines.join('\n');
    return _lines.last.isEmpty ? text : '$text\n';
  }
}
