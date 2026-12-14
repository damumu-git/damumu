import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zaihandazi/auth.dart';
import 'package:zaihandazi/main.dart';

void main() {
  testWidgets('home My Activities keeps the same search and event cards', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(600, 1150));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = AuthController()..token = 'fixture';
    addTearDown(auth.dispose);
    final client = MockClient((request) async {
      if (request.url.path != '/api/v1/me/activities') {
        return http.Response('{"data":[]}', 404);
      }
      expect(request.url.queryParameters['confirmedOnly'], 'true');
      expect(request.url.queryParameters.containsKey('owned'), isFalse);
      return http.Response(
        '{"data":{"items":[{"id":"mine","title":"Needle my activity","event_status":"published",'
        '"starts_at":"2099-01-01T10:00:00Z","ends_at":"2099-01-01T12:00:00Z"}],"hasMore":false}}',
        200,
      );
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        DaziApp(
          home: AuthScope(
            controller: auth,
            child: Scaffold(
              body: HomePage(
                events: [
                  EventItem(
                    id: 1,
                    emoji: '📍',
                    title: 'Needle public activity',
                    category: 'test',
                    time: '',
                    area: '',
                    distance: '',
                    host: '',
                    hostScore: 0,
                    joined: 1,
                    capacity: 6,
                  ),
                ],
                onOpen: (_) {},
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('home-search-field'));
      await tester.enterText(search, 'Needle');
      expect(find.text('Needle public activity'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '我的活动'));
      await tester.pumpAndSettle();
      expect(find.byType(MyActivitiesPage), findsNothing);
      expect(tester.widget<TextField>(search).controller?.text, 'Needle');
      expect(find.text('Needle public activity'), findsNothing);
      expect(find.text('Needle my activity'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);
  });

  testWidgets('my activities loads another page and searches on the server', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requests = <Uri>[];
    final client = MockClient((request) async {
      if (request.url.path == '/api/v1/app/my-activity-filters') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'past',
                'state': 'history',
                'scope': 'both',
                'name_zh': '过往活动',
                'name_ko': '지난 활동',
                'name_en': 'Past',
              },
              {
                'id': 'review',
                'state': 'feedback',
                'scope': 'joined',
                'name_zh': '待评价',
                'name_ko': '평가 대기',
                'name_en': 'Review',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      requests.add(request.url);
      expect(request.url.path, '/api/v1/me/activities');
      expect(request.url.queryParameters['limit'], '20');
      final searching = request.url.queryParameters['q'] == 'needle';
      final next = request.url.queryParameters['cursor'] != null;
      final count = searching
          ? 0
          : next
          ? 1
          : 20;
      final data = {
        'items': [
          for (var index = 0; index < count; index++)
            {
              'id':
                  '00000000-0000-4000-8000-${(index + (next ? 20 : 0)).toString().padLeft(12, '0')}',
              'title': 'Page row ${index + (next ? 20 : 0)}',
              'event_status': 'published',
              'member_role': 'participant',
              'membership_status': 'approved',
              'starts_at': '2099-01-01T10:00:00Z',
              'ends_at': '2099-01-01T12:00:00Z',
              'price_amount': 0,
            },
        ],
        'hasMore': !searching && !next,
        'nextCursor': !searching && !next ? 'fixture-cursor' : null,
      };
      return http.Response(jsonEncode({'data': data}), 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const DaziApp(home: MyActivitiesPage(token: 'fixture')),
      );
      await tester.pumpAndSettle();
      expect(requests.length, 1);
      expect(requests.first.queryParameters['owned'], 'false');
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Opacity && widget.opacity == .10,
        ),
        findsWidgets,
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(
        requests.any(
          (uri) => uri.queryParameters['cursor'] == 'fixture-cursor',
        ),
        isTrue,
      );
      await tester.enterText(find.byType(TextField).first, 'needle');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['q'], 'needle');
      expect(requests.last.queryParameters['cursor'], isNull);
      await tester.tap(find.text('我发布的'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['owned'], 'true');
      expect(requests.last.queryParameters['cursor'], isNull);
      expect(find.text('待评价'), findsNothing);
      await tester.tap(find.text('过往活动'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['eventState'], 'history');
      expect(find.byType(TabBar), findsOneWidget);
      expect(find.widgetWithText(FilterChip, '过往活动'), findsOneWidget);
      await tester.tap(find.text('过往活动'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['eventState'], 'all');
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);
  });
}
