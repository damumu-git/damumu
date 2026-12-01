import 'dart:convert';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zaihandazi/adaptive_layout.dart';
import 'package:zaihandazi/auth.dart';
import 'package:zaihandazi/event_service.dart';
import 'package:zaihandazi/main.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('inbox unfolds without losing the open chat or its draft', (
    tester,
  ) async {
    const narrow = Size(390, 760);
    const wide = Size(756, 760);
    final view = ValueNotifier(const MediaQueryData(size: narrow));
    await tester.binding.setSurfaceSize(narrow);
    addTearDown(view.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = AuthController()
      ..token = 'fixture'
      ..user = const AuthUser(
        id: 'viewer',
        nickname: 'Viewer',
        email: 'viewer@example.test',
      );
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode({
          'data': switch (request.url.path) {
            '/api/v1/conversations' => [
              {
                'id': 'chat-1',
                'conversation_type': 'event',
                'display_title': 'First activity',
              },
              {
                'id': 'chat-2',
                'conversation_type': 'event',
                'display_title': 'Second activity',
              },
            ],
            '/api/v1/conversations/chat-1/messages' => {
              'items': [],
              'hasMore': false,
              'conversationStatus': 'active',
            },
            '/api/v1/me/notifications' => [],
            _ => {'unreadCount': 0},
          },
        }),
        200,
      ),
    );

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => ValueListenableBuilder(
            valueListenable: view,
            builder: (_, media, _) => MediaQuery(
              data: media,
              child: AdaptiveViewport(child: child!),
            ),
          ),
          home: AuthScope(
            controller: auth,
            child: const AppShell(loadRemoteEvents: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('main-nav-3')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('First activity'));
      await tester.pumpAndSettle();
      final composer = find.descendant(
        of: find.byType(ChatPage),
        matching: find.byType(TextField),
      );
      await tester.enterText(composer, 'Unsent draft');
      expect(find.text('Second activity'), findsNothing);

      await tester.binding.setSurfaceSize(wide);
      view.value = const MediaQueryData(
        size: wide,
        displayFeatures: [
          DisplayFeature(
            bounds: Rect.fromLTRB(365, 0, 391, 760),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureFlat,
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Second activity')).right, lessThan(365));
      expect(tester.getRect(composer).left, greaterThanOrEqualTo(391));
      expect(
        tester.widget<TextField>(composer).controller?.text,
        'Unsent draft',
      );

      await tester.binding.setSurfaceSize(narrow);
      view.value = const MediaQueryData(size: narrow);
      await tester.pumpAndSettle();
      expect(find.text('Second activity'), findsNothing);
      expect(
        tester.widget<TextField>(composer).controller?.text,
        'Unsent draft',
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Second activity'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, () => client);
  });

  testWidgets('hinges keep routes and dialogs in the same usable pane', (
    tester,
  ) async {
    final view = ValueNotifier(const MediaQueryData(size: Size(800, 610)));
    addTearDown(view.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(view.value.size);
    const formKey = Key('form');
    const dialogKey = Key('dialog');

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ValueListenableBuilder(
          valueListenable: view,
          builder: (context, media, _) => MediaQuery(
            data: media,
            child: AdaptiveViewport(child: child!),
          ),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                const TextField(key: formKey),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(
                      key: dialogKey,
                      content: Text('Dialog'),
                    ),
                  ),
                  child: const Text('Open dialog'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byKey(formKey), 'draft');
    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    view.value = view.value.copyWith(
      displayFeatures: const [
        DisplayFeature(
          bounds: Rect.fromLTWH(320, 0, 20, 610),
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureFlat,
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(formKey)).left, 340);
    expect(tester.getRect(find.text('Dialog')).left, greaterThan(340));
    final media = MediaQuery.of(tester.element(find.byKey(formKey)));
    expect(media.size, const Size(460, 610));
    expect(media.displayFeatures, isEmpty);

    view.value = view.value.copyWith(
      displayFeatures: const [
        DisplayFeature(
          bounds: Rect.fromLTRB(0, 330, 800, 330),
          type: DisplayFeatureType.fold,
          state: DisplayFeatureState.postureHalfOpened,
        ),
      ],
      viewInsets: const EdgeInsets.only(bottom: 300),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Dialog')).bottom, lessThanOrEqualTo(310));
    expect(
      MediaQuery.viewInsetsOf(tester.element(find.byKey(dialogKey))).bottom,
      20,
    );
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('draft'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('flat folds use the whole safe width and remap cutouts', (
    tester,
  ) async {
    const size = Size(760, 560);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const probe = Key('viewport');
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            viewPadding: EdgeInsets.only(left: 28),
            padding: EdgeInsets.only(left: 28),
            displayFeatures: [
              DisplayFeature(
                bounds: Rect.fromLTRB(380, 0, 380, 560),
                type: DisplayFeatureType.fold,
                state: DisplayFeatureState.postureFlat,
              ),
              DisplayFeature(
                bounds: Rect.fromLTWH(700, 0, 20, 14),
                type: DisplayFeatureType.cutout,
                state: DisplayFeatureState.unknown,
              ),
            ],
          ),
          child: AdaptiveViewport(
            child: ColoredBox(key: probe, color: Colors.white),
          ),
        ),
      ),
    );
    expect(
      tester.getRect(find.byKey(probe)),
      const Rect.fromLTWH(28, 0, 732, 560),
    );
    final media = MediaQuery.of(tester.element(find.byKey(probe)));
    expect(media.size, const Size(732, 560));
    expect(media.padding.left, 0);
    expect(
      media.displayFeatures
          .singleWhere((feature) => feature.type == DisplayFeatureType.cutout)
          .bounds,
      const Rect.fromLTWH(672, 0, 20, 14),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact and expanded app layouts preserve discovery filters', (
    tester,
  ) async {
    final auth = AuthController()
      ..user = const AuthUser(
        id: 'adaptive-test',
        nickname: 'Tester',
        email: 'test@example.com',
        avatarUrl: 'system:sprout',
      );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 900));
    await tester.pumpWidget(
      DaziApp(
        home: AuthScope(
          controller: auth,
          child: AppShell(
            loadRemoteEvents: false,
            eventLoader:
                ({
                  latitude,
                  longitude,
                  city,
                  district,
                  required limit,
                  cursor,
                }) async => const ActivityPage(
                  items: [
                    {'id': 'walk', 'title': 'Morning walk', 'capacity': 6},
                    {'id': 'run', 'title': 'Evening run', 'capacity': 6},
                  ],
                  nextCursor: null,
                  hasMore: false,
                ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    await tester.binding.setSurfaceSize(const Size(744, 900));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    final first = tester.getRect(
      find.widgetWithText(EventCard, 'Morning walk'),
    );
    final second = tester.getRect(
      find.widgetWithText(EventCard, 'Evening run'),
    );
    expect(first.top, second.top);
    expect(first.right, lessThan(second.left));

    tester
        .widget<NavigationRail>(find.byType(NavigationRail))
        .onDestinationSelected!(1);
    await tester.pumpAndSettle();
    final discoverField = find.descendant(
      of: find.byType(DiscoverPage),
      matching: find.byType(TextField),
    );
    await tester.enterText(discoverField, 'Morning');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Morning walk'), findsOneWidget);
    expect(find.text('Evening run'), findsNothing);

    await tester.binding.setSurfaceSize(const Size(650, 390));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(tester.widget<TextField>(discoverField).controller?.text, 'Morning');
    expect(tester.takeException(), isNull);
  }, skip: kIsWeb);
}
