import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zaihandazi/auth.dart';
import 'package:zaihandazi/chat_edge_back.dart';
import 'package:zaihandazi/main.dart';
import 'package:zaihandazi/social_service.dart';

void main() {
  testWidgets('inbox chat goes back on a deliberate rightward edge swipe', (
    tester,
  ) async {
    var backCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 20,
              child: ChatEdgeBack(onBack: () => backCount++),
            ),
          ],
        ),
      ),
    );
    await tester.dragFrom(const Offset(80, 100), const Offset(180, 0));
    await tester.dragFrom(const Offset(10, 100), const Offset(0, 180));
    expect(backCount, 0);
    await tester.dragFrom(const Offset(10, 100), const Offset(180, 0));
    expect(backCount, 1);
  });

  for (final type in ['event', 'direct']) {
    testWidgets('$type chat aligns short message history at the top', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final auth = AuthController()
        ..token = 'test-token'
        ..user = const AuthUser(
          id: 'viewer',
          nickname: 'Viewer',
          email: 'viewer@example.test',
        );
      addTearDown(auth.dispose);
      final now = DateTime.now().toUtc();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/read')) {
          return http.Response('{"data":{}}', 200);
        }
        return http.Response(
          jsonEncode({
            'data': {
              'items': [
                for (final index in [2, 1])
                  {
                    'id': 'message-$index',
                    'body': 'Short message $index',
                    'sender_user_id': 'viewer',
                    'created_at': now
                        .subtract(Duration(minutes: 2 - index))
                        .toIso8601String(),
                  },
              ],
              'hasMore': false,
            },
          }),
          200,
        );
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: AuthScope(
              controller: auth,
              child: ChatPage(
                conversation: ConversationItem(
                  id: 'conversation-$type',
                  type: type,
                  title: 'Chat',
                  unreadCount: 0,
                  memberCount: 2,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final first = tester.getRect(find.text('Short message 1'));
        final last = tester.getRect(find.text('Short message 2'));
        final header = tester.getRect(find.byType(AppBar));
        expect(first.top - header.bottom, lessThan(64));
        expect(first.bottom, lessThan(last.top));
      }, () => client);
    });
  }

  testWidgets(
    'chat starts at the newest retained message and Return adds a line',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final auth = AuthController()
        ..token = 'test-token'
        ..user = const AuthUser(
          id: 'viewer',
          nickname: 'Viewer',
          email: 'viewer@example.com',
        );
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/read')) {
          return http.Response('{"data":{}}', 200);
        }
        expect(request.method, 'GET');
        expect(request.url.queryParameters.containsKey('recentDays'), isFalse);
        final olderThanWeek = DateTime.now()
            .toUtc()
            .subtract(const Duration(days: 8))
            .toIso8601String();
        return http.Response(
          jsonEncode({
            'data': {
              'items': [
                for (var i = 0; i < 50; i++)
                  {
                    'id': 'message-$i',
                    'body': 'Line $i',
                    'sender_user_id': 'viewer',
                    'created_at': olderThanWeek,
                  },
              ],
              'hasMore': false,
            },
          }),
          200,
        );
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: AuthScope(
              controller: auth,
              child: const ChatPage(
                conversation: ConversationItem(
                  id: 'conversation-1',
                  type: 'direct',
                  title: 'Chat',
                  unreadCount: 0,
                  memberCount: 2,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Line 0').hitTestable(), findsOneWidget);
        expect(find.text('Line 49').hitTestable(), findsNothing);
        final composer = find.byType(TextField);
        expect(
          tester.widget<TextField>(composer).textInputAction,
          TextInputAction.newline,
        );
        await tester.enterText(composer, 'First\nSecond');
        expect(
          tester.widget<TextField>(composer).controller?.text,
          'First\nSecond',
        );
      }, () => client);
    },
  );

  testWidgets('only messages over five lines can expand and collapse', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthController()
      ..token = 'test-token'
      ..user = const AuthUser(
        id: 'viewer',
        nickname: 'Viewer',
        email: 'viewer@example.com',
      );
    const five = 'First\nSecond\nThird\nFourth\nFifth';
    const six = '$five\nSixth';
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/read')) {
        return http.Response('{"data":{}}', 200);
      }
      return http.Response(
        jsonEncode({
          'data': {
            'items': [
              for (final (id, body) in [('short', five), ('long', six)])
                {
                  'id': id,
                  'body': body,
                  'sender_user_id': 'viewer',
                  'created_at': '2026-11-13T10:00:00Z',
                },
            ],
            'hasMore': false,
          },
        }),
        200,
      );
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: AuthScope(
            controller: auth,
            child: const ChatPage(
              conversation: ConversationItem(
                id: 'conversation-1',
                type: 'direct',
                title: 'Chat',
                unreadCount: 0,
                memberCount: 2,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(six)).maxLines, 5);
      expect(find.text('Show more'), findsOneWidget);
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(six)).maxLines, isNull);
      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(six)).maxLines, 5);
    }, () => client);
  });

  testWidgets('chat route keeps access to the authenticated session', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthController()
      ..token = 'test-token'
      ..user = const AuthUser(
        id: 'user-1',
        nickname: '测试用户',
        email: 'user@example.com',
      );
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(request.url.path, '/api/v1/conversations/conversation-1/messages');
      return http.Response(jsonEncode({'data': <Object>[]}), 200);
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        DaziApp(
          authController: auth,
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ChatPage(
                      conversation: ConversationItem(
                        id: 'conversation-1',
                        type: 'event',
                        title: '测试活动',
                        unreadCount: 0,
                        memberCount: 1,
                      ),
                    ),
                  ),
                ),
                child: const Text('打开群聊'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开群聊'));
      // The authenticated app owns long-lived realtime retry timers, so this
      // route test advances the fetch explicitly instead of waiting for every
      // timer in the app to settle.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('还没有消息，打个招呼吧'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('拍摄照片'), findsOneWidget);
      expect(find.text('从相册选择'), findsOneWidget);
      await tester.tap(find.text('从相册选择'));
      await tester.pump();
    }, () => client);
  });
}
