// Opt-in export of production widgets with isolated, fictional scenario data.
// flutter test test/marketing_capture_test.dart --dart-define=EXPORT_MARKETING=true
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zaihandazi/app_theme.dart';
import 'package:zaihandazi/auth.dart';
import 'package:zaihandazi/main.dart';
import 'package:zaihandazi/social_service.dart';

void main() {
  testWidgets('export current App screens for the launch campaign', (
    tester,
  ) async {
    if (!const bool.fromEnvironment('EXPORT_MARKETING')) return;
    SharedPreferences.setMockInitialValues({'app_locale': 'zh'});
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() async {
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
      for (final entry in {
        AppTypography.family: [
          'ResourceHanRoundedCN-Regular.ttf',
          'ResourceHanRoundedCN-Bold.ttf',
        ],
        'Noto Sans KR': ['NotoSansKR-VF.ttf'],
        'Noto Emoji': ['NotoEmoji-VF.ttf'],
      }.entries) {
        final loader = FontLoader(entry.key);
        for (final font in entry.value) {
          loader.addFont(rootBundle.load('assets/fonts/$font'));
        }
        await loader.load();
      }
    });
    final now = DateTime.now();
    final saturday = now.add(
      Duration(days: ((DateTime.saturday - now.weekday + 6) % 7) + 1),
    );
    final starts = DateTime(saturday.year, saturday.month, saturday.day, 14);
    final events = <EventItem>[
      EventItem(
        id: 701,
        emoji: '☕',
        title: '延南洞咖啡与桌游',
        category: '轻松社交',
        time: '周六 14:00',
        area: '首尔 · 麻浦区',
        distance: '1.2 km',
        host: '小满',
        hostScore: 0,
        joined: 3,
        capacity: 6,
        price: '预计 ₩8,000 / 人',
        priceAmount: 8000,
        coverCategoryCode: 'social',
        coverSubcategoryCode: 'board_games',
        startsAt: starts,
        endsAt: starts.add(const Duration(hours: 2)),
        approval: true,
        description:
            '找一家舒服的咖啡馆，从一局简单的桌游开始。\n\n不需要熟悉规则，也不用准备话题。带上好奇心，边玩边认识新朋友。\n\n饮品由大家到店自行选择和结算。',
        tags: ['桌游', '咖啡'],
      ),
      EventItem(
        id: 702,
        emoji: '🚲',
        title: '汉江轻骑行，一起看风景',
        category: '户外旅行',
        time: '周日 15:00',
        area: '首尔 · 永登浦区',
        distance: '2.4 km',
        host: '阿泽',
        hostScore: 0,
        joined: 4,
        capacity: 8,
        coverCategoryCode: 'outdoors',
        coverSubcategoryCode: 'cycling',
        startsAt: starts.add(const Duration(days: 1)),
        endsAt: starts.add(const Duration(days: 1, hours: 2)),
      ),
      EventItem(
        id: 703,
        emoji: '🏸',
        title: '下班后打一场羽毛球',
        category: '运动健身',
        time: '周五 19:30',
        area: '首尔 · 江南区',
        distance: '3.1 km',
        host: '小夏',
        hostScore: 0,
        joined: 2,
        capacity: 4,
        priceAmount: 10000,
        coverCategoryCode: 'sports',
        coverSubcategoryCode: 'badminton',
      ),
      EventItem(
        id: 704,
        emoji: '🎨',
        title: '把周末留给一场展览',
        category: '文化艺术',
        time: '周六 13:00',
        area: '首尔 · 城东区',
        distance: '4.0 km',
        host: '可可',
        hostScore: 0,
        joined: 2,
        capacity: 5,
        coverCategoryCode: 'culture',
        coverSubcategoryCode: 'exhibition',
      ),
    ];
    final auth = AuthController()
      ..user = const AuthUser(
        id: 'campaign-demo',
        nickname: '小木',
        email: 'demo@example.invalid',
        avatarUrl: '',
      );
    const boundary = Key('marketing-capture');
    var captureScale = 3.0;
    Future<void> mount(Widget child) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: DaziApp(
            key: UniqueKey(),
            home: AuthScope(controller: auth, child: child),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      await tester.runAsync(() async {
        for (final element in find.byType(Image).evaluate()) {
          final image = element.widget as Image;
          if (image.image is AssetImage) {
            await precacheImage(image.image, element);
          }
        }
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final render = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundary),
      );
      await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: captureScale);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('../marketing/launch-2026-12/screenshots/$name.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    final client = MockClient((request) async {
      Object data = <Object>[];
      if (request.url.path.endsWith('/messages')) {
        data = {
          'items': [
            {
              'id': 'm6',
              'sender_user_id': 'organizer',
              'sender_name': '小满',
              'body': '好呀，那我们周六见～',
              'message_type': 'text',
              'created_at': now.toUtc().toIso8601String(),
            },
            {
              'id': 'm5',
              'sender_user_id': 'campaign-demo',
              'sender_name': '小木',
              'body': '那我负责带好奇心！',
              'message_type': 'text',
              'created_at': now
                  .subtract(const Duration(seconds: 30))
                  .toUtc()
                  .toIso8601String(),
            },
            {
              'id': 'm4',
              'sender_user_id': 'friend',
              'sender_name': '小夏',
              'body': '没关系，大家边玩边学就好。',
              'message_type': 'text',
              'created_at': now
                  .subtract(const Duration(minutes: 1))
                  .toUtc()
                  .toIso8601String(),
            },
            {
              'id': 'm3',
              'sender_user_id': 'campaign-demo',
              'sender_name': '小木',
              'body': '我也很期待！第一次玩，规则请多指教。',
              'message_type': 'text',
              'created_at': now
                  .subtract(const Duration(minutes: 2))
                  .toUtc()
                  .toIso8601String(),
            },
            {
              'id': 'm2',
              'sender_user_id': 'friend',
              'sender_name': '小夏',
              'body': '我带一盒适合新手的桌游，大家轻松玩～',
              'message_type': 'text',
              'created_at': now
                  .subtract(const Duration(minutes: 4))
                  .toUtc()
                  .toIso8601String(),
            },
            {
              'id': 'm1',
              'sender_user_id': 'organizer',
              'sender_name': '小满',
              'body': '欢迎加入！周六下午两点见，一起喝杯咖啡。',
              'message_type': 'text',
              'created_at': now
                  .subtract(const Duration(minutes: 5))
                  .toUtc()
                  .toIso8601String(),
            },
          ],
          'hasMore': false,
          'status': 'active',
        };
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await http.runWithClient(() async {
      await mount(AppShell(initialEvents: events, loadRemoteEvents: false));
      await capture('01-home');
      await tester.tap(find.byKey(const Key('main-nav-1')));
      await capture('02-discover');
      await tester.tap(find.byKey(const Key('main-nav-2')));
      await capture('04-create');
      await mount(
        EventDetailPage(
          event: events.first,
          onChanged: () {},
          onOpenMyActivities: () {},
        ),
      );
      await capture('03-detail');
      // The token is a fictional test fixture and never reaches a real API.
      auth.token = 'campaign-fixture';
      await mount(
        const ChatPage(
          conversation: ConversationItem(
            id: 'campaign-chat',
            type: 'event',
            title: '延南洞咖啡与桌游',
            unreadCount: 0,
            memberCount: 3,
          ),
        ),
      );
      await capture('05-chat');
      auth.token = null;
      await mount(AuthPage(avatarLoader: (_) async => const []));
      await capture('06-login');
      await tester.binding.setSurfaceSize(const Size(1032, 1376));
      captureScale = 2;
      await mount(AppShell(initialEvents: events, loadRemoteEvents: false));
      await capture('ipad-01-home');
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      rail.onDestinationSelected!(1);
      await capture('ipad-02-discover');
      rail.onDestinationSelected!(2);
      await capture('ipad-04-create');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }, () => client);
  });
}
