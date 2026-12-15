import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zaihandazi/home_banner.dart';

void main() {
  testWidgets('home banners fit a narrow large-text screen and can switch', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var bannerCount = 2;
    final client = MockClient((request) async {
      expect(request.url.queryParameters['surface'], 'app');
      return http.Response(
        jsonEncode({
          'data': [
            for (var i = 1; i <= bannerCount; i++)
              {
                'id': '$i',
                'copy': {
                  'zh': {'title': '封面 $i'},
                  if (i == 1)
                    'en': {
                      'title': 'See what is happening this weekend',
                      'description': 'Find an activity and meet new people.',
                      'action': 'Explore activities',
                    },
                },
                'target_path': '/explore',
                'image_url': 'https://example.test/banner-$i.webp',
                'theme': 'ocean',
              },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: HomeBanner(fallback: Text('Fallback')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('See what is happening this weekend'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final next = find.byTooltip('Next highlight');
      await tester.ensureVisible(next);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('封面 2'), findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);

      final heading = find.text('封面 2');
      final slowDrag = await tester.startGesture(tester.getCenter(heading));
      for (var i = 0; i < 8; i++) {
        await slowDrag.moveBy(const Offset(-11, 0));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 200));
      await slowDrag.up();
      await tester.pump();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(heading, findsOneWidget);
      await tester.pumpAndSettle();
      final first = find.text('See what is happening this weekend');
      expect(first, findsOneWidget);
      expect(heading, findsNothing);
      await tester.drag(first, const Offset(-12, 0));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.drag(first, const Offset(0, -54));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.ensureVisible(next);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(840, 460);
      await tester.pumpAndSettle();
      expect(find.text('封面 2'), findsOneWidget);
      expect(tester.takeException(), isNull);

      bannerCount = 1;
      await tester.state<HomeBannerState>(find.byType(HomeBanner)).refresh();
      await tester.pumpAndSettle();
      expect(next, findsNothing);
      expect(first, findsOneWidget);
      await tester.drag(first, const Offset(-110, 0));
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
    }, () => client);
  });
}
