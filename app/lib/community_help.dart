import 'package:flutter/material.dart';

import 'l10n.dart';

enum CommunityHelpTopic { series, group }

class CommunityHelpButton extends StatelessWidget {
  const CommunityHelpButton({required this.topic, super.key});

  final CommunityHelpTopic topic;

  @override
  Widget build(BuildContext context) {
    final title = context.tr(
      topic == CommunityHelpTopic.series ? 'seriesTitle' : 'communityGroups',
    );
    return IconButton.filledTonal(
      tooltip: context.tr('communityHelp').replaceFirst('{title}', title),
      icon: const Icon(Icons.help_outline_rounded),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(sheetContext).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: sheetContext.tr('communityHelpClose'),
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(sheetContext.tr('${topic.name}HelpAbout')),
                const SizedBox(height: 16),
                Text(
                  sheetContext.tr('communityHelpJoin'),
                  style: Theme.of(sheetContext).textTheme.titleSmall,
                ),
                Text(sheetContext.tr('${topic.name}HelpJoin')),
                const SizedBox(height: 12),
                Text(
                  sheetContext.tr('communityHelpCreate'),
                  style: Theme.of(sheetContext).textTheme.titleSmall,
                ),
                Text(sheetContext.tr('${topic.name}HelpCreate')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
