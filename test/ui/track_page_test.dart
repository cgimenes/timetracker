import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timetracker/data/providers.dart';
import 'package:timetracker/state/clock.dart';
import 'package:timetracker/ui/goal_progress_row.dart';
import 'package:timetracker/ui/palette.dart';
import 'package:timetracker/ui/track/track_page.dart';

import '../support/memory_storage.dart';
import '../support/pick_time.dart';

// Friday 2026-10-30, 15:00.
final now = DateTime(2026, 10, 30, 15);

const _data =
    'i 2026-10-30 09:00:00 work:acme:dev\n'
    'o 2026-10-30 11:00:00 work:acme:dev\n'
    'i 2026-10-30 14:00:00 work:acme:meet\n';

/// Runs [body] with the Track page mounted on a phone-sized screen. The widget
/// tree owns the container and is unmounted at the end, which stops the clock
/// timer.
void trackTest(
  String name,
  Future<void> Function(WidgetTester tester, MemoryStorage storage) body, {
  Map<String, String> files = const {'2026-10.timeclock': _data},
  bool withFolder = true,
  Map<String, Object> prefs = const {},
}) {
  testWidgets(name, (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final storage = MemoryStorage(files);
    SharedPreferences.setMockInitialValues(prefs);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(
            await SharedPreferences.getInstance(),
          ),
          initialTreeUriProvider.overrideWithValue(
            withFolder
                ? 'content://com.android.externalstorage.documents/tree/primary%3Atime'
                : null,
          ),
          timeclockStorageProvider.overrideWithValue(storage),
          clockProvider.overrideWithValue(() => now),
        ],
        child: const MaterialApp(home: TrackPage()),
      ),
    );
    await tester.pumpAndSettle();
    try {
      await body(tester, storage);
    } finally {
      await tester.pumpWidget(const SizedBox());
    }
  });
}

String accountText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(const Key('account'))).controller!.text;

