import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zaihandazi/activity_calendar.dart';
import 'package:zaihandazi/community_help.dart';
import 'package:zaihandazi/event_service.dart';
import 'package:zaihandazi/main.dart';

const regions = [
  {'level': 1, 'code': 'region-province', 'name_zh_cn': 'Province'},
  {
    'level': 2,
    'code': 'region-city',
    'parent_code': 'region-province',
    'name_zh_cn': 'City',
  },
  {
    'level': 3,
    'code': 'region-ward',
    'parent_code': 'region-city',
    'name_zh_cn': 'Ward',
  },
];
const categories = [
  {'level': 1, 'id': 'outdoors', 'code': 'outdoors', 'name_zh_cn': 'Outdoors'},
  {
    'level': 2,
    'id': 'hiking',
    'code': 'hiking',
    'parent_id': 'outdoors',
    'name_zh_cn': 'Hiking',
  },
  {'level': 1, 'id': 'arts', 'code': 'arts', 'name_zh_cn': 'Arts'},
];

Future<void> select(WidgetTester tester, String field, String item) async {
  await tester.tap(find.byTooltip(field));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, item));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('discovery loads catalog categories and filters on the server', (
    tester,
  ) async {
    final queries = <Map<String, String>>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/activities'))
        queries.add(request.url.queryParameters);
      return http.Response(
        jsonEncode({
          'data': switch (path) {
            '/api/v1/regions' => regions,
            '/api/v1/categories' => categories,
            _ => {'items': [], 'nextCursor': null, 'hasMore': false},
          },
        }),
        200,
      );
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverPage(
              events: const [],
              loadRegions: true,
              regionalLoader: EventService.list,
              onOpen: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await select(tester, 'Province / metro', 'Province');
      await select(tester, 'City / county / district', 'City');
      await select(tester, 'Subdistrict', 'Ward');
      await select(tester, 'Main activity category', 'Outdoors');
      expect(queries.last, containsPair('categoryId', 'outdoors'));
      expect(queries.last, containsPair('district', 'region-ward'));
      await select(tester, 'Activity subcategory', 'Hiking');
      expect(queries.last, containsPair('categoryId', 'hiking'));
      await select(tester, 'Main activity category', 'Arts');
      expect(queries.last, containsPair('categoryId', 'arts'));
      expect(queries.last, containsPair('district', 'region-ward'));
      expect(find.text('Hiking'), findsNothing);
    }, () => client);
  });

  testWidgets('calendar month navigation preserves the selected region', (
    tester,
  ) async {
    final queries = <Map<String, String>>[];
    final client = MockClient((request) async {
      final isCatalog = request.url.path.endsWith('/regions');
      if (!isCatalog) queries.add(request.url.queryParameters);
      return http.Response(
        jsonEncode({
          'data': isCatalog
              ? regions
              : {'items': [], 'nextCursor': null, 'hasMore': false},
        }),
        200,
      );
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(home: ActivityCalendarPage(openEvent: (_, _) async {})),
      );
      await tester.pumpAndSettle();
      await select(tester, 'Province / metro', 'Province');
      await select(tester, 'City / county / district', 'City');
      await select(tester, 'Subdistrict', 'Ward');
      final originalMonth = queries.last['from'];
      expect(queries.last, containsPair('district', 'region-ward'));
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      expect(queries.last['from'], isNot(originalMonth));
      expect(queries.last, containsPair('city', 'region-province'));
      expect(queries.last, containsPair('district', 'region-ward'));
    }, () => client);
  });

  testWidgets('community help opens and dismisses in place', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Text('Community catalog'),
              CommunityHelpButton(topic: CommunityHelpTopic.series),
              CommunityHelpButton(topic: CommunityHelpTopic.group),
            ],
          ),
        ),
      ),
    );
    for (final title in ['Activity series', 'Activity groups']) {
      await tester.tap(find.byTooltip('About $title'));
      await tester.pumpAndSettle();
      expect(find.text('How to take part'), findsOneWidget);
      expect(find.text('How to create one'), findsOneWidget);
      await tester.tap(find.byTooltip('Close guide'));
      await tester.pumpAndSettle();
      expect(find.text('Community catalog'), findsOneWidget);
    }
  });
}
