import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timetracker/core/metrics.dart';
import 'package:timetracker/data/providers.dart';
import 'package:timetracker/settings/app_settings.dart';
import 'package:timetracker/state/budgets.dart';
import 'package:timetracker/state/calendar.dart';
import 'package:timetracker/state/clock.dart';
import 'package:timetracker/state/derived.dart';
import 'package:timetracker/state/entries.dart';
import 'package:timetracker/state/entries_filter.dart';
import 'package:timetracker/state/visibility.dart';

import '../support/memory_storage.dart';

// Friday 2026-10-30, 15:00.
final now = DateTime(2026, 10, 30, 15);

const _entries =
    'i 2026-10-30 08:00:00 home:clean\n'
    'o 2026-10-30 09:00:00 home:clean\n'
    'i 2026-10-30 10:00:00 work:acme\n'
    'o 2026-10-30 12:00:00 work:acme\n'
    'i 2026-10-30 14:00:00 work:globex\n';

const _budgets =
    '~ daily\n'
    '    (home)    1h\n'
    '    (work)    3h\n';

Future<ProviderContainer> makeContainer({
  List<String> hidden = const ['work'],
  String entries = _entries,
}) async {
  SharedPreferences.setMockInitialValues({
    'hiddenProjects': hidden,
    'dailyGoals': '{"work:acme":3600,"home":3600,"sport":3600}',
  });
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(
        await SharedPreferences.getInstance(),
      ),
      timeclockStorageProvider.overrideWithValue(
        MemoryStorage({
          '2026-10.timeclock': entries,
          'budget.journal': _budgets,
        }),
      ),
      clockProvider.overrideWithValue(() => now),
    ],
  );
  addTearDown(container.dispose);
  await container.read(entriesProvider.future);
  await container.read(budgetsProvider.future);
  return container;
}

void main() {
  test('nothing is hidden by default', () async {
    final c = await makeContainer(hidden: []);
    expect(c.read(visibleEntriesProvider), hasLength(3));
    expect(c.read(budgetProgressProvider), hasLength(2));
  });

  test(
    'a hidden project is left out everywhere but the running list',
    () async {
      final c = await makeContainer();

      expect(c.read(entryProjectsProvider), ['home']);
      expect(c.read(filteredEntriesProvider).map((e) => e.entry.account), [
        'home:clean',
      ]);
      expect(c.read(calendarBlocksProvider).map((b) => b.item.entry.account), [
        'home:clean',
      ]);
      expect(c.read(selectedMetricsProvider).total, const Duration(hours: 1));
      expect(c.read(chartBucketsProvider).last.byAccount, {
        'home': const Duration(hours: 1),
      });
      expect(c.read(budgetProgressProvider).map((p) => p.account), ['home']);
      expect(c.read(dailyGoalProgressProvider).map((p) => p.account), [
        'home',
        'sport',
      ]);
      expect(c.read(accountSuggestionsProvider), ['home:clean']);
      expect(c.read(quickStartProjectsProvider), ['home']);
      expect(c.read(lastAccountProvider), 'home:clean');

      expect(c.read(runningProvider).single.entry.account, 'work:globex');
    },
  );

  test('colors do not change when a project is hidden', () async {
    final shown = await makeContainer(hidden: []);
    final before = shown.read(groupColorSlotsProvider(1));
    final c = await makeContainer(hidden: ['home']);
    expect(c.read(groupColorSlotsProvider(1)), before);
  });

  test('a project with a similar name is not hidden', () async {
    final c = await makeContainer(
      entries:
          'i 2026-10-30 08:00:00 workshop\n'
          'o 2026-10-30 09:00:00 workshop\n',
    );
    expect(c.read(entryProjectsProvider), ['workshop']);
  });

  test('all projects lists entries, goals and hidden ones', () async {
    final c = await makeContainer(hidden: ['old']);
    expect(c.read(allProjectsProvider), ['home', 'old', 'sport', 'work']);
  });

  test('hiding and showing are applied and saved', () async {
    final c = await makeContainer(hidden: []);
    final settings = c.read(settingsProvider.notifier);
    final prefs = c.read(sharedPreferencesProvider);

    await settings.setProjectHidden('work', true);
    expect(prefs.getStringList('hiddenProjects'), ['work']);
    expect(
      c.read(levelMetricsProvider((PeriodKind.today, 1))).total,
      const Duration(hours: 1),
    );

    await settings.setProjectHidden('work', false);
    expect(prefs.getStringList('hiddenProjects'), isEmpty);
    expect(c.read(entryProjectsProvider), ['home', 'work']);
  });

  group('renaming', () {
    Future<Set<String>> rename(
      String from,
      String to, {
      bool targetExisted = false,
    }) async {
      final c = await makeContainer();
      await c
          .read(settingsProvider.notifier)
          .renameHiddenProject(from, to, targetExisted: targetExisted);
      return c.read(settingsProvider).hiddenProjects;
    }

    test('a hidden project stays hidden under the new name', () async {
      expect(await rename('work', 'jobs'), {'jobs'});
      expect(await rename('work', 'jobs:old'), {'jobs'});
    });

    test('into a visible project does not hide it', () async {
      expect(await rename('work', 'home', targetExisted: true), isEmpty);
    });

    test(
      'inside the same project, or a sub-account, changes nothing',
      () async {
        expect(await rename('work', 'work:old', targetExisted: true), {'work'});
        expect(await rename('work:acme', 'clients'), {'work'});
        expect(await rename('home', 'house'), {'work'});
      },
    );
  });
}