void main() {
  group('TrackPage', () {
    trackTest('asks for a folder when none is chosen', (tester, storage) async {
      expect(find.byKey(const Key('choose-folder')), findsOneWidget);
      expect(find.byTooltip('Start now'), findsNothing);
    }, withFolder: false);

    trackTest('empty directory shows nothing running', (tester, storage) async {
      expect(find.text('Nothing running'), findsOneWidget);
    }, files: const {});

    trackTest('shows the running entry with a live timer', (
      tester,
      storage,
    ) async {
      // meet since 14:00, one hour at 15:00.
      expect(find.text('work:acme:meet'), findsWidgets);
      expect(find.text('1:00:00'), findsOneWidget);
    });

    trackTest('has no header or last entries', (tester, storage) async {
      expect(find.byType(AppBar), findsNothing);
      // The card has no title of its own, only the two buttons.
      expect(find.byTooltip('Start now'), findsOneWidget);
      expect(find.byTooltip('Start at...'), findsOneWidget);
      expect(find.text('Last entries'), findsNothing);
    });

    trackTest('has no Today metric, only the daily goals', (
      tester,
      storage,
    ) async {
      expect(find.byKey(const Key('track-total-today')), findsNothing);
      expect(find.text('Today'), findsNothing);
      expect(find.text('No time tracked'), findsNothing);
      // Nothing set: no daily goals card either.
      expect(find.byKey(const Key('daily-goals')), findsNothing);
    });

    trackTest('prefills the last closed account', (tester, storage) async {
      // meet runs; dev is the one that was closed.
      expect(accountText(tester), 'work:acme:dev');
    });

    trackTest('the account follows each entry that is stopped', (
      tester,
      storage,
    ) async {
      expect(accountText(tester), 'work:acme:dev');
      await tester.tap(find.byKey(const Key('stop')));
      await tester.pumpAndSettle();
      expect(accountText(tester), 'work:acme:meet');
    });

    trackTest('a stop does not overwrite the account being edited', (
      tester,
      storage,
    ) async {
      await tester.enterText(find.byKey(const Key('account')), 'mine');
      await tester.pump();
      await tester.tap(find.byKey(const Key('stop')));
      await tester.pumpAndSettle();
      expect(accountText(tester), 'mine');
    });

    trackTest('suggests accounts, best first, and fills the field', (
      tester,
      storage,
    ) async {
      await tester.enterText(find.byKey(const Key('account')), 'dev');
      await tester.pumpAndSettle();
      // The suggestion list (dense tiles); Quick start lists it too.
      final tiles = find.byWidgetPredicate(
        (w) =>
            w is ListTile &&
            w.dense == true &&
            (w.title as Text).data == 'work:acme:dev',
      );
      expect(tiles, findsOneWidget);

      await tester.tap(tiles);
      await tester.pumpAndSettle();
      expect(accountText(tester), 'work:acme:dev');
    });

    trackTest('an invalid account shows the problem and disables Start', (
      tester,
      storage,
    ) async {
      await tester.enterText(find.byKey(const Key('account')), 'a  b');
      await tester.pump();
      expect(find.text('Account has two consecutive spaces'), findsOneWidget);
      expect(
        tester.widget<IconButton>(find.byKey(const Key('start'))).onPressed,
        isNull,
      );

      await tester.enterText(find.byKey(const Key('account')), '');
      await tester.pump();
      expect(
        tester.widget<IconButton>(find.byKey(const Key('start'))).onPressed,
        isNull,
      );
    });

    trackTest('Start closes the keyboard', (tester, storage) async {
      final field = find.byKey(const Key('account'));
      await tester.enterText(field, 'personal:read');
      await tester.pump();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);

      await tester.tap(find.byKey(const Key('start')));
      await tester.pumpAndSettle();

      expect(storage.text('2026-10.timeclock'), contains('personal:read'));
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);
    });

    trackTest('Start is an icon right of the field, a chevron is below it', (
      tester,
      storage,
    ) async {
      final field = tester.getRect(find.byKey(const Key('account')));
      final start = tester.getRect(find.byKey(const Key('start')));
      final at = tester.getRect(find.byKey(const Key('start-at')));
      expect(start.left, greaterThanOrEqualTo(field.right));
      expect(start.center.dy, closeTo(field.center.dy, 1));
      expect(
        find.descendant(
          of: find.byKey(const Key('start')),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
      expect(at.top, greaterThanOrEqualTo(field.bottom));
      // The card ends right under the chevron.
      expect(
        tester.getRect(find.byType(Card).first).bottom - at.bottom,
        lessThanOrEqualTo(8),
      );
      // Only a chevron (no text), centered in the card, and small.
      expect(
        find.descendant(
          of: find.byKey(const Key('start-at')),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
      final card = tester.getRect(find.byType(Card).first);
      expect(at.center.dx, closeTo(card.center.dx, 1));
      expect(at.height, lessThanOrEqualTo(32));
      expect(
        find.descendant(
          of: find.byKey(const Key('start-at')),
          matching: find.byIcon(Icons.expand_more),
        ),
        findsOneWidget,
      );
    });

    trackTest('Start at opens the date and time right in the form', (
      tester,
      storage,
    ) async {
      expect(find.byKey(const Key('start-at-fields')), findsNothing);
      await tester.tap(find.byKey(const Key('start-at')));
      await tester.pumpAndSettle();
      // No dialog: the pickers are part of the card, under the button.
      expect(find.byType(AlertDialog), findsNothing);
      final fields = find.byKey(const Key('start-at-fields'));
      expect(fields, findsOneWidget);
      expect(
        tester.getRect(fields).top,
        greaterThanOrEqualTo(
          tester.getRect(find.byKey(const Key('start-at'))).bottom,
        ),
      );
      expect(find.byKey(const Key('dt-today')), findsOneWidget);
      expect(find.byKey(const Key('dt-time')), findsOneWidget);
      // The chevron now points up, and again closes it.
      expect(find.byIcon(Icons.expand_less), findsOneWidget);
      await tester.tap(find.byKey(const Key('start-at')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('start-at-fields')), findsNothing);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
    });

    trackTest('Start at starts at the picked time with the play button', (
      tester,
      storage,
    ) async {
      await tester.enterText(find.byKey(const Key('account')), 'personal:read');
      await tester.pump();
      await tester.tap(find.byKey(const Key('start-at')));
      await tester.pumpAndSettle();
      await pickTime(tester, 10, 30);
      await tester.tap(find.byKey(const Key('start')));
      await tester.pumpAndSettle();

      expect(
        storage.text('2026-10.timeclock'),
        endsWith('i 2026-10-30 10:30:00 personal:read\n'),
      );
      // Started: the date and time close again.
      expect(find.byKey(const Key('start-at-fields')), findsNothing);
    });

    trackTest('Start at yesterday, with the day chip', (tester, storage) async {
      await tester.enterText(find.byKey(const Key('account')), 'personal:read');
      await tester.pump();
      await tester.tap(find.byKey(const Key('start-at')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dt-yesterday')));
      await tester.pump();
      await pickTime(tester, 22, 15);
      await tester.tap(find.byKey(const Key('start')));
      await tester.pumpAndSettle();

      // Yesterday evening is before the other entries: a running entry that
      // starts there, written in the month file.
      expect(
        storage.text('2026-10.timeclock'),
        contains('i 2026-10-29 22:15:00 personal:read\n'),
      );
    });

    trackTest('Start at defaults to now, so play alone starts right away', (
      tester,
      storage,
    ) async {
      await tester.enterText(find.byKey(const Key('account')), 'personal:read');
      await tester.pump();
      await tester.tap(find.byKey(const Key('start-at')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('start')));
      await tester.pumpAndSettle();
      expect(
        storage.text('2026-10.timeclock'),
        endsWith('i 2026-10-30 15:00:00 personal:read\n'),
      );
    });

    trackTest('Start at in the future is refused in the form', (
      tester,
      storage,
    ) async {
      await tester.enterText(find.byKey(const Key('account')), 'personal:read');
      await tester.pump();
      await tester.tap(find.byKey(const Key('start-at')));
      await tester.pumpAndSettle();
      await pickTime(tester, 16, 0);

      // The form says so and play is disabled.
      expect(find.text('In the future'), findsOneWidget);
      expect(
        tester.widget<IconButton>(find.byKey(const Key('start'))).onPressed,
        isNull,
      );
      // Closing it goes back to starting now.
      await tester.tap(find.byKey(const Key('start-at')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<IconButton>(find.byKey(const Key('start'))).onPressed,
        isNotNull,
      );
      expect(storage.text('2026-10.timeclock'), _data);
    });

    trackTest('Stop at refuses a time before the start, in the dialog', (
      tester,
      storage,
    ) async {
      // work:acme:meet runs since 14:00.
      await tester.tap(find.byKey(const Key('stop-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop at...'));
      await tester.pumpAndSettle();
      await pickTime(tester, 13, 0);
      expect(find.text('Must be after the start'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('dt-ok'))).onPressed,
        isNull,
      );

      await pickTime(tester, 14, 45);
      await tester.tap(find.byKey(const Key('dt-ok')));
      await tester.pumpAndSettle();
      expect(
        storage.text('2026-10.timeclock'),
        endsWith('o 2026-10-30 14:45:00 work:acme:meet\n'),
      );
    });

    trackTest('has no comment field', (tester, storage) async {
      expect(find.byKey(const Key('comment')), findsNothing);
    });

    trackTest('Start writes a clock-in and shows it running', (
      tester,
      storage,
    ) async {
      await tester.enterText(find.byKey(const Key('account')), 'personal:read');
      await tester.pump();
      await tester.tap(find.byKey(const Key('start')));
      await tester.pumpAndSettle();

      expect(
        storage.text('2026-10.timeclock'),
        endsWith('i 2026-10-30 15:00:00 personal:read\n'),
      );
      expect(find.text('personal:read'), findsWidgets);
      expect(find.text('Nothing running'), findsNothing);
      // The account stays for the next start.
      expect(accountText(tester), 'personal:read');
    });

    trackTest('starting an account that already runs asks first', (
      tester,
      storage,
    ) async {
      await tester.enterText(
        find.byKey(const Key('account')),
        'work:acme:meet',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('start')));
      await tester.pumpAndSettle();
      expect(find.text('Already running'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(storage.text('2026-10.timeclock'), _data);

      await tester.tap(find.byKey(const Key('start')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start anyway'));
      await tester.pumpAndSettle();
      expect(
        storage.text('2026-10.timeclock'),
        '${_data}i 2026-10-30 15:00:00 work:acme:meet\n',
      );
    });

    trackTest('Stop clocks out and moves the entry to the last entries', (
      tester,
      storage,
    ) async {
      await tester.tap(find.byKey(const Key('stop')));
      await tester.pumpAndSettle();

      expect(
        storage.text('2026-10.timeclock'),
        '${_data}o 2026-10-30 15:00:00 work:acme:meet\n',
      );
      expect(find.text('Nothing running'), findsOneWidget);
    });

    trackTest('a file changed on disk is reported and reloaded', (
      tester,
      storage,
    ) async {
      storage.externalWrite(
        '2026-10.timeclock',
        'i 2026-10-30 14:30:00 work:acme:meet\n',
      );
      await tester.tap(find.byKey(const Key('stop')));
      await tester.pumpAndSettle();

      expect(find.textContaining('changed on disk'), findsOneWidget);
      // The screen now shows the file as it is: still running, since 14:30.
      expect(find.text('0:30:00'), findsOneWidget);
    });

    trackTest('the menu offers Stop at, Edit and Cancel entry', (
      tester,
      storage,
    ) async {
      await tester.tap(find.byKey(const Key('stop-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Stop at...'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Cancel entry'), findsOneWidget);
    });

    trackTest('Edit opens the entry and saving changes the running one', (
      tester,
      storage,
    ) async {
      await tester.tap(find.byKey(const Key('stop-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit entry'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('account')),
        'work:acme:review',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('save')));
      await tester.pumpAndSettle();

      expect(find.text('Edit entry'), findsNothing);
      expect(
        storage.text('2026-10.timeclock'),
        endsWith('i 2026-10-30 14:00:00 work:acme:review\n'),
      );
      // In the running list only: Quick start leaves out what runs.
      expect(find.text('work:acme:review'), findsOneWidget);
      expect(find.byKey(const Key('quick-work:acme:review')), findsNothing);
    });

    trackTest('Cancel entry asks first, then removes it without a clock-out', (
      tester,
      storage,
    ) async {
      await tester.tap(find.byKey(const Key('stop-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel entry'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel entry?'), findsOneWidget);

      await tester.tap(find.byKey(const Key('keep-running')));
      await tester.pumpAndSettle();
      expect(storage.text('2026-10.timeclock'), _data);
      expect(find.text('Nothing running'), findsNothing);

      await tester.tap(find.byKey(const Key('stop-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cancel-confirm')));
      await tester.pumpAndSettle();

      expect(
        storage.text('2026-10.timeclock'),
        'i 2026-10-30 09:00:00 work:acme:dev\n'
        'o 2026-10-30 11:00:00 work:acme:dev\n',
      );
      expect(find.text('Nothing running'), findsOneWidget);
    });

    Finder modalTile(String account) =>
        find.byKey(Key('quick-account-$account'));
    Finder dialogField() => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );

    trackTest(
      'quick start lists the three most used projects',
      (tester, storage) async {
        final quick = find.byKey(const Key('quick-start'));
        expect(quick, findsOneWidget);
        expect(
          find.descendant(of: quick, matching: find.text('Quick start')),
          findsOneWidget,
        );
        final tiles = find.descendant(
          of: quick,
          matching: find.byType(ListTile),
        );
        expect(
          [
            for (final t in tester.widgetList<ListTile>(tiles))
              (t.title as Text).data,
          ],
          // work: 3 uses in 3 days. personal: 1 recent use. Then a gap, and
          // old and fourth, which do not make it.
          ['work', 'personal', 'side'],
        );
        expect(find.byKey(const Key('quick-old')), findsNothing);
      },
      files: const {
        '2026-10.timeclock':
            'i 2026-10-30 09:00:00 work:acme:dev\n'
            'o 2026-10-30 10:00:00 work:acme:dev\n'
            'i 2026-10-29 09:00:00 work:acme:meet\n'
            'o 2026-10-29 10:00:00 work:acme:meet\n'
            'i 2026-10-28 09:00:00 work:globex:dev\n'
            'o 2026-10-28 10:00:00 work:globex:dev\n'
            'i 2026-10-27 09:00:00 personal:read\n'
            'o 2026-10-27 10:00:00 personal:read\n'
            'i 2026-10-20 09:00:00 side:thing\n'
            'o 2026-10-20 10:00:00 side:thing\n'
            'i 2026-06-01 09:00:00 old:thing\n'
            'o 2026-06-01 10:00:00 old:thing\n',
      },
    );

    trackTest(
      'a project opens a modal with its five last accounts, newest first',
      (tester, storage) async {
        await tester.tap(find.byKey(const Key('quick-work')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('quick-modal')), findsOneWidget);
        final tiles = find.descendant(
          of: find.byKey(const Key('quick-modal')),
          matching: find.byType(ListTile),
        );
        expect(
          [
            for (final t in tester.widgetList<ListTile>(tiles))
              (t.title as Text).data,
          ],
          ['work:a6', 'work:a2', 'work:a5', 'work:a4', 'work:a3'],
        );
        // When each was last started.
        expect(find.text('2026-10-29 09:00'), findsOneWidget);
        // Other projects are not in it.
        expect(modalTile('personal:read'), findsNothing);
      },
      files: const {
        '2026-10.timeclock':
            'i 2026-10-20 09:00:00 work:a1\no 2026-10-20 10:00:00 work:a1\n'
            'i 2026-10-21 09:00:00 work:a2\no 2026-10-21 10:00:00 work:a2\n'
            'i 2026-10-22 09:00:00 work:a3\no 2026-10-22 10:00:00 work:a3\n'
            'i 2026-10-23 09:00:00 work:a4\no 2026-10-23 10:00:00 work:a4\n'
            'i 2026-10-24 09:00:00 work:a5\no 2026-10-24 10:00:00 work:a5\n'
            'i 2026-10-25 09:00:00 work:a2\no 2026-10-25 10:00:00 work:a2\n'
            'i 2026-10-29 09:00:00 work:a6\no 2026-10-29 10:00:00 work:a6\n'
            'i 2026-10-26 09:00:00 personal:read\n'
            'o 2026-10-26 10:00:00 personal:read\n',
      },
    );

    trackTest('the modal leaves out the accounts that run', (
      tester,
      storage,
    ) async {
      // meet runs in the default data; dev does not.
      await tester.tap(find.byKey(const Key('quick-work')));
      await tester.pumpAndSettle();
      expect(modalTile('work:acme:dev'), findsOneWidget);
      expect(modalTile('work:acme:meet'), findsNothing);
    });

    trackTest(
      'a project whose accounts all run says so',
      (tester, storage) async {
        // The project stays in the list.
        await tester.tap(find.byKey(const Key('quick-work')));
        await tester.pumpAndSettle();
        expect(
          find.text('Everything in this project is running'),
          findsOneWidget,
        );
      },
      files: const {
        '2026-10.timeclock': 'i 2026-10-30 14:00:00 work:acme:dev\n',
      },
    );

    trackTest('the whole row opens the modal too', (tester, storage) async {
      await tester.tap(find.widgetWithText(ListTile, 'work'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick-modal')), findsOneWidget);
    });

    trackTest('an account of the modal opens the Start dialog, then starts', (
      tester,
      storage,
    ) async {
      await tester.tap(find.byKey(const Key('quick-work')));
      await tester.pumpAndSettle();
      await tester.tap(modalTile('work:acme:dev'));
      await tester.pumpAndSettle();
      // The modal is gone; the Start dialog has the account, editable.
      expect(find.byKey(const Key('quick-modal')), findsNothing);
      expect(
        tester.widget<TextField>(dialogField()).controller!.text,
        'work:acme:dev',
      );
      // Nothing is written until the dialog is answered.
      expect(storage.text('2026-10.timeclock'), _data);
      await tester.tap(find.byKey(const Key('restart-now')));
      await tester.pumpAndSettle();
      expect(
        storage.text('2026-10.timeclock'),
        endsWith('i 2026-10-30 15:00:00 work:acme:dev\n'),
      );
    });

    trackTest('the play button of a modal account starts it at once', (
      tester,
      storage,
    ) async {
      await tester.tap(find.byKey(const Key('quick-work')));
      await tester.pumpAndSettle();
      final play = find.byKey(const Key('quick-account-play-work:acme:dev'));
      final more = find.byKey(const Key('quick-account-more-work:acme:dev'));
      // Same row, play left of more.
      final rowY = tester.getCenter(modalTile('work:acme:dev')).dy;
      expect(tester.getCenter(play).dy, closeTo(rowY, 0.5));
      expect(tester.getCenter(more).dy, closeTo(rowY, 0.5));
      expect(tester.getCenter(play).dx, lessThan(tester.getCenter(more).dx));
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick-modal')), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        storage.text('2026-10.timeclock'),
        endsWith('i 2026-10-30 15:00:00 work:acme:dev\n'),
      );
      expect(find.text('Started work:acme:dev'), findsOneWidget);
    });

    trackTest('the more button of a modal account opens the Start dialog', (
      tester,
      storage,
    ) async {
      await tester.tap(find.byKey(const Key('quick-work')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('quick-account-more-work:acme:dev')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick-modal')), findsNothing);
      expect(
        tester.widget<TextField>(dialogField()).controller!.text,
        'work:acme:dev',
      );
      expect(storage.text('2026-10.timeclock'), _data);
    });

    trackTest('the account can be edited before starting', (
      tester,
      storage,
    ) async {
      await tester.tap(find.byKey(const Key('quick-work')));
      await tester.pumpAndSettle();
      await tester.tap(modalTile('work:acme:dev'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(), 'work:acme:review');
      await tester.pump();
      await tester.tap(find.byKey(const Key('restart-now')));
      await tester.pumpAndSettle();
      expect(
        storage.text('2026-10.timeclock'),
        endsWith('i 2026-10-30 15:00:00 work:acme:review\n'),
      );
    });

    trackTest('closing the modal starts nothing', (tester, storage) async {
      await tester.tap(find.byKey(const Key('quick-work')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick-modal')), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(storage.text('2026-10.timeclock'), _data);
    });

    trackTest('the Start dialog asks first when the edited account runs', (
      tester,
      storage,
    ) async {
      await tester.tap(find.byKey(const Key('quick-work')));
      await tester.pumpAndSettle();
      await tester.tap(modalTile('work:acme:dev'));
      await tester.pumpAndSettle();
      // work:acme:meet runs in the default data.
      await tester.enterText(dialogField(), 'work:acme:meet');
      await tester.pump();
      await tester.tap(find.byKey(const Key('restart-now')));
      await tester.pumpAndSettle();
      expect(find.text('Already running'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(storage.text('2026-10.timeclock'), _data);
    });

    trackTest('no history, no quick start', (tester, storage) async {
      expect(find.byKey(const Key('quick-start')), findsNothing);
    }, files: const {});

    trackTest(
      'quick start is a named list with the play button on the right',
      (tester, storage) async {
        final quick = find.byKey(const Key('quick-start'));
        final tile = find.descendant(
          of: quick,
          matching: find.widgetWithText(ListTile, 'work'),
        );
        expect(tile, findsOneWidget);
        final play = find.byKey(const Key('quick-work'));
        // Same row, at the right end of it.
        expect(
          tester.getCenter(play).dy,
          closeTo(tester.getCenter(tile).dy, 0.5),
        );
        expect(
          tester.getRect(play).right,
          greaterThan(tester.getRect(tile).right - 40),
        );
        expect(
          tester.getCenter(play).dx,
          greaterThan(
            tester
                .getCenter(
                  find.descendant(of: tile, matching: find.text('work')),
                )
                .dx,
          ),
        );
        // Every row has its own button.
        expect(find.byTooltip('Choose...'), findsNWidgets(3));
      },
      files: const {
        '2026-10.timeclock':
            'i 2026-10-30 09:00:00 work:acme:dev\n'
            'o 2026-10-30 10:00:00 work:acme:dev\n'
            'i 2026-10-29 09:00:00 b:x\no 2026-10-29 10:00:00 b:x\n'
            'i 2026-10-28 09:00:00 c:x\no 2026-10-28 10:00:00 c:x\n',
      },
    );

    trackTest('Stop is an icon button, not a text button', (
      tester,
      storage,
    ) async {
      final stop = find.byKey(const Key('stop'));
      expect(stop, findsOneWidget);
      expect(
        find.descendant(of: stop, matching: find.byIcon(Icons.stop)),
        findsOneWidget,
      );
      expect(find.text('Stop'), findsNothing);
      // Still named for screen readers and long press.
      expect(find.byTooltip('Stop'), findsOneWidget);
    });

    group('daily goals', () {
      Finder card() => find.byKey(const Key('daily-goals'));

      trackTest('show with progress, yellow while in progress', (
        tester,
        storage,
      ) async {
        // work did 3:00 today; the goal is 8h.
        expect(find.text('Daily goals'), findsOneWidget);
        final row = find.byKey(const Key('track-budget-today-work'));
        expect(
          find.descendant(of: row, matching: find.text('3:00 / 8:00')),
          findsOneWidget,
        );
        final brightness = Theme.of(tester.element(row)).brightness;
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('track-goal-bar-today-work')),
              )
              .color,
          goalBarColor(achieved: false, brightness: brightness),
        );
        expect(
          find.byKey(const Key('track-goal-achieved-today-work')),
          findsNothing,
        );
      }, prefs: const {'dailyGoals': '{"work":28800}'});

      trackTest('turn green with a check once reached', (
        tester,
        storage,
      ) async {
        final brightness = Theme.of(tester.element(card())).brightness;
        expect(
          find.byKey(const Key('track-goal-achieved-today-work')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('track-goal-bar-today-work')),
              )
              .color,
          goalBarColor(achieved: true, brightness: brightness),
        );
      }, prefs: const {'dailyGoals': '{"work":10800}'});

      trackTest('one per project, projects with no time show 0:00', (
        tester,
        storage,
      ) async {
        expect(
          find.byKey(const Key('track-budget-today-personal')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('track-budget-today-personal')),
            matching: find.text('0:00 / 1:00'),
          ),
          findsOneWidget,
        );
      }, prefs: const {'dailyGoals': '{"work":28800,"personal":3600}'});

      trackTest(
        'can be for any level, counting its sub-accounts',
        (tester, storage) async {
          // work:acme did 3:00 (dev 2:00 + meet 1:00), only dev did 2:00.
          expect(
            find.descendant(
              of: find.byKey(const Key('track-budget-today-work:acme')),
              matching: find.text('3:00 / 4:00'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('track-budget-today-work:acme:dev')),
              matching: find.text('2:00 / 3:00'),
            ),
            findsOneWidget,
          );
        },
        prefs: const {
          'dailyGoals': '{"work:acme":14400,"work:acme:dev":10800}',
        },
      );

      trackTest(
        'are not the goals of budget.journal',
        (tester, storage) async {
          // The journal has a daily goal for work; Track shows only Settings.
          expect(find.text('Daily goals'), findsNothing);
          expect(
            find.byKey(const Key('track-budget-today-work')),
            findsNothing,
          );
          expect(storage.text('budget.journal'), isNotNull);
        },
        files: const {
          '2026-10.timeclock': _data,
          'budget.journal': '~ daily\n    (work)    3h\n',
        },
      );

      trackTest(
        'the card is just the named list of goals, no totals or accounts',
        (tester, storage) async {
          expect(
            find.descendant(of: card(), matching: find.text('Daily goals')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: card(), matching: find.byType(GoalProgressRow)),
            findsNWidgets(2),
          );
          // Only the project name and done / goal: no account breakdown.
          expect(
            find.descendant(of: card(), matching: find.text('work:acme:dev')),
            findsNothing,
          );
          // Running time counts: dev 2:00 + meet 1:00 running.
          expect(find.text('3:00 / 8:00'), findsOneWidget);
        },
        prefs: const {'dailyGoals': '{"work":28800,"personal":3600}'},
      );

      trackTest('none set, no section', (tester, storage) async {
        expect(find.text('Daily goals'), findsNothing);
      });

      trackTest('never write to budget.journal', (tester, storage) async {
        expect(storage.names, {'2026-10.timeclock'});
      }, prefs: const {'dailyGoals': '{"work":28800}'});
    });
  });
}
