import 'package:flutter/widgets.dart';

import 'activity_series.dart';
import 'l10n.dart';

class MyActivityFilter {
  const MyActivityFilter(
    this.id,
    this.state,
    this.scope, {
    this.names,
    this.fallback,
  });

  final String id;
  final String state;
  final String scope;
  final Map<String, String>? names;
  final String? fallback;

  bool appliesTo(bool hosted) =>
      scope == 'both' || scope == (hosted ? 'hosted' : 'joined');

  String label(BuildContext context) =>
      names?[Localizations.localeOf(context).languageCode] ??
      names?['zh'] ??
      context.tr(fallback!);

  static const defaults = [
    MyActivityFilter(
      'upcoming',
      'upcoming',
      'both',
      fallback: 'myActivityCurrent',
    ),
    MyActivityFilter(
      'feedback',
      'feedback',
      'joined',
      fallback: 'myActivityPendingFeedback',
    ),
    MyActivityFilter(
      'history',
      'history',
      'both',
      fallback: 'myActivityHistory',
    ),
  ];

  static Future<List<MyActivityFilter>> load() async {
    final data = await ActivitySeriesService.request(
      '/app/my-activity-filters',
    );
    return ActivitySeriesService.rows(data)
        .map(
          (row) => MyActivityFilter(
            row['id'] as String,
            row['state'] as String,
            row['scope'] as String,
            names: {
              for (final language in ['zh', 'ko', 'en'])
                language: row['name_$language'] as String,
            },
          ),
        )
        .toList();
  }
}
