import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/app_settings.dart';
import '../state/visibility.dart';

/// Every project with a checkbox: the checked ones are hidden. Each change is
/// saved right away.
class HiddenProjectsDialog extends ConsumerWidget {
  const HiddenProjectsDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(allProjectsProvider);
    final hidden = ref.watch(settingsProvider.select((s) => s.hiddenProjects));
    final notifier = ref.read(settingsProvider.notifier);

    return AlertDialog(
      title: const Text('Hidden projects'),
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      content: SizedBox(
        width: double.maxFinite,
        child: projects.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text('No projects yet'),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final project in projects)
                    CheckboxListTile(
                      key: Key('hide-$project'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 24,
                      ),
                      title: Text(project),
                      value: hidden.contains(project),
                      onChanged: (value) =>
                          notifier.setProjectHidden(project, value!),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
