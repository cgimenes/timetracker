import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timetracker/core/file_naming.dart';
import 'package:timetracker/data/providers.dart';
import 'package:timetracker/settings/app_settings.dart';
import 'package:timetracker/state/clock.dart';
import 'package:timetracker/ui/folder_name.dart';
import 'package:timetracker/ui/settings_page.dart';

import '../support/memory_storage.dart';

/// Runs [body] with the Settings page mounted. The widget tree owns the
/// container and is unmounted at the end, which stops the clock timer.
void settingsTest(
  String name,
  Future<void> Function(WidgetTester tester, ProviderContainer container)
  body, {
  String? treeUri,
  Map<String, Object> prefs = const {},
  Map<String, String> files = const {},
}) {
  testWidgets(name, (tester) async {
    // Phone-sized screen, so the whole list is on screen.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PackageInfo.setMockInitialValues(
      appName: 'timetracker',
      packageName: 'dev.cgimenes.timetracker',
      version: '1.3.0',
      buildNumber: '4',
      buildSignature: '',
    );
    SharedPreferences.setMockInitialValues(prefs);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(
            await SharedPreferences.getInstance(),
          ),
          initialTreeUriProvider.overrideWithValue(treeUri),
          timeclockStorageProvider.overrideWithValue(MemoryStorage(files)),
          clockProvider.overrideWithValue(() => DateTime(2026, 10, 30, 15)),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsPage)),
    );
    try {
      await body(tester, container);
    } finally {
      await tester.pumpWidget(const SizedBox());
    }
  });
}

Finder segment(String label) => find.descendant(
  of: find.byKey(const Key('project-split')),
  matching: find.text(label),
);

