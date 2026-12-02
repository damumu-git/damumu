import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zaihandazi/activity_text.dart';
import 'package:zaihandazi/auth.dart';
import 'package:zaihandazi/event_service.dart';
import 'package:zaihandazi/l10n.dart';
import 'package:zaihandazi/main.dart';

ActivityPage page(List<String> ids, {String? next}) => ActivityPage(
  items: ids
      .map(
        (id) => <String, dynamic>{
          'id': id,
          'title': id,
          'capacity': 10,
          'distance_meters': 100,
        },
      )
      .toList(),
  nextCursor: next,
  hasMore: next != null,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('home only selects an upload after its cover review is approved', () {
    EventItem item(String status) => EventItem(
      id: 1,
      emoji: '⭐',
      title: 'Activity',
      category: '',
      time: '',
      area: '',
      distance: '',
      host: '',
      hostScore: 0,
      joined: 1,
      capacity: 6,
      coverUrl: '/uploads/events/cover.webp',
      localizedContent: {'cover_review_status': status},
    );

    expect(item('approved').approvedHomeCover, '/uploads/events/cover.webp');
    expect(item('pending').approvedHomeCover, isNull);
    expect(item('rejected').approvedHomeCover, isNull);
  });

  Future<void> mount(WidgetTester tester, ActivityPageLoader loader) async {
    final auth = AuthController()
      ..user = const AuthUser(
        id: 'test-user',
        nickname: 'Tester',
        email: 'test@example.com',
        avatarUrl: 'system:sprout',
      );
    await tester.binding.setSurfaceSize(const Size(600, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      DaziApp(
        home: AuthScope(
          controller: auth,
          child: AppShell(eventLoader: loader, loadRemoteEvents: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('main-nav-1')));
    await tester.pumpAndSettle();
  }

  testWidgets('navigation adapts when the viewport is resized', (tester) async {
    final auth = AuthController()
      ..user = const AuthUser(
        id: 'test-user',
        nickname: 'Tester',
        email: 'test@example.com',
        avatarUrl: 'system:sprout',
      );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      DaziApp(
        home: AuthScope(
          controller: auth,
          child: const AppShell(loadRemoteEvents: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('main-nav-1')), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    await tester.binding.setSurfaceSize(const Size(1100, 660));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('main-nav-1')), findsNothing);
    expect(find.byType(NavigationRail), findsOneWidget);
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    rail.onDestinationSelected!(1);
    await tester.pumpAndSettle();

    await tester.binding.setSurfaceSize(const Size(600, 800));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('发现'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('web feed fits its cards to the available width', (tester) async {
    final auth = AuthController()
      ..user = const AuthUser(
        id: 'test-user',
        nickname: 'Tester',
        email: 'test@example.com',
        avatarUrl: 'system:sprout',
      );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 844));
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
                    {'id': 'walk', 'title': 'Weekend walk', 'capacity': 6},
                  ],
                  nextCursor: null,
                  hasMore: false,
                ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    int columns() =>
        (tester.widget<SliverGrid>(find.byType(SliverGrid)).gridDelegate
                as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount;
    expect(columns(), 1);

    await tester.binding.setSurfaceSize(const Size(650, 800));
    await tester.pumpAndSettle();
    expect(columns(), 2);

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    await tester.pumpAndSettle();
    expect(columns(), 4);
    expect(tester.takeException(), isNull);
  }, skip: !kIsWeb);

  testWidgets(
    'discovery displays a wide cover above the title and keeps category fallback',
    (tester) async {
      await mount(
        tester,
        ({latitude, longitude, city, district, required limit, cursor}) async =>
            const ActivityPage(
              items: [
                {
                  'id': 'activity',
                  'title': 'Art class',
                  'capacity': 10,
                  'cover_category_code': 'culture',
                  'cover_subcategory_code': 'exhibition',
                  'cover_url': 'https://example.test/uploaded.jpg',
                },
                {'id': 'activity-2', 'title': 'Outdoor meetup', 'capacity': 10},
              ],
              nextCursor: null,
              hasMore: false,
            ),
      );
      final cover = find.descendant(
        of: find.ancestor(
          of: find.text('Art class'),
          matching: find.byType(Card),
        ),
        matching: find.byType(AspectRatio),
      );
      expect(cover, findsOneWidget);
      final rect = tester.getRect(cover);
      expect(rect.width, greaterThan(240));
      expect(rect.width / rect.height, closeTo(16 / 9, .01));
      expect(
        rect.bottom,
        lessThan(tester.getTopLeft(find.text('Art class')).dy),
      );
      final images = tester.widgetList<Image>(
        find.descendant(of: cover, matching: find.byType(Image)),
      );
      expect(
        images.map((image) => image.image),
        contains(
          const AssetImage('assets/activity-covers/sub/exhibition.webp'),
        ),
      );
      final second = find.text('Outdoor meetup');
      expect(tester.getTopLeft(second).dx, greaterThan(rect.right));
      await tester.binding.setSurfaceSize(const Size(330, 1100));
      await tester.pumpAndSettle();
      final narrowCover = tester.getRect(cover);
      expect(narrowCover.width, greaterThan(280));
      expect(tester.getTopLeft(second).dy, greaterThan(narrowCover.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'discovery shows an in-progress label only for active time slots',
    (tester) async {
      final now = DateTime.now();
      await mount(
        tester,
        ({
          latitude,
          longitude,
          city,
          district,
          required limit,
          cursor,
        }) async => ActivityPage(
          items: [
            {
              'id': 'running-activity',
              'title': 'Running activity',
              'capacity': 10,
              'starts_at': now
                  .subtract(const Duration(hours: 1))
                  .toIso8601String(),
              'ends_at': now.add(const Duration(hours: 1)).toIso8601String(),
            },
            {
              'id': 'upcoming-activity',
              'title': 'Upcoming activity',
              'capacity': 10,
              'starts_at': now.add(const Duration(hours: 2)).toIso8601String(),
              'ends_at': now.add(const Duration(hours: 3)).toIso8601String(),
            },
          ],
          nextCursor: null,
          hasMore: false,
        ),
      );
      final card = find.ancestor(
        of: find.text('Running activity'),
        matching: find.byType(Card),
      );
      expect(
        find.descendant(of: card, matching: find.text('进行中')),
        findsOneWidget,
      );
      expect(find.text('进行中'), findsOneWidget);
    },
  );

  testWidgets('activity detail reuses the category cover and home icons', (
    tester,
  ) async {
    await mount(
      tester,
      ({latitude, longitude, city, district, required limit, cursor}) async =>
          const ActivityPage(
            items: [
              {
                'id': 'activity-detail-cover',
                'title': 'Art class detail',
                'capacity': 10,
                'cover_category_code': 'culture',
                'cover_subcategory_code': 'exhibition',
                'cover_url': 'https://example.test/uploaded.jpg',
              },
            ],
            nextCursor: null,
            hasMore: false,
          ),
    );

    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(find.byIcon(Icons.cottage_outlined), findsNothing);

    await tester.tap(find.text('Art class detail'));
    await tester.pumpAndSettle();

    final image = tester.widget<Image>(
      find.descendant(
        of: find.byType(FlexibleSpaceBar),
        matching: find.byType(Image),
      ),
    );
    expect(
      image.image,
      const AssetImage('assets/activity-covers/sub/exhibition.webp'),
    );
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(find.byIcon(Icons.cottage_rounded), findsNothing);
  });

  testWidgets('own activity card follows the latest signed-in avatar', (
    tester,
  ) async {
    final auth = AuthController()
      ..user = const AuthUser(
        id: 'current-user',
        nickname: 'Current user',
        email: 'current@example.com',
        avatarImageUrl: '/uploads/avatars/current-user/latest.jpg',
      );
    final event = EventItem(
      id: 1,
      apiId: 'activity-id',
      emoji: '🎉',
      title: 'Activity',
      category: 'Social',
      time: 'Today',
      area: 'Seoul',
      distance: '1 km',
      price: 'Free',
      joined: 1,
      capacity: 4,
      host: 'Current user',
      hostScore: 5,
      organizerUserId: 'current-user',
      organizerAvatar: null,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AuthScope(
          controller: auth,
          child: Scaffold(
            body: EventCard(event: event, onTap: () {}),
          ),
        ),
      ),
    );

    final avatar = tester.widget<UserAvatarImage>(find.byType(UserAvatarImage));
    expect(avatar.avatarUrl, '/uploads/avatars/current-user/latest.jpg');
  });

  test(
    'expiration uses midnight in Korea and retains ended activities today',
    () {
      final now = DateTime.utc(2026, 11, 6, 4);
      expect(expiredActivity(DateTime.utc(2026, 11, 5, 14, 59), now), isTrue);
      expect(expiredActivity(DateTime.utc(2026, 11, 5, 15), now), isFalse);
      expect(
        expiredActivity(now.subtract(const Duration(hours: 1)), now),
        isFalse,
      );
    },
  );

  testWidgets('activity cards switch to the selected translation', (
    tester,
  ) async {
    await mount(
      tester,
      ({latitude, longitude, city, district, required limit, cursor}) async =>
          const ActivityPage(
            items: [
              {
                'id': 'translated-activity',
                'title': '한강 산책',
                'description': '한강으로 가요',
                'category_name': '散步',
                'category_names': {'zh': '散步', 'en': 'Walking', 'ko': '산책'},
                'translations': {
                  'zh': {'title': '汉江散步'},
                  'en': {'title': 'Han River walk'},
                },
              },
              {
                'id': 'original-activity',
                'title': '서울 공원 산책',
                'description': '함께 산책해요',
                'category_name': '산책',
                'translations': <String, dynamic>{},
              },
            ],
            nextCursor: null,
            hasMore: false,
          ),
    );
    expect(find.text('汉江散步'), findsOneWidget);
    expect(find.text('한강 산책'), findsNothing);
    expect(find.text('서울 공원 산책'), findsOneWidget);
    tester
        .widget<AppLocaleScope>(find.byType(AppLocaleScope))
        .onChanged(const Locale('en'));
    await tester.pumpAndSettle();
    expect(find.text('Han River walk'), findsOneWidget);
    expect(find.text('Walking'), findsOneWidget);
    expect(find.text('汉江散步'), findsNothing);
    expect(find.text('서울 공원 산책'), findsOneWidget);
  });

  testWidgets('Chinese home search matches Korean and English region names', (
    tester,
  ) async {
    await mount(
      tester,
      ({latitude, longitude, city, district, required limit, cursor}) async =>
          const ActivityPage(
            items: [
              {
                'id': 'mapo-activity',
                'title': '麻浦活动',
                'capacity': 10,
                'city_name': '首尔特别市',
                'city_name_ko_kr': '서울특별시',
                'city_name_en_us': 'Seoul',
                'district_name': '麻浦区',
                'district_name_ko_kr': '마포구',
                'district_name_en_us': 'Mapo-gu',
              },
              {
                'id': 'gangnam-activity',
                'title': '江南活动',
                'capacity': 10,
                'city_name': '首尔特别市',
                'city_name_ko_kr': '서울특별시',
                'city_name_en_us': 'Seoul',
                'district_name': '江南区',
                'district_name_ko_kr': '강남구',
                'district_name_en_us': 'Gangnam-gu',
              },
            ],
            nextCursor: null,
            hasMore: false,
          ),
    );
    await tester.tap(find.byKey(const Key('main-nav-0')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('home-search-field')), '마포');
    await tester.pumpAndSettle();
    expect(find.text('麻浦活动'), findsOneWidget);
    expect(find.text('江南活动'), findsNothing);

    await tester.enterText(find.byKey(const Key('home-search-field')), 'mapo');
    await tester.pumpAndSettle();
    expect(find.text('麻浦活动'), findsOneWidget);
    expect(find.text('江南活动'), findsNothing);
  });

  testWidgets(
    'append retry keeps cursor and items, deduplicates UUID, stops at end',
    (tester) async {
      final calls = <String?>[];
      var fail = true;
      await mount(tester, ({
        latitude,
        longitude,
        city,
        district,
        required limit,
        cursor,
      }) async {
        calls.add(cursor);
        if (cursor == null) return page(['first'], next: 'c1');
        if (fail) {
          fail = false;
          throw Exception('private failure');
        }
        return page(['first', 'second']);
      });
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(find.text('first'), findsOneWidget);
      expect(find.text('private failure'), findsNothing);
      await tester.tap(find.text('再试一次'));
      await tester.pumpAndSettle();
      expect(calls, [null, 'c1', 'c1']);
      expect(find.text('first'), findsOneWidget);
      expect(find.text('second'), findsOneWidget);
      expect(find.text('已加载全部活动'), findsOneWidget);
      expect(find.text('加载更多'), findsNothing);
    },
  );

  testWidgets(
    'home search dismisses the keyboard on outside tap, search action, and tab switch',
    (tester) async {
      await mount(
        tester,
        ({latitude, longitude, city, district, required limit, cursor}) async =>
            page([]),
      );
      await tester.tap(find.byKey(const Key('main-nav-0')));
      await tester.pumpAndSettle();

      final search = find.byKey(const Key('home-search-field'));
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.text('A LITTLE COMPANY'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);

      await tester.showKeyboard(search);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);

      await tester.showKeyboard(search);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.byKey(const Key('main-nav-1')));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('refresh supersedes an in-flight next page', (tester) async {
    final pending = Completer<ActivityPage>();
    final calls = <String?>[];
    await mount(tester, ({
      latitude,
      longitude,
      city,
      district,
      required limit,
      cursor,
    }) {
      calls.add(cursor);
      if (cursor != null) return pending.future;
      return Future.value(
        calls.length == 1 ? page(['old'], next: 'c1') : page(['fresh']),
      );
    });
    await tester.tap(find.text('加载更多'));
    await tester.pump();
    expect(find.text('加载更多'), findsNothing);
    final refresh = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    await refresh.onRefresh();
    await tester.pumpAndSettle();
    expect(find.text('fresh'), findsOneWidget);
    pending.complete(page(['stale']));
    await tester.pumpAndSettle();
    expect(calls, [null, 'c1', null]);
    expect(find.text('stale'), findsNothing);
    expect(find.text('old'), findsNothing);
    expect(find.text('fresh'), findsOneWidget);
  });
}
