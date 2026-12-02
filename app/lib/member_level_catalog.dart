import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const _api = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://api.damumu.com/api/v1',
);

class MemberLevelDefinition {
  MemberLevelDefinition(Map<String, dynamic> data)
    : rank = data['level'] as int,
      names = {
        'zh': data['name_zh_cn'] as String,
        'en': data['name_en_us'] as String,
        'ko': data['name_ko_kr'] as String,
      },
      badge = data['badge_url'] as String?,
      open = data['open_limit'] as int,
      recent = data['monthly_limit'] as int,
      recurring = data['recurring_limit'] as int,
      groups = data['can_create_groups'] as bool,
      series = data['can_create_series'] as bool;

  final int rank;
  final Map<String, String> names;
  final String? badge;
  final int open;
  final int recent;
  final int recurring;
  final bool groups;
  final bool series;

  String name(BuildContext context) =>
      names[Localizations.localeOf(context).languageCode] ?? names['zh']!;
}

class MemberLevelCatalog
    extends InheritedNotifier<ValueNotifier<Map<int, MemberLevelDefinition>>> {
  MemberLevelCatalog({super.key, required super.child})
    : super(notifier: _rows);

  static final _rows = ValueNotifier<Map<int, MemberLevelDefinition>>({});
  static Future<void>? _loading;

  static Map<int, MemberLevelDefinition> of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MemberLevelCatalog>()
          ?.notifier
          ?.value ??
      const {};

  static Future<void> load() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  static Future<void> _load() async {
    try {
      final response = await http
          .get(Uri.parse('$_api/member-levels'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return;
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final definitions = (body['data'] as List).map(
        (row) => MemberLevelDefinition((row as Map).cast<String, dynamic>()),
      );
      _rows.value = {for (final row in definitions) row.rank: row};
    } catch (_) {
      // Keep the last catalog during transient network or rollout failures.
    }
  }
}
