import 'package:flutter_test/flutter_test.dart';
import 'package:timetracker/core/budget.dart';
import 'package:timetracker/core/file_naming.dart';
import 'package:timetracker/core/metrics.dart';
import 'package:timetracker/core/timeclock.dart';

const _daily = BudgetWindow.recurring(BudgetPeriod.daily);
const _weekly = BudgetWindow.recurring(BudgetPeriod.weekly);
const _monthly = BudgetWindow.recurring(BudgetPeriod.monthly);

void main() {
  const text =
      '; my budgets\n'
      '~ monthly\n'
      '    (work)    40h\n'
      '    (personal)    10.5h\n'
      '\n'
      '~ weekly\n'
      '    (work)    10h\n';

  group('BudgetDocument.parse', () {
    test('reads budgets by period', () {
      final doc = BudgetDocument.parse(text);
      expect(doc.budgets, [
        const Budget('work', _monthly, Duration(hours: 40)),
        const Budget('personal', _monthly, Duration(hours: 10, minutes: 30)),
        const Budget('work', _weekly, Duration(hours: 10)),
      ]);
      expect(doc.warnings, isEmpty);
    });

    test('is case insensitive on the period and ignores other lines', () {
      final doc = BudgetDocument.parse(
        '~ Daily\n    (work)  2h\n'
        '~ every 2 weeks\n    (work)  9h\n'
        '2026-01-01 tx\n    expenses  1\n    cash\n',
      );
      expect(doc.budgets, [const Budget('work', _daily, Duration(hours: 2))]);
    });

    test('reads sub-accounts and reports unreadable postings', () {
      final doc = BudgetDocument.parse(
        '~ monthly\n    (work:acme)    5h\n    (work)    lots\n    ; note\n',
      );
      expect(doc.budgets.map((b) => b.account), ['work:acme']);
      expect(doc.warnings.map((w) => w.line), [3]);
    });

    test('sets and removes a sub-account goal', () {
      final doc = BudgetDocument.parse('')
        ..setBudget('work:acme', _monthly, const Duration(hours: 4));
      expect(doc.serialize(), '~ monthly\n    (work:acme)    4h\n');
      doc.removeBudget('work:acme', _monthly);
      expect(doc.serialize(), '');
    });

    test('empty text', () {
      expect(BudgetDocument.parse('').budgets, isEmpty);
      expect(BudgetDocument.parse('').serialize(), '');
    });
  });

  group('edits', () {
    test('parse and serialize keep the text byte for byte', () {
      expect(BudgetDocument.parse(text).serialize(), text);
      expect(BudgetDocument.parse('a\nb').serialize(), 'a\nb\n');
    });

    test('updates an existing amount in place', () {
      final doc = BudgetDocument.parse(text)
        ..setBudget('work', _monthly, const Duration(hours: 32));
      expect(doc.serialize(), text.replaceFirst('40h', '32h'));
    });

    test('adds to an existing block', () {
      final doc = BudgetDocument.parse(text)
        ..setBudget('study', _weekly, const Duration(minutes: 90));
      expect(
        doc.serialize(),
        text.replaceFirst(
          '    (work)    10h\n',
          '    (work)    10h\n    (study)    1.5h\n',
        ),
      );
    });

    test('adds a new block at the end', () {
      final doc = BudgetDocument.parse(text)
        ..setBudget('work', _daily, const Duration(hours: 8));
      expect(doc.serialize(), '$text\n~ daily\n    (work)    8h\n');
    });

    test('creates the text from nothing', () {
      final doc = BudgetDocument.parse('')
        ..setBudget('work', _monthly, const Duration(hours: 40));
      expect(doc.serialize(), '~ monthly\n    (work)    40h\n');
    });

    test('removes a posting and keeps its block when not empty', () {
      final doc = BudgetDocument.parse(text)
        ..removeBudget('personal', _monthly);
      expect(
        doc.serialize(),
        text.replaceFirst('    (personal)    10.5h\n', ''),
      );
    });

    test('removes an emptied block', () {
      final doc = BudgetDocument.parse(text)..removeBudget('work', _weekly);
      expect(
        doc.serialize(),
        '; my budgets\n~ monthly\n    (work)    40h\n'
        '    (personal)    10.5h\n',
      );
    });

    test('removing something missing changes nothing', () {
      final doc = BudgetDocument.parse(text)..removeBudget('x', _daily);
      expect(doc.serialize(), text);
    });
  });

  group('windows', () {
    final oct = BudgetWindow.of(DateTime(2026, 10, 30), SplitMethod.month)!;
    final week = BudgetWindow.of(DateTime(2026, 10, 30), SplitMethod.week)!;
    final day = BudgetWindow.of(DateTime(2026, 10, 30), SplitMethod.day)!;

    test('slices follow the file split', () {
      expect(BudgetWindow.of(DateTime(2026, 10, 30), SplitMethod.none), isNull);
      expect(oct.header, '~ monthly from 2026-10-01 to 2026-11-01');
      expect(week.header, '~ weekly from 2026-10-26 to 2026-11-02');
      expect(day.header, '~ daily from 2026-10-30 to 2026-10-31');
      expect(
        [oct.label, week.label, day.label],
        ['2026-10', '2026-W44', '2026-10-30'],
      );
      expect(_weekly.label, 'Every week');
    });

    test('week at the turn of the year', () {
      final w = BudgetWindow.of(DateTime(2027, 1, 1), SplitMethod.week)!;
      expect(w.header, '~ weekly from 2026-12-28 to 2027-01-04');
      expect(w.label, '2026-W53');
    });

    test('contains is half open', () {
      expect(oct.contains(DateTime(2026, 10, 1)), isTrue);
      expect(oct.contains(DateTime(2026, 10, 31, 23, 59)), isTrue);
      expect(oct.contains(DateTime(2026, 11, 1)), isFalse);
      expect(oct.contains(DateTime(2026, 9, 30, 23, 59)), isFalse);
      expect(_monthly.contains(DateTime(2000)), isTrue);
    });

    test('dated blocks are read and kept apart from recurring ones', () {
      final doc = BudgetDocument.parse(
        '~ monthly\n    (work)    40h\n\n'
        '${oct.header}\n    (work)    30h\n    (personal)    5h\n',
      );
      expect(doc.budgets, [
        const Budget('work', _monthly, Duration(hours: 40)),
        Budget('work', oct, const Duration(hours: 30)),
        Budget('personal', oct, const Duration(hours: 5)),
      ]);
    });

    test('set adds a dated block, then updates and removes inside it', () {
      final doc = BudgetDocument.parse('')
        ..setBudget('work', oct, const Duration(hours: 30))
        ..setBudget('work', week, const Duration(hours: 8));
      expect(
        doc.serialize(),
        '~ monthly from 2026-10-01 to 2026-11-01\n    (work)    30h\n\n'
        '~ weekly from 2026-10-26 to 2026-11-02\n    (work)    8h\n',
      );
      doc
        ..setBudget('work', oct, const Duration(hours: 32))
        ..removeBudget('work', week);
      expect(
        doc.serialize(),
        '~ monthly from 2026-10-01 to 2026-11-01\n    (work)    32h\n',
      );
    });
  });

  test('formatHours', () {
    expect(formatHours(const Duration(hours: 40)), '40');
    expect(formatHours(const Duration(minutes: 90)), '1.5');
    expect(formatHours(const Duration(minutes: 15)), '0.25');
    expect(formatHours(const Duration(hours: 10)), '10');
  });

  test('validateBudget', () {
    expect(validateBudget(account: 'work', hours: 40), isNull);
    expect(validateBudget(account: 'work', hours: 1.25), isNull);
    expect(validateBudget(account: '', hours: 1), isNotNull);
    expect(validateBudget(account: 'a:b', hours: 1), isNull);
    expect(validateBudget(account: 'work', hours: 0), isNotNull);
    expect(validateBudget(account: 'work', hours: -1), isNotNull);
    expect(validateBudget(account: 'work', hours: 1.234), isNotNull);
  });

  group('renameAccount', () {
    test('renames goals of the account and its sub-accounts', () {
      final doc = BudgetDocument.parse(
        '~ monthly\n    (work:acme)    4h\n    (work:acme:dev)    2h\n'
        '    (personal)    1h\n',
      );
      expect(doc.renameAccount('work:acme', 'clients'), 2);
      expect(
        doc.serialize(),
        '~ monthly\n    (clients)    4h\n    (clients:dev)    2h\n'
        '    (personal)    1h\n',
      );
    });

    test('keeps the goal the new name already has', () {
      final doc = BudgetDocument.parse(
        '~ monthly\n    (a)    4h\n    (b)    9h\n',
      );
      expect(doc.renameAccount('a', 'b'), 1);
      expect(doc.serialize(), '~ monthly\n    (b)    9h\n');
    });
  });

  group('goalPace', () {
    Entry entry(String account, DateTime start, DateTime? end) => Entry(
      inIndex: 0,
      outIndex: end == null ? null : 1,
      account: account,
      start: start,
      end: end,
      comment: '',
    );

    // Friday 2026-10-30, 15:00, in the week of Monday 2026-10-26.
    final now = DateTime(2026, 10, 30, 15);
    final week = DateRange(DateTime(2026, 10, 26), DateTime(2026, 11, 2));
    final entries = [
      entry('work:acme', DateTime(2026, 10, 26, 9), DateTime(2026, 10, 26, 11)),
      entry('work', DateTime(2026, 10, 28, 9), DateTime(2026, 10, 28, 10)),
      entry('personal', DateTime(2026, 10, 27, 9), DateTime(2026, 10, 27, 12)),
      entry('work', DateTime(2026, 10, 30, 14), null),
    ];

    List<int?> hours(Iterable<Duration?> values) => [
      for (final v in values) v?.inHours,
    ];

    test('expected grows evenly over the days without a daily goal', () {
      final pace = goalPace(
        entries,
        const Budget('work', _weekly, Duration(hours: 35)),
        week,
        now,
      );
      expect(pace, hasLength(7));
      expect(hours(pace.map((d) => d.expected)), [5, 10, 15, 20, 25, 30, 35]);
    });

    test('expected follows the daily goal up to the goal', () {
      final pace = goalPace(
        entries,
        const Budget('work', _weekly, Duration(hours: 20)),
        week,
        now,
        daily: const Duration(hours: 8),
      );
      expect(hours(pace.map((d) => d.expected)), [8, 16, 20, 20, 20, 20, 20]);
    });

    test('a zero daily goal is ignored', () {
      final pace = goalPace(
        entries,
        const Budget('work', _weekly, Duration(hours: 7)),
        week,
        now,
        daily: Duration.zero,
      );
      expect(hours(pace.map((d) => d.expected)), [1, 2, 3, 4, 5, 6, 7]);
    });

    test('skipping weekends keeps expected flat on Saturday and Sunday', () {
      final pace = goalPace(
        entries,
        const Budget('work', _weekly, Duration(hours: 35)),
        week,
        now,
        skipWeekends: true,
      );
      expect(hours(pace.map((d) => d.expected)), [7, 14, 21, 28, 35, 35, 35]);
    });

    test('skipping weekends follows the daily goal on weekdays only', () {
      final pace = goalPace(
        entries,
        const Budget('work', _weekly, Duration(hours: 35)),
        week,
        now,
        daily: const Duration(hours: 4),
        skipWeekends: true,
      );
      expect(hours(pace.map((d) => d.expected)), [4, 8, 12, 16, 20, 20, 20]);
    });

    test('skipping weekends in a range of weekend days only counts them', () {
      final pace = goalPace(
        entries,
        const Budget('work', _weekly, Duration(hours: 10)),
        DateRange(DateTime(2026, 10, 31), DateTime(2026, 11, 2)),
        now,
        skipWeekends: true,
      );
      expect(hours(pace.map((d) => d.expected)), [5, 10]);
    });

    test('time done on a weekend still counts when skipping weekends', () {
      final pace = goalPace(
        [entry('work', DateTime(2026, 10, 31, 10), DateTime(2026, 10, 31, 12))],
        const Budget('work', _weekly, Duration(hours: 35)),
        week,
        DateTime(2026, 11, 1, 15),
        skipWeekends: true,
      );
      expect(hours(pace.map((d) => d.current)), [0, 0, 0, 0, 0, 2, 2]);
      expect(pace[4].difference, const Duration(hours: -35));
      expect(pace[5].difference, isNull);
      expect(pace[6].difference, isNull);
    });

    test('weekend days keep a difference when not skipping weekends', () {
      final pace = goalPace(
        [entry('work', DateTime(2026, 10, 31, 10), DateTime(2026, 10, 31, 12))],
        const Budget('work', _weekly, Duration(hours: 35)),
        week,
        DateTime(2026, 11, 1, 15),
      );
      expect(pace[5].difference, isNotNull);
      expect(pace[6].difference, isNotNull);
    });

    test('a range of weekend days only keeps their difference', () {
      final pace = goalPace(
        const <Entry>[],
        const Budget('work', _weekly, Duration(hours: 10)),
        DateRange(DateTime(2026, 10, 31), DateTime(2026, 11, 2)),
        DateTime(2026, 11, 1, 15),
        skipWeekends: true,
      );
      expect(pace.map((d) => d.difference), everyElement(isNotNull));
    });

    test('current is cumulative, counts sub-accounts and running entries', () {
      final pace = goalPace(
        entries,
        const Budget('work', _weekly, Duration(hours: 35)),
        week,
        now,
      );
      expect(hours(pace.map((d) => d.current)), [2, 2, 3, 3, 4, null, null]);
    });

    test('difference is current minus expected, null for future days', () {
      final pace = goalPace(
        entries,
        const Budget('work', _weekly, Duration(hours: 35)),
        week,
        now,
      );
      expect(pace[0].difference, const Duration(hours: -3));
      expect(pace[4].difference, const Duration(hours: -21));
      expect(pace[5].difference, isNull);
    });
  });

  group('goalDays', () {
    // Friday 2026-10-30, 15:00, in the week of Monday 2026-10-26.
    final friday = DateTime(2026, 10, 30, 15);
    final saturday = DateTime(2026, 10, 31, 15);
    final week = DateRange(DateTime(2026, 10, 26), DateTime(2026, 11, 2));

    GoalDays? days({
      required Duration goal,
      required Duration daily,
      Duration done = Duration.zero,
      DateTime? now,
      bool skipWeekends = false,
    }) {
      final start = DateTime(2026, 10, 26);
      final pace = goalPace(
        [
          Entry(
            inIndex: 0,
            outIndex: 1,
            account: 'work',
            start: start,
            end: start.add(done),
            comment: '',
          ),
        ],
        Budget('work', _weekly, goal),
        week,
        now ?? friday,
        daily: daily,
        skipWeekends: skipWeekends,
      );
      return goalDays(pace, goal, daily);
    }

    test('done, needed and expected days, counting today in full', () {
      final d = days(
        goal: const Duration(hours: 55),
        daily: const Duration(minutes: 330),
        done: const Duration(hours: 11),
      )!;
      expect((d.done, d.total, d.expected), (2, 10, 5));
      expect(d.difference, const Duration(hours: -16, minutes: -30));
    });

    test('needed days round up, a partial day is not done', () {
      final d = days(
        goal: const Duration(hours: 55),
        daily: const Duration(minutes: 270),
        done: const Duration(hours: 10),
      )!;
      expect((d.done, d.total), (2, 13));
    });

    test('done days are not capped, expected days are', () {
      final d = days(
        goal: const Duration(hours: 3),
        daily: const Duration(hours: 1),
        done: const Duration(hours: 22),
      )!;
      expect((d.done, d.total, d.expected), (22, 3, 3));
      expect(d.difference, const Duration(hours: 19));
    });

    test('a skipped weekend day keeps the numbers of Friday', () {
      final d = days(
        goal: const Duration(hours: 40),
        daily: const Duration(hours: 4),
        done: const Duration(hours: 8),
        now: saturday,
        skipWeekends: true,
      )!;
      expect(d.expected, 5);
      expect(d.difference, const Duration(hours: -12));
    });

    test('a past window expects all its days', () {
      final d = days(
        goal: const Duration(hours: 40),
        daily: const Duration(hours: 4),
        now: DateTime(2026, 11, 20),
      )!;
      expect(d.expected, 7);
      expect(d.difference, const Duration(hours: -28));
    });

    test('a future window expects nothing yet', () {
      final d = days(
        goal: const Duration(hours: 40),
        daily: const Duration(hours: 4),
        now: DateTime(2026, 10, 20),
      )!;
      expect((d.done, d.total, d.expected), (0, 10, 0));
      expect(d.difference, Duration.zero);
    });

    test('null without a daily goal', () {
      expect(
        days(goal: const Duration(hours: 40), daily: Duration.zero),
        isNull,
      );
    });
  });

  group('habit', () {
    Entry entry(DateTime start, DateTime end) => Entry(
      inIndex: 0,
      outIndex: 1,
      account: 'work',
      start: start,
      end: end,
      comment: '',
    );

    Entry twoHours(int day, [int month = 10]) =>
        entry(DateTime(2026, month, day, 9), DateTime(2026, month, day, 11));

    // Friday 2026-10-30, 15:00.
    final now = DateTime(2026, 10, 30, 15);
    const goal = Duration(hours: 4);

    test('goalHabit grades each day and leaves the future empty', () {
      final days = goalHabit(
        [twoHours(29), twoHours(30)],
        'work',
        goal,
        DateRange(DateTime(2026, 10, 29), DateTime(2026, 11, 2)),
        now,
      );
      expect(days, hasLength(4));
      expect(days[0].fraction, 0.5);
      expect(days[1].fraction, 0.5);
      expect(days[0].achieved, isFalse);
      expect(days[2].done, isNull);
      expect(days[2].fraction, 0);
      expect(days[3].achieved, isFalse);
    });

    test('goalHabit marks a reached goal', () {
      final days = goalHabit(
        [twoHours(30)],
        'work',
        const Duration(hours: 2),
        DateRange(DateTime(2026, 10, 30), DateTime(2026, 10, 31)),
        now,
      );
      expect(days.single.achieved, isTrue);
      expect(days.single.fraction, 1);
    });

    test('goalStreak counts days in a row, today not yet reached is kept', () {
      final entries = [twoHours(28), twoHours(29)];
      expect(goalStreak(entries, 'work', const Duration(hours: 2), now), 2);
    });

    test('goalStreak counts today when reached and stops at a miss', () {
      final entries = [twoHours(30), twoHours(29), twoHours(27)];
      expect(goalStreak(entries, 'work', const Duration(hours: 2), now), 2);
    });

    test('goalStreak is 0 without entries or goal', () {
      expect(goalStreak(const [], 'work', const Duration(hours: 2), now), 0);
      expect(goalStreak([twoHours(30)], 'work', Duration.zero, now), 0);
    });

    test('goalStreak can skip weekends', () {
      // Monday 2026-11-02, after a Thursday and a Friday that were reached.
      final monday = DateTime(2026, 11, 2, 15);
      final entries = [twoHours(29), twoHours(30)];
      const two = Duration(hours: 2);
      expect(goalStreak(entries, 'work', two, monday), 0);
      expect(goalStreak(entries, 'work', two, monday, skipWeekends: true), 2);
    });
  });
}
