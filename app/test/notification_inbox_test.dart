import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zaihandazi/auth.dart';
import 'package:zaihandazi/main.dart';

void main() {
  testWidgets('notification groups filter unread and open the available chat', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(330, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = AuthController()
      ..token = 'fixture'
      ..user = const AuthUser(
        id: 'viewer',
        nickname: 'Viewer',
        email: 'viewer@example.test',
      );
    addTearDown(auth.dispose);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    const legacyId = '00000000-0000-4000-8000-000000000001';
    var read = false;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/me/notifications/new/read') {
        expect(request.method, 'POST');
        read = true;
      }
      return http.Response(
        jsonEncode({
          'data': switch (path) {
            '/api/v1/conversations' => [
              {
                'id': 'chat-1',
                'conversation_type': 'event',
                'display_title': '活动对话',
              },
            ],
            '/api/v1/conversations/chat-1/messages' => {
              'items': [],
              'hasMore': false,
              'conversationStatus': 'active',
            },
            '/api/v1/me/notifications' => [
              {
                'id': 'new',
                'notification_type': 'new_message',
                'title': '收到新消息',
                'body': legacyId,
                'created_at': today.toIso8601String(),
                'read_at': read ? today.toIso8601String() : null,
                'data': jsonEncode({'conversationId': 'chat-1'}),
              },
              {
                'id': 'old',
                'notification_type': 'event_cover_reviewed',
                'title': '图片审核通过',
                'body': '周末涂鸦',
                'created_at': DateTime(
                  now.year,
                  now.month,
                  now.day - 1,
                  12,
                ).toIso8601String(),
                'read_at': today.toIso8601String(),
              },
            ],
            _ => {},
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        DaziApp(
          authController: auth,
          home: Scaffold(
            body: MessagesPage(
              active: true,
              onUnreadChanged: () async {},
              onConversationChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('通知'));
      await tester.pumpAndSettle();
      expect(find.text('今天'), findsOneWidget);
      expect(find.text('昨天'), findsOneWidget);
      expect(find.text(legacyId), findsNothing);
      expect(find.text('打开消息会话查看内容'), findsOneWidget);
      await tester.tap(find.text('仅看未读'));
      await tester.pumpAndSettle();
      expect(find.text('图片审核通过'), findsNothing);
      await tester.tap(find.text('收到新消息'));
      await tester.pumpAndSettle();
      expect(read, isTrue);
      expect(find.byType(ChatPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);
  });
}
