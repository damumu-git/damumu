import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zaihandazi/event_service.dart';
import 'package:zaihandazi/main.dart';

void main() {
  test('create preserves an open-ended cost and optional age bound', () async {
    late Map<String, dynamic> body;
    final client = MockClient((request) async {
      body = (jsonDecode(request.body) as Map).cast<String, dynamic>();
      return http.Response(
        jsonEncode({
          'data': {'id': 'event-id'},
        }),
        200,
      );
    });

    await http.runWithClient(
      () => EventService.create(
        token: 'token',
        categoryId: 'category-id',
        title: '测试活动',
        description: '活动说明',
        cityCode: 'city',
        districtCode: 'district',
        startsAt: DateTime.utc(2026, 12, 2, 10),
        endsAt: DateTime.utc(2026, 12, 2, 12),
        capacity: 8,
        priceMin: 50000,
        priceMax: null,
        minAge: 25,
        maxAge: null,
        approvalRequired: true,
        beginnerFriendly: false,
      ),
      () => client,
    );

    expect(body['priceMin'], 50000);
    expect(body['priceMax'], isNull);
    expect(body['minAge'], 25);
    expect(body['maxAge'], isNull);
  });

  test(
    'settings patch explicitly clears bounds and preserves open cost',
    () async {
      late Map<String, dynamic> body;
      final client = MockClient((request) async {
        body = (jsonDecode(request.body) as Map).cast<String, dynamic>();
        return http.Response(jsonEncode({'data': body}), 200);
      });

      await http.runWithClient(
        () => EventService.updateParticipationSettings(
          token: 'token',
          eventId: 'event-id',
          rowVersion: 3,
          priceMin: 50000,
          priceMax: null,
          minAge: null,
          maxAge: 40,
        ),
        () => client,
      );

      expect(body['updateAgeRange'], isTrue);
      expect(body['updatePriceRange'], isTrue);
      expect(body['priceMax'], isNull);
      expect(body['minAge'], isNull);
      expect(body['maxAge'], 40);
    },
  );

  testWidgets(
    'edit form restores a custom amount and wraps on a narrow phone',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: ParticipationSettingsPage(
            token: 'token',
            eventId: 'event-id',
            event: const {
              'row_version': 1,
              'price_amount': 12000,
              'price_min': 12000,
              'price_max': 12000,
              'min_age': 25,
              'max_age': 40,
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('手动输入'), findsOneWidget);
      final amount = tester.widget<TextField>(find.byType(TextField));
      expect(amount.controller?.text, '12,000');
      expect(find.text('25–40岁'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
