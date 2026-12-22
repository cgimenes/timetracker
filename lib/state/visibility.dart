import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/account.dart';
import '../data/timeclock_repository.dart';
import '../settings/app_settings.dart';
import 'budgets.dart';
import 'entries.dart';

/// Every entry except the ones of the projects hidden in Settings.
final visibleEntriesProvider = Provider<List<StoredEntry>>((ref) {
  final entries = ref.watch(entriesProvider).value?.entries ?? const [];
  final hidden = ref.watch(settingsProvider.select((s) => s.hiddenProjects));
  if (hidden.isEmpty) return entries;
  return entries
      .where((e) => !hidden.contains(projectOf(e.entry.account)))
      .toList();
});

/// Projects of the entries and the goals, sorted, hidden ones included. A
/// hidden project is listed even when nothing uses it any more.
final allProjectsProvider = Provider<List<String>>((ref) {
  final entries = ref.watch(entriesProvider).value?.entries ?? const [];
  final budgets = ref.watch(budgetsProvider).value?.budgets ?? const [];
  final settings = ref.watch(settingsProvider);
  final projects = {
    for (final e in entries) projectOf(e.entry.account),
    for (final b in budgets) projectOf(b.account),
    for (final account in settings.dailyGoals.keys) projectOf(account),
    ...settings.hiddenProjects,
  };
  return projects.toList()..sort();
});
