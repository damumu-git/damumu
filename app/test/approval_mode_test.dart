import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zaihandazi/event_service.dart';
import 'package:zaihandazi/form_help.dart';
import 'package:zaihandazi/main.dart';

void main() {
  testWidgets('publisher can explicitly choose whether approval is required', (
    tester,
  ) async {
    var approvalRequired = true;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ApprovalModeSelector(
              value: approvalRequired,
              onChanged: (value) => setState(() => approvalRequired = value),
            ),
          ),
        ),
      ),
    );

    expect(find.text('报名方式'), findsOneWidget);
    expect(find.byType(FormHelpButton), findsOneWidget);
    await tester.tap(find.byType(FormHelpButton));
    await tester.pumpAndSettle();
    expect(find.text('申请者需经你确认后才能加入活动'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextButton),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('直接加入'));
    await tester.pumpAndSettle();
    expect(approvalRequired, isFalse);
    await tester.tap(find.byType(FormHelpButton));
    await tester.pumpAndSettle();
    expect(find.text('报名后直接加入活动'), findsOneWidget);
  });

  test('approval choice is sent as the matching API mode', () async {
    final receivedModes = <String>[];
    final client = MockClient((request) async {
      receivedModes.add(
        (jsonDecode(request.body) as Map<String, dynamic>)['approvalMode']
            as String,
      );
      return http.Response(
        jsonEncode({
          'data': {'id': 'event-id'},
        }),
        200,
      );
    });

    await http.runWithClient(() async {
      for (final required in [true, false]) {
        await EventService.create(
          token: 'token',
          categoryId: 'category-id',
          title: '测试活动',
          description: '活动说明',
          cityCode: 'city',
          districtCode: 'district',
          startsAt: DateTime.utc(2026, 10, 1, 10),
          endsAt: DateTime.utc(2026, 10, 1, 12),
          capacity: 8,
          priceMin: 0,
          priceMax: 0,
          approvalRequired: required,
          beginnerFriendly: false,
        );
      }
    }, () => client);

    expect(receivedModes, ['manual', 'automatic']);
  });
}