void main() {
  group('display settings', () {
    settingsTest('goals can be shown as percent', (tester, container) async {
      expect(container.read(settingsProvider).goalsShowAs, GoalsShowAs.hours);

      await tester.tap(find.text('Percent'));
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider).goalsShowAs, GoalsShowAs.percent);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('goalsShowAs'), 'percent');
    });

    settingsTest('the multiplier is saved, comma or dot', (
      tester,
      container,
    ) async {
      await tester.enterText(find.byKey(const Key('multiplier')), '1,5');
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider).multiplier, 1.5);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('multiplier'), 1.5);
    });

    settingsTest('an invalid multiplier keeps the last valid one', (
      tester,
      container,
    ) async {
      for (final text in ['0', '-2', 'abc', '']) {
        await tester.enterText(find.byKey(const Key('multiplier')), text);
        await tester.pumpAndSettle();

        expect(
          find.text('Multiplier must be a number above 0'),
          findsOneWidget,
        );
        expect(container.read(settingsProvider).multiplier, 2);
      }
    }, prefs: {'multiplier': 2.0});
  });

  group('hidden projects', () {
    settingsTest(
      'can be hidden and shown again',
      (tester, container) async {
        final row = find.byKey(const Key('hidden-projects'));
        expect(
          find.descendant(of: row, matching: find.text('None')),
          findsOneWidget,
        );

        await tester.tap(row);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('hide-work')));
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).hiddenProjects, {'work'});
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: row, matching: find.text('1')),
          findsOneWidget,
        );

        await tester.tap(row);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('hide-work')));
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).hiddenProjects, isEmpty);
      },
      files: {
        '2026-10.timeclock':
            'i 2026-10-30 09:00:00 work:acme\n'
            'o 2026-10-30 10:00:00 work:acme\n',
      },
    );

    settingsTest('says so when there are no projects', (tester, c) async {
      await tester.tap(find.byKey(const Key('hidden-projects')));
      await tester.pumpAndSettle();
      expect(find.text('No projects yet'), findsOneWidget);
    });
  });

  group('friendlyFolderName', () {
    test('internal storage', () {
      expect(
        friendlyFolderName(
          'content://com.android.externalstorage.documents/tree/primary%3ADocuments%2Ftime',
        ),
        'Documents/time',
      );
      expect(
        friendlyFolderName(
          'content://com.android.externalstorage.documents/tree/primary%3A',
        ),
        'Internal storage',
      );
    });

    test('other volumes keep their id', () {
      expect(
        friendlyFolderName(
          'content://com.android.externalstorage.documents/tree/1234-ABCD%3Atime',
        ),
        '1234-ABCD: time',
      );
    });

    test('anything else is shown as it is', () {
      expect(friendlyFolderName('content://x/other'), 'content://x/other');
      expect(friendlyFolderName('not a uri %%'), isNotEmpty);
    });
  });

  group('SettingsPage', () {
    settingsTest('shows defaults and an example file name', (tester, c) async {
      expect(find.text('Not chosen yet'), findsOneWidget);
      expect(find.text('Choose'), findsOneWidget);
      expect(find.text('Example: 2026-10.timeclock'), findsOneWidget);
    });

    settingsTest(
      'shows the chosen folder',
      (tester, c) async {
        expect(find.text('Documents/time'), findsOneWidget);
        expect(find.text('Change'), findsOneWidget);
      },
      treeUri: 'content://com.android.externalstorage.documents/tree/primary%3ADocuments%2Ftime',
    );

    settingsTest('changing the split updates the template and the example', (
      tester,
      c,
    ) async {
      await tester.tap(find.text('Day'));
      await tester.pump();

      expect(c.read(settingsProvider).split.name, 'day');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('template')))
            .controller!
            .text,
        '{yyyy}-{MM}-{dd}.timeclock',
      );
      expect(find.text('Example: 2026-10-30.timeclock'), findsOneWidget);
    });

    settingsTest(
      'a template that cannot tell periods apart shows an error and is not saved',
      (tester, c) async {
        await tester.enterText(
          find.byKey(const Key('template')),
          'all.timeclock',
        );
        await tester.pump();

        expect(find.textContaining('must contain {yyyy}'), findsOneWidget);
        expect(
          c.read(settingsProvider).fileNameTemplate,
          '{yyyy}-{MM}.timeclock',
        );
      },
    );

    settingsTest('a valid custom template is saved', (tester, c) async {
      await tester.enterText(
        find.byKey(const Key('template')),
        'hours-{MM}-{yyyy}.timeclock',
      );
      await tester.pump();

      expect(
        c.read(settingsProvider).fileNameTemplate,
        'hours-{MM}-{yyyy}.timeclock',
      );
      expect(find.text('Example: hours-10-2026.timeclock'), findsOneWidget);
    });

    settingsTest('projects setting changes the file name and example', (
      tester,
      c,
    ) async {
      expect(find.text('Example: 2026-10.timeclock'), findsOneWidget);

      await tester.tap(segment('File name'));
      await tester.pump();

      expect(c.read(settingsProvider).splitByProject, isTrue);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('template')))
            .controller!
            .text,
        '{project}-{yyyy}-{MM}.timeclock',
      );
      expect(find.text('Example: work-2026-10.timeclock'), findsOneWidget);

      await tester.tap(segment('Together'));
      await tester.pump();
      expect(find.text('Example: 2026-10.timeclock'), findsOneWidget);
    });

    settingsTest(
      'folders keep the template and show the folder in the example',
      (tester, c) async {
        await tester.tap(segment('Folders'));
        await tester.pump();

        expect(c.read(settingsProvider).projects, ProjectSplit.folder);
        expect(c.read(settingsProvider).fileSettings.projectFolders, isTrue);
        expect(
          c.read(settingsProvider).fileNameTemplate,
          '{yyyy}-{MM}.timeclock',
        );
        expect(find.text('Example: work/2026-10.timeclock'), findsOneWidget);
      },
    );

    settingsTest(
      'with projects in the file name, a name without {project} is refused',
      (tester, c) async {
        await tester.tap(segment('File name'));
        await tester.pump();
        await tester.enterText(
          find.byKey(const Key('template')),
          '{yyyy}-{MM}.timeclock',
        );
        await tester.pump();

        expect(find.textContaining('must contain {project}'), findsOneWidget);
        expect(
          c.read(settingsProvider).fileNameTemplate,
          '{project}-{yyyy}-{MM}.timeclock',
        );
      },
    );

    settingsTest('has a Settings title and no metrics level any more', (
      tester,
      c,
    ) async {
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Settings'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('level-plus')), findsNothing);
    });

    settingsTest('week start', (tester, c) async {
      await tester.tap(find.text('Sun'));
      await tester.pump();
      expect(c.read(settingsProvider).weekStart.name, 'sunday');
    });

    settingsTest('days progress on goals is off, and can be turned on', (
      tester,
      c,
    ) async {
      expect(c.read(settingsProvider).showGoalDays, isFalse);
      final tile = find.byKey(const Key('goal-days'));
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pump();
      expect(c.read(settingsProvider).showGoalDays, isTrue);
      expect(c.read(sharedPreferencesProvider).getBool('goalDays'), isTrue);
    });

    settingsTest(
      'skipping weekends in goal pace is off, and can be turned on',
      (tester, c) async {
        expect(c.read(settingsProvider).skipGoalWeekends, isFalse);
        final tile = find.byKey(const Key('goal-skip-weekends'));
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pump();
        expect(c.read(settingsProvider).skipGoalWeekends, isTrue);
        expect(
          c.read(sharedPreferencesProvider).getBool('goalSkipWeekends'),
          isTrue,
        );
      },
    );

    settingsTest('shows a small version number at the end', (tester, c) async {
      await tester.pumpAndSettle();
      final version = find.byKey(const Key('version'));
      await tester.ensureVisible(version);
      expect(tester.widget<Text>(version).data, 'v1.3.0');
      // Last thing in the list: below the week start control.
      expect(
        tester.getTopLeft(version).dy,
        greaterThan(tester.getTopLeft(find.byKey(const Key('week-start'))).dy),
      );
    });

    settingsTest('has no Goals switch, the Goals screen is always there', (
      tester,
      c,
    ) async {
      expect(find.byKey(const Key('budgets-enabled')), findsNothing);
    });
  });
}
