import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zaihandazi/member_level_catalog.dart';
import 'package:zaihandazi/member_level_guide.dart';

void main() {
  testWidgets('the original newcomer medal also appears at profile size', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              RankedMemberName('New member', level: 1),
              ProfileLevelMedal(1),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Profile level'), findsOneWidget);
    expect(find.text('Newcomer'), findsOneWidget);
    final medals = tester.widgetList<Image>(find.byType(Image));
    expect(medals.map((image) => image.width), [18.0, 56.0]);
    expect(
      medals.map((image) => image.image),
      everyElement(const AssetImage('assets/damumu-brand/level-1.webp')),
    );
  });

  testWidgets(
    'the guide opens at the profile level and shows each medal and quota',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 590));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: MemberLevelGuideButton(profileLevel: 2)),
        ),
      );

      await tester.tap(find.text('Level guide'));
      await tester.pumpAndSettle();
      expect(find.byType(MemberMedal), findsNWidgets(4));
      expect(find.text('Junior host'), findsOneWidget);
      expect(find.text('Profile level'), findsOneWidget);
      expect(find.text('Successfully host 3+ activities'), findsOneWidget);

      await tester.tap(find.text('Lv3'));
      await tester.pumpAndSettle();
      expect(find.text('Standout host'), findsOneWidget);
      expect(find.text('Profile level'), findsNothing);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);

      await tester.tap(find.text('Lv4'));
      await tester.pumpAndSettle();
      expect(find.text('Gold host'), findsOneWidget);
      expect(find.text('30'), findsOneWidget);
      expect(find.textContaining('Up to 12 per plan'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Level guide'), findsOneWidget);
      expect(find.byType(MemberMedal), findsNothing);
    },
  );
  testWidgets('uses the server level name and separate permissions', (
    tester,
  ) async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'data': [
            {
              'level': 6,
              'name_zh_cn': '优选',
              'name_en_us': 'Community mentor',
              'name_ko_kr': '멘토',
              'open_limit': 22,
              'monthly_limit': 33,
              'can_create_series': false,
              'can_create_groups': true,
              'recurring_limit': 0,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    await http.runWithClient(MemberLevelCatalog.load, () => client);
    await tester.pumpWidget(
      MemberLevelCatalog(
        child: const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                MemberLevelBadge(6),
                MemberLevelGuideButton(profileLevel: 6),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Community mentor'), findsOneWidget);
    await tester.tap(find.text('Level guide'));
    await tester.pumpAndSettle();
    expect(find.text('Granted by an administrator'), findsOneWidget);
    expect(find.text('22'), findsOneWidget);
    expect(find.text('33'), findsOneWidget);
    expect(find.text('Can create activity groups'), findsOneWidget);
    expect(find.text('Can create activity series'), findsNothing);
  });
}
