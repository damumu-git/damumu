import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zaihandazi/app_repeat_editor.dart';
import 'package:zaihandazi/event_service.dart';

void main() {
  final first = DateTime.utc(2090, 1, 14, 16);
  final end = first.add(const Duration(hours: 2));

  test(
    'App repeat limits include the level, duration and the end of the final occurrence',
    () {
      const eight = AppRepeat(frequency: 'daily', count: 8);
      expect(eight.occurrenceCount, 9);
      expect(eight.fits(first, end, 12), isTrue);
      expect(eight.fits(first, end, 4), isFalse);
      expect(
        const AppRepeat(frequency: 'daily', count: 9).fits(first, end, 12),
        isFalse,
      );
      expect(
        const AppRepeat(frequency: 'weekly', count: 8).fits(first, end, 12),
        isTrue,
      );
      expect(
        const AppRepeat(frequency: 'biweekly', count: 5).fits(first, end, 12),
        isFalse,
      );
      expect(
        const AppRepeat(frequency: 'monthly', count: 2).fits(first, end, 12),
        isFalse,
      );
      expect(
        eight.fits(first, first.add(const Duration(hours: 26)), 12),
        isFalse,
      );
    },
  );

  test(
    'custom Korean dates support four repeats and use the App-only publishing route',
    () async {
      final repeat = AppRepeat(
        frequency: 'custom',
        dates: List.generate(4, (i) => DateTime.utc(2090, 1, i + 16)),
      );
      expect(repeat.fits(first, end, 5), isTrue);
      expect(repeat.fits(first, end, 4), isFalse);
      expect(repeat.occurrenceCount, isNull);
      final client = MockClient((request) async {
        expect(request.url.path, '/api/v1/app/events/recurring');
        final body = jsonDecode(request.body);
        expect(body['repeatFrequency'], 'custom');
        expect(body['repeatDates'], [
          '2090-01-16',
          '2090-01-17',
          '2090-01-18',
          '2090-01-19',
        ]);
        expect(body['startsAt'], '2090-01-14T16:00:00.000Z');
        return http.Response('{"data":{"id":"event"}}', 200);
      });
      await http.runWithClient(
        () => EventService.create(
          token: 'fixture',
          categoryId: 'category',
          title: 'Recurring fixture',
          description: 'Fixture',
          cityCode: 'KR-11',
          districtCode: 'KR-11440',
          startsAt: first,
          endsAt: end,
          capacity: 6,
          priceMin: 0,
          priceMax: 0,
          approvalRequired: false,
          beginnerFriendly: false,
          appRecurrence: true,
          repeatFrequency: repeat.frequency,
          repeatDates: repeat.requestedDates,
        ),
        () => client,
      );
    },
  );
}
