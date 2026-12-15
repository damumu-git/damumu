import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive_layout.dart';
import 'auth.dart';
import 'app_permissions.dart';
import 'onboarding.dart';
import 'app_theme.dart';
import 'external_processing.dart';
import 'activity_interactions.dart';
import 'activity_text.dart';
import 'activity_series.dart';
import 'community_groups.dart';
import 'recurring_activities.dart';
import 'my_activity_filters.dart';
import 'app_repeat_editor.dart';
import 'member_profile.dart';
import 'member_level_guide.dart';
import 'member_level_catalog.dart';
import 'home_banner.dart';
import 'user_avatar_image.dart';
import 'category_service.dart';
import 'emoji_picture.dart';
import 'chat_image.dart';
import 'event_service.dart';
import 'direct_contact.dart';
import 'friends.dart';
import 'feedback.dart';
import 'feedback_model.dart';
import 'form_help.dart';
import 'picked_image_type.dart';
import 'chat_edge_back.dart';
import 'l10n.dart';
import 'build_failure.dart';
import 'browse_regions.dart';
import 'activity_calendar.dart';
import 'location_service.dart';
import 'event_cover_image.dart';
import 'social_service.dart';
import 'suggestion_page.dart';
import 'web_cropper_layout.dart';
import 'realtime_service.dart';
import 'push_notification_service.dart';

export 'user_avatar_image.dart' show UserAvatarImage;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerAppFontLicenses();
  await SocialService.purgeExpiredLocalMessages();
  await PushNotificationService.initializeFirebase();
  runApp(const DaziApp());
}

const _ink = AppPalette.ink;
const _green = AppPalette.accent;
const _mint = AppPalette.soft;
const _cream = AppPalette.background;
const _orange = Color(0xFFFF6B57);
_AppShellState? _activeShell;
_CreateEventPageState? _activeRouteDraft;

Future<ImageSource?> _chooseImageSource(BuildContext context) =>
    showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(sheetContext.tr('takePhoto')),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(sheetContext.tr('chooseFromGallery')),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );

Future<void> _openPrivacyPolicy(BuildContext context) async {
  final languageCode = Localizations.localeOf(context).languageCode;
  final privacyPolicyUri = Uri.https(
    'app.damumu.com',
    languageCode == 'ko' ? '/privacy-ko.html' : '/privacy.html',
  );
  try {
    final opened = await launchUrl(
      privacyPolicyUri,
      mode: LaunchMode.externalApplication,
    );
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('privacyOpenFailed'))));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('privacyOpenFailed'))));
    }
  }
}

Future<void> _goHome(BuildContext context) async {
  final draft = _activeRouteDraft;
  if (draft != null && !await draft._confirmLeave()) return;
  if (!context.mounted) return;
  if (await _activeShell?._selectHome() == false) return;
  if (!context.mounted) return;
  Navigator.of(context).popUntil((route) => route.isFirst);
}

class _HomeAction extends StatelessWidget {
  const _HomeAction();

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    tooltip: context.tr('returnHome'),
    onPressed: () => _goHome(context),
    icon: const Icon(Icons.home_rounded),
  );
}

class DaziApp extends StatefulWidget {
  const DaziApp({super.key, this.home, this.authController});
  final Widget? home;
  final AuthController? authController;

  @override
  State<DaziApp> createState() => _DaziAppState();
}

class _DaziAppState extends State<DaziApp> with WidgetsBindingObserver {
  Locale _locale = const Locale('zh');
  late final AuthController _authController;
  late final bool _ownsAuthController;
  Key? _recoveryKey;
  ErrorWidgetBuilder? _previousErrorBuilder;
  ErrorWidgetBuilder? _installedErrorBuilder;
  static const _isTestEnvironment = bool.fromEnvironment('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authController = widget.authController ?? AuthController();
    _ownsAuthController = widget.authController == null;
    if (widget.home == null) {
      unawaited(EmojiAssets.load());
      unawaited(MemberLevelCatalog.load());
    }
    if (!_isTestEnvironment) _previousErrorBuilder = ErrorWidget.builder;
    AppLocaleScope.restore().then((value) {
      if (mounted) setState(() => _locale = value);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (identical(ErrorWidget.builder, _installedErrorBuilder) &&
        _previousErrorBuilder != null) {
      ErrorWidget.builder = _previousErrorBuilder!;
    }
    if (_ownsAuthController) _authController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.home == null) {
      unawaited(EmojiAssets.load());
      unawaited(MemberLevelCatalog.load());
      if (_authController.token != null && !_authController.loading) {
        unawaited(_authController.restore(background: true));
      }
    }
  }

  Future<void> _setLocale(Locale locale) async {
    setState(() => _locale = locale);
    await (await SharedPreferences.getInstance()).setString(
      'app_locale',
      locale.languageCode,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppLocaleScope(
      locale: _locale,
      onChanged: _setLocale,
      child: AuthScope(
        controller: _authController,
        child: MaterialApp(
          key: _recoveryKey,
          debugShowCheckedModeBanner: false,
          builder: (context, child) {
            // Flutter still reports the full exception to developer diagnostics.
            // Only the widget presented to the user is replaced.
            if (!_isTestEnvironment) {
              _previousErrorBuilder ??= ErrorWidget.builder;
              _installedErrorBuilder = (_) => BuildFailure(
                title: context.tr('buildErrorTitle'),
                message: context.tr('buildErrorMessage'),
                retryLabel: context.tr('retry'),
                onRetry: () {
                  if (mounted) setState(() => _recoveryKey = UniqueKey());
                },
              );
              ErrorWidget.builder = _installedErrorBuilder!;
            }
            final app = Actions(
              actions: {
                EditableTextTapOutsideIntent:
                    CallbackAction<EditableTextTapOutsideIntent>(
                      onInvoke: (intent) {
                        intent.focusNode.unfocus();
                        return null;
                      },
                    ),
              },
              child: child!,
            );
            return AdaptiveViewport(child: MemberLevelCatalog(child: app));
          },
          onGenerateTitle: (context) => context.tr('appName'),
          locale: _locale,
          supportedLocales: const [Locale('zh'), Locale('en'), Locale('ko')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: buildAppTheme(),
          home:
              widget.home ??
              FirstRunGate(
                onReady: _authController.restore,
                builder: (_) => _authenticatedHome(),
              ),
        ),
      ),
    );
  }

  Widget _authenticatedHome() => AnimatedBuilder(
    animation: _authController,
    builder: (context, _) {
      if (_authController.loading) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (_authController.restoreFailed) {
        return SessionRecovery(controller: _authController);
      }
      return _authController.user == null ? const AuthPage() : const AppShell();
    },
  );
}

class EventItem {
  EventItem({
    required this.id,
    required this.emoji,
    required this.title,
    required this.category,
    required this.time,
    required this.area,
    required this.distance,
    required this.host,
    required this.hostScore,
    required this.joined,
    required this.capacity,
    this.apiId,
    this.organizerUserId,
    this.organizerAvatar,
    this.price = '免费',
    this.description = '',
    this.tags = const [],
    this.approval = false,
    this.isJoined = false,
    this.isOwned = false,
    this.startsAt,
    this.endsAt,
    this.beginnerFriendly = false,
    this.beginnerFriendlyVerified = false,
    this.coverUrl,
    this.categoryCoverUrl,
    this.coverCategoryCode,
    this.coverSubcategoryCode,
    this.localizedContent,
    this.priceAmount,
    this.priceMin,
    this.priceMax,
    this.minAge,
    this.maxAge,
    this.distanceMeters,
    this.organizerRiskTag,
    this.emojiUrl,
  });

  final int id;
  final String? apiId;
  final String emoji;
  final String? emojiUrl;
  final String title;
  final String category;
  final String time;
  final String area;
  final String distance;
  final String host;
  final String? organizerUserId;
  final String? organizerAvatar;
  final double hostScore;
  int joined;
  final int capacity;
  final String price;
  final String description;
  final List<String> tags;
  final bool approval;
  bool isJoined;
  final bool isOwned;
  final DateTime? startsAt;
  final DateTime? endsAt;
  bool get isPast => endsAt != null && !endsAt!.isAfter(DateTime.now());
  bool get isExpired => expiredActivity(endsAt, DateTime.now());
  bool get isInProgress => isInProgressAt(DateTime.now());
  bool isInProgressAt(DateTime now) {
    final status =
        localizedContent?['event_status'] ?? localizedContent?['status'];
    return status != 'cancelled' &&
        status != 'completed' &&
        startsAt?.isAfter(now) == false &&
        endsAt?.isAfter(now) == true;
  }

  final bool beginnerFriendly;
  final bool beginnerFriendlyVerified;
  final String? coverUrl;
  String? get approvedHomeCover =>
      localizedContent?['cover_review_status'] == 'approved' ? coverUrl : null;
  final String? categoryCoverUrl;
  final String? coverCategoryCode;
  final String? coverSubcategoryCode;
  final Map<String, dynamic>? localizedContent;
  final int? priceAmount;
  final int? priceMin;
  final int? priceMax;
  final int? minAge;
  final int? maxAge;
  final num? distanceMeters;
  final String? organizerRiskTag;
}

String _eventPriceLabel(BuildContext context, EventItem event) {
  if (event.priceAmount == null &&
      event.priceMin == null &&
      event.priceMax == null) {
    return event.price == '免费' ? activityPrice(context, 0) : event.price;
  }
  return activityPriceRange(
    context,
    exactAmount: event.priceAmount,
    minimum: event.priceMin,
    maximum: event.priceMax,
  );
}

String _eventAgeLabel(BuildContext context, EventItem event) =>
    activityAgeRange(context, event.minAge, event.maxAge);

final demoEvents = <EventItem>[
  EventItem(
    id: 1,
    emoji: '🌿',
    title: '汉江日落野餐局',
    category: '户外',
    time: '今天 18:30',
    area: '汝矣岛 · 汉江公园',
    distance: '3.2 km',
    host: '小满',
    hostScore: 4.9,
    joined: 5,
    capacity: 8,
    description: '下班后来汉江吹吹风。我们会准备野餐垫和简单零食，你带喜欢的饮料就好。第一次参加也完全欢迎！',
    tags: ['20–35岁', '简中', '轻松社交'],
  ),
  EventItem(
    id: 2,
    emoji: '☕',
    title: '延南洞韩语口语交换',
    category: '语言',
    time: '明天 14:00',
    area: '弘大入口 · 延南洞',
    distance: '6.8 km',
    host: 'Eric',
    hostScore: 4.8,
    joined: 6,
    capacity: 6,
    price: '₩5,000',
    approval: true,
    description: '中文母语与韩语母语各半，每 20 分钟换一次话题。费用包含场地饮品。',
    tags: ['中韩交流', '需审核', '咖啡'],
  ),
  EventItem(
    id: 3,
    emoji: '🥾',
    title: '周六清晨北汉山轻徒步',
    category: '运动',
    time: '周六 08:00',
    area: '北汉山 · 九基洞',
    distance: '11 km',
    host: '阿泽',
    hostScore: 5.0,
    joined: 7,
    capacity: 10,
    description: '约 3 小时新手路线，途中会休息拍照。请穿防滑鞋并自备饮用水。',
    tags: ['户外', '准时出发'],
  ),
  EventItem(
    id: 4,
    emoji: '🎲',
    title: '江南下班后桌游夜',
    category: '桌游',
    time: '周五 19:30',
    area: '江南站 11号口',
    distance: '8.1 km',
    host: 'Nana',
    hostScore: 4.7,
    joined: 3,
    capacity: 8,
    price: 'AA制',
    description: '以轻策和欢乐桌游为主，不会规则也没关系，现场会教。',
    tags: ['下班搭子', '桌游', '不饮酒'],
  ),
];

typedef ActivityPageLoader =
    Future<ActivityPage> Function({
      double? latitude,
      double? longitude,
      String? city,
      String? district,
      required int limit,
      String? cursor,
    });

String _localizedRegionName(
  Map<String, dynamic> json,
  String prefix,
  String languageCode,
) {
  final localizedKey = switch (languageCode) {
    'ko' => '${prefix}_name_ko_kr',
    'en' => '${prefix}_name_en_us',
    _ => '${prefix}_name',
  };
  final localized = json[localizedKey]?.toString().trim();
  final wrongScript =
      localized != null &&
      ((languageCode == 'zh' && RegExp(r'[가-힣]').hasMatch(localized)) ||
          (languageCode == 'en' && RegExp(r'[가-힣]').hasMatch(localized)));
  if (localized != null && localized.isNotEmpty && !wrongScript) {
    return localized;
  }
  return json['${prefix}_code']?.toString() ?? '';
}

String _activityArea(Map<String, dynamic> row, String language) {
  final province = _localizedRegionName(row, 'city', language);
  final municipality = _localizedRegionName(row, 'municipality', language);
  final district = _localizedRegionName(row, 'district', language);
  return [
    province,
    municipality,
    regionNameWithoutParent(district, municipality),
  ].where((name) => name.isNotEmpty).join(' · ');
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    this.initialEvents,
    this.loadRemoteEvents = true,
    this.eventLoader,
  });

  final List<EventItem>? initialEvents;
  final bool loadRemoteEvents;
  final ActivityPageLoader? eventLoader;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  int _unread = 0;
  List<EventItem> _events = [];
  bool _eventsLoading = true;
  bool _eventsLoadFailed = false;
  static const _pageSize = 20;
  int? _eventTotalCount;
  ActivitySort _homeSort = ActivitySort.nearby;
  String? _nextEventCursor;
  bool _eventsRefreshing = false;
  int _eventGeneration = 0;
  bool _hasMoreEvents = false;
  bool _loadingMoreEvents = false;
  bool _moreEventsFailed = false;
  final Set<String> _loadedEventIds = {};
  double? _latitude;
  double? _longitude;
  String? _cityCode;
  String? _districtCode;
  StreamSubscription<RealtimeEvent>? _realtimeSubscription;
  StreamSubscription<void>? _pushSubscription;
  Timer? _activityStatusTimer;

  Future<bool> _selectHome() async {
    if (_index == 2 && !await _createKey.currentState!._confirmLeave()) {
      return false;
    }
    if (mounted) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        if (_index == 2) _createKey = GlobalKey<_CreateEventPageState>();
        _index = 0;
      });
      await WidgetsBinding.instance.endOfFrame;
    }
    return true;
  }

  Future<void> _selectTab(int value) async {
    if (_index == 2 &&
        value != 2 &&
        !await _createKey.currentState!._confirmLeave()) {
      return;
    }
    if (mounted) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        if (_index == 2 && value != 2) {
          _createKey = GlobalKey<_CreateEventPageState>();
        }
        _index = value;
      });
      if (value == 3) {
        await _loadUnread();
      } else if (value == 4) {
        final auth = AuthScope.of(context);
        if (auth.token != null) await auth.restore(background: true);
      }
    }
  }

  ValueChanged<bool>? _inboxSpanController;
  bool _spanRequested = false;

  void _syncInboxSpan() {
    final current = _index == 3 && (ModalRoute.isCurrentOf(context) ?? true);
    if (_spanRequested == current) return;
    _spanRequested = current;
    _inboxSpanController = AdaptiveViewport.inboxSpanController(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _spanRequested == current)
        _inboxSpanController?.call(current);
    });
  }

  bool _inboxConversationOpen = false;
  final _messagesKey = GlobalKey<_MessagesPageState>();

  void _openNotifications() {
    _messagesKey.currentState?._selectSegment(2);
    _selectTab(3);
  }

  GlobalKey<_CreateEventPageState> _createKey =
      GlobalKey<_CreateEventPageState>();

  @override
  void initState() {
    super.initState();
    _activeShell = this;
    _events = List<EventItem>.of(widget.initialEvents ?? const []);
    _activityStatusTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && (_index == 0 || _index == 1)) setState(() {});
    });
    _eventsLoading = widget.loadRemoteEvents;
    if (widget.loadRemoteEvents || widget.eventLoader != null) _loadEvents();
    _realtimeSubscription = RealtimeService.instance.events.listen((_) {
      _loadUnread();
    });
    _pushSubscription = PushNotificationService.instance.events.listen((_) {
      _loadUnread();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadUnread();
      if (!mounted) return;
      final token = AuthScope.of(context).token;
      if (token == null) return;
      unawaited(RealtimeService.instance.start(token));
      unawaited(PushNotificationService.instance.start(token));
    });
  }

  Future<void> _loadUnread() async {
    final token = AuthScope.of(context).token;
    if (token == null) return;
    try {
      final summary = await SocialService.unreadSummary(token);
      if (mounted) setState(() => _unread = summary.total);
    } catch (_) {
      // Keep navigation usable when the message service is unavailable.
    }
  }

  @override
  void dispose() {
    if (_spanRequested) {
      final controller = _inboxSpanController;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => controller?.call(false),
      );
    }
    if (identical(_activeShell, this)) _activeShell = null;
    _activityStatusTimer?.cancel();
    _realtimeSubscription?.cancel();
    _pushSubscription?.cancel();
    unawaited(RealtimeService.instance.stop());
    super.dispose();
  }

  Future<void> _loadEvents() async {
    final generation = ++_eventGeneration;
    setState(() {
      _eventsRefreshing = _events.isNotEmpty;
      _eventsLoading = !_eventsRefreshing;
      _eventsLoadFailed = false;
      _loadingMoreEvents = false;
      _moreEventsFailed = false;
      _hasMoreEvents = false;
      _nextEventCursor = null;
      _loadedEventIds.clear();
    });
    await _fetchEventPage(generation, append: false);
  }

  Future<void> _loadMoreEvents() async {
    if (_eventsLoading ||
        _eventsRefreshing ||
        _loadingMoreEvents ||
        !_hasMoreEvents) {
      return;
    }
    setState(() {
      _loadingMoreEvents = true;
      _moreEventsFailed = false;
    });
    await _fetchEventPage(_eventGeneration, append: true);
  }

  Future<void> _fetchEventPage(int generation, {required bool append}) async {
    try {
      final loader = widget.eventLoader;
      final page = await (loader != null
          ? loader(
              latitude: _latitude,
              longitude: _longitude,
              city: _cityCode,
              district: _districtCode,
              limit: _pageSize,
              cursor: _nextEventCursor,
            )
          : EventService.list(
              latitude: _latitude,
              longitude: _longitude,
              city: _cityCode,
              district: _districtCode,
              limit: _pageSize,
              cursor: _nextEventCursor,
              recommended: _homeSort == ActivitySort.nearby,
              startingSoon: _homeSort == ActivitySort.soonest,
            ));
      if (!mounted || generation != _eventGeneration) return;
      final rows = page.items;
      // Convert before mutating the cursor or deduplication state so retries
      // request the same page if a response cannot be rendered.
      final items = rows.map((row) => _eventFromApi(context, row)).toList();
      setState(() {
        if (!append) {
          _events = [];
          _eventTotalCount = page.totalCount;
        }
        for (var i = 0; i < rows.length; i++) {
          if (_loadedEventIds.add(rows[i]['id'].toString())) {
            _events.add(items[i]);
          }
        }
        _nextEventCursor = page.nextCursor;
        _hasMoreEvents = page.hasMore;
        _eventsLoading = false;
        _loadingMoreEvents = false;
        _eventsRefreshing = false;
      });
    } catch (_) {
      if (!mounted || generation != _eventGeneration) return;
      setState(() {
        _eventsLoading = false;
        _loadingMoreEvents = false;
        _eventsRefreshing = false;
        if (append) {
          _moreEventsFailed = true;
        } else {
          _eventsLoadFailed = true;
        }
      });
    }
  }

  Widget _paginationFooter() => _EventPaginationFooter(
    hasMore: _hasMoreEvents,
    loading: _loadingMoreEvents || _eventsRefreshing,
    failed: _moreEventsFailed,
    onLoadMore: _loadMoreEvents,
  );

  void _openEvent(EventItem event) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EventDetailPage(
          event: event,
          onChanged: () => setState(() {}),
          onOpenMyActivities: () {
            final token = AuthScope.of(context).token;
            if (token == null) return;
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => MyActivitiesPage(token: token)),
            );
          },
        ),
      ),
    );
  }

  void _created(EventItem event) {
    setState(() {
      _events.insert(0, event);
      _index = 0;
    });
    _loadEvents();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('活动发布成功，已生成活动群聊')));
  }

  void _locationChanged(AppLocation location) {
    final changed =
        _latitude != location.latitude ||
        _longitude != location.longitude ||
        _cityCode != location.cityCode ||
        _districtCode != location.districtCode;
    if (!changed) return;
    _latitude = location.latitude;
    _longitude = location.longitude;
    _cityCode = location.cityCode;
    _districtCode = location.districtCode;
    _loadEvents();
  }

  @override
  Widget build(BuildContext context) {
    _syncInboxSpan();
    final seam = _index == 3 ? wideInboxHinge(MediaQuery.of(context)) : null;
    const compactRailWidth = 72.0;
    final pages = [
      HomePage(
        events: _events,
        totalCount: _eventTotalCount,
        sort: _homeSort,
        onSortChanged: (sort) {
          if (_homeSort == sort) return;
          setState(() => _homeSort = sort);
          if (widget.loadRemoteEvents || widget.eventLoader != null) {
            _loadEvents();
          }
        },
        onOpenNotifications: _openNotifications,
        onOpen: _openEvent,
        onLocationChanged: _locationChanged,
        loading: _eventsLoading,
        loadFailed: _eventsLoadFailed,
        onRetry: _loadEvents,
        onRefresh: _loadEvents,
        footer: widget.loadRemoteEvents || widget.eventLoader != null
            ? _paginationFooter()
            : null,
      ),
      DiscoverPage(
        events: _events,
        loadRegions: widget.loadRemoteEvents && _index == 1,
        enableFollowing: widget.loadRemoteEvents,
        regionalLoader:
            widget.eventLoader ??
            (widget.loadRemoteEvents ? EventService.list : null),
        onOpen: _openEvent,
        loading: _eventsLoading,
        loadFailed: _eventsLoadFailed,
        onRetry: _loadEvents,
        onRefresh: _loadEvents,
        footer: widget.loadRemoteEvents || widget.eventLoader != null
            ? _paginationFooter()
            : null,
      ),
      CreateEventPage(
        key: _createKey,
        onCreated: _created,
        loadRemoteData: widget.loadRemoteEvents,
      ),
      MessagesPage(
        key: _messagesKey,
        active: _index == 3,
        hingeInboxWidth: seam == null ? null : seam.left - compactRailWidth,
        hingeGap: seam?.width ?? 0,
        onUnreadChanged: _loadUnread,
        onConversationChanged: (open) =>
            setState(() => _inboxConversationOpen = open),
      ),
      const AdaptiveContent(child: ProfilePage()),
    ];
    final labels = [
      context.tr('home'),
      context.tr('discover'),
      context.tr('create'),
      context.tr('messages'),
      context.tr('profile'),
    ];
    final pageStack = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if ((_index == 0 || _index == 1) &&
            notification.depth == 0 &&
            notification is ScrollUpdateNotification &&
            (notification.scrollDelta ?? 0) > 0 &&
            notification.metrics.extentAfter < 240 &&
            !_moreEventsFailed) {
          _loadMoreEvents();
        }
        return false;
      },
      child: IndexedStack(index: _index, children: pages),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final media = MediaQuery.of(context);
        final width = constraints.maxWidth - media.padding.horizontal;
        final compactLandscape = constraints.maxHeight < 500 && width >= 600;
        final wide =
            seam != null ||
            (kIsWeb ? width >= 900 : width >= 700 || compactLandscape);
        return Scaffold(
          body: SafeArea(
            bottom: wide,
            child: Row(
              children: [
                if (wide)
                  SizedBox(
                    width: seam == null ? null : compactRailWidth,
                    child: NavigationRail(
                      minWidth: seam == null ? 104 : compactRailWidth,
                      scrollable: true,
                      leading: kIsWeb && seam == null
                          ? Padding(
                              padding: const EdgeInsets.fromLTRB(
                                12,
                                14,
                                12,
                                20,
                              ),
                              child: Text(
                                'DAMUMU',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      color: _ink,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 2,
                                    ),
                              ),
                            )
                          : null,
                      selectedIndex: _index,
                      onDestinationSelected: _selectTab,
                      labelType: seam == null
                          ? NavigationRailLabelType.all
                          : NavigationRailLabelType.none,
                      destinations: [
                        for (var i = 0; i < labels.length; i++)
                          NavigationRailDestination(
                            icon: Badge.count(
                              count: _unread,
                              isLabelVisible: i == 3 && _unread > 0,
                              child: Icon(_FloatingDock._icons[i]),
                            ),
                            label: Text(labels[i]),
                          ),
                      ],
                    ),
                  )
                else
                  const SizedBox.shrink(),
                if (wide && seam == null)
                  const VerticalDivider(width: 1)
                else
                  const SizedBox.shrink(),
                Expanded(child: pageStack),
              ],
            ),
          ),
          bottomNavigationBar:
              wide ||
                  (_index == 3 &&
                      _inboxConversationOpen &&
                      width < _wideInboxMinWidth)
              ? null
              : _FloatingDock(
                  selectedIndex: _index,
                  unread: _unread,
                  labels: labels,
                  onSelected: _selectTab,
                ),
        );
      },
    );
  }
}

class _FloatingDock extends StatelessWidget {
  const _FloatingDock({
    required this.selectedIndex,
    required this.unread,
    required this.labels,
    required this.onSelected,
  });
  final int selectedIndex;
  final int unread;
  final List<String> labels;
  final ValueChanged<int> onSelected;
  static const _icons = [
    Icons.home_outlined,
    Icons.explore_outlined,
    Icons.add,
    Icons.chat_bubble_outline,
    Icons.person_outline,
  ];
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: AppPalette.line)),
    ),
    child: SafeArea(
      top: false,
      child: SizedBox(
        height: 68,
        child: Row(
          children: List.generate(5, (index) {
            final selected = selectedIndex == index;
            final create = index == 2;
            final icon = Icon(
              _icons[index],
              size: 23,
              color: create
                  ? AppPalette.onPrimary
                  : selected
                  ? _green
                  : AppPalette.muted,
            );
            return Expanded(
              child: Semantics(
                button: true,
                selected: selected,
                label: labels[index],
                child: InkWell(
                  key: Key('main-nav-$index'),
                  onTap: () => onSelected(index),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: create ? 8 : 0,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: create
                                ? AppPalette.primary
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: index == 3 && unread > 0
                              ? Badge(label: Text('$unread'), child: icon)
                              : icon,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          labels[index],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            color: selected ? _green : AppPalette.muted,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    ),
  );
}

class PagePadding extends StatelessWidget {
  const PagePadding({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 24), child: child);
}

enum ActivitySort { nearby, soonest, newest }

int compareNewest(EventItem a, EventItem b, {int fallback = 0}) {
  final first = DateTime.tryParse('${a.localizedContent?['created_at']}');
  final second = DateTime.tryParse('${b.localizedContent?['created_at']}');
  if (first == null && second == null) return fallback;
  if (first == null) return 1;
  if (second == null) return -1;
  final order = second.compareTo(first);
  return order == 0 ? fallback : order;
}

class ActivitySortPicker extends StatelessWidget {
  const ActivitySortPicker({
    required this.value,
    required this.onChanged,
    this.allowNearby = false,
    super.key,
  });

  final ActivitySort value;
  final ValueChanged<ActivitySort> onChanged;
  final bool allowNearby;

  @override
  Widget build(BuildContext context) => PopupMenuButton<ActivitySort>(
    initialValue: value,
    onSelected: onChanged,
    itemBuilder: (context) => [
      for (final option in ActivitySort.values)
        if (allowNearby || option != ActivitySort.nearby)
          PopupMenuItem(
            value: option,
            child: Text(context.tr('activitySort_${option.name}')),
          ),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        '${context.tr('activitySort')}: ${context.tr('activitySort_${value.name}')}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({
    required this.events,
    required this.onOpen,
    required this.onRetry,
    this.footer,
    this.totalCount,
    this.sort = ActivitySort.nearby,
    this.onSortChanged,
    this.onOpenNotifications,
    this.onRefresh,
    this.onLocationChanged,
    this.loading = false,
    this.loadFailed = false,
    super.key,
  });
  final List<EventItem> events;
  final int? totalCount;
  final ActivitySort sort;
  final ValueChanged<ActivitySort>? onSortChanged;
  final VoidCallback? onOpenNotifications;
  final ValueChanged<EventItem> onOpen;
  final VoidCallback onRetry;
  final Future<void> Function()? onRefresh;
  final Widget? footer;
  final ValueChanged<AppLocation>? onLocationChanged;
  final bool loading;
  final bool loadFailed;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _bannerKey = GlobalKey<HomeBannerState>();
  bool _mine = false;
  String? _mineToken;
  String? _mineUserId;
  final _mineRows = <Map<String, dynamic>>[];
  String? _mineCursor;
  bool _mineLoading = false;
  bool _mineFailed = false;
  int _mineRequest = 0;
  final LocationService _locationService = LocationService();
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _selectedFilters = {};
  String? _locationLabel;
  bool _locating = true;
  bool _manualLocation = false;
  String? _locationLanguage;
  int _locationRequest = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = AuthScope.of(context);
    final userId = auth.user?.id;
    if (userId != _mineUserId || (auth.token == null && _mineToken != null)) {
      _mine = _mineLoading = _mineFailed = false;
      _mineRows.clear();
      _mineCursor = null;
      _mineRequest++;
    }
    _mineUserId = userId;
    _mineToken = auth.token;
    final language = Localizations.localeOf(context).languageCode;
    if (_locationLanguage == language) return;
    _locationLanguage = language;
    unawaited(_restoreLocation(++_locationRequest));
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMine({bool append = false}) async {
    final token = _mineToken;
    if (token == null || (append && (_mineLoading || _mineCursor == null))) {
      return;
    }
    final request = ++_mineRequest;
    setState(() {
      _mineLoading = true;
      _mineFailed = false;
    });
    try {
      final page = await EventService.myActivityPage(
        token,
        state: 'upcoming',
        confirmedOnly: true,
        cursor: append ? _mineCursor : null,
      );
      if (!mounted || request != _mineRequest) return;
      setState(() {
        if (!append) _mineRows.clear();
        final seen = _mineRows.map((row) => row['id']).toSet();
        _mineRows.addAll(page.items.where((row) => seen.add(row['id'])));
        _mineCursor = page.hasMore ? page.nextCursor : null;
        _mineLoading = false;
      });
    } catch (_) {
      if (!mounted || request != _mineRequest) return;
      setState(() {
        _mineFailed = true;
        _mineLoading = false;
      });
    }
  }

  List<EventItem> get _visibleEvents {
    final query = _searchController.text.trim().toLowerCase();
    final nearbyById = _mine
        ? {
            for (final event in widget.events)
              event.apiId: event.localizedContent,
          }
        : const <String?, Map<String, dynamic>?>{};
    final source = _mine
        ? _mineRows.map(
            (row) =>
                _eventFromApi(context, {...?nearbyById[row['id']], ...row}),
          )
        : widget.events;
    final events = source.where((event) {
      if (event.isExpired) return false;
      final searchable = [
        activityText(context, event.localizedContent, 'title', event.title),
        event.area,
        activityRegionSearchText(event.localizedContent),
        activityText(
          context,
          event.localizedContent,
          'category',
          event.category,
        ),
        activityText(
          context,
          event.localizedContent,
          'description',
          event.description,
        ),
        event.host,
        ...event.tags,
      ].join(' ').toLowerCase();
      if (query.isNotEmpty && !searchable.contains(query)) return false;
      if (_selectedFilters.contains('今天') && !_isToday(event)) {
        return false;
      }
      if (_selectedFilters.contains('周末') && !_isWeekend(event)) {
        return false;
      }
      return true;
    }).toList();
    final ranked = events.indexed.toList()
      ..sort((a, b) {
        if (widget.sort == ActivitySort.newest) {
          return compareNewest(a.$2, b.$2, fallback: a.$1.compareTo(b.$1));
        }
        final distance = (a.$2.distanceMeters ?? double.infinity).compareTo(
          b.$2.distanceMeters ?? double.infinity,
        );
        if (widget.sort == ActivitySort.nearby && distance != 0) {
          return distance;
        }
        final start = (a.$2.startsAt?.millisecondsSinceEpoch ?? double.infinity)
            .compareTo(
              b.$2.startsAt?.millisecondsSinceEpoch ?? double.infinity,
            );
        return start == 0 ? a.$1.compareTo(b.$1) : start;
      });
    return ranked.map((entry) => entry.$2).toList();
  }

  bool _isToday(EventItem event) {
    final startsAt = event.startsAt;
    if (startsAt == null) return event.time.startsWith('今天');
    final now = DateTime.now();
    return startsAt.year == now.year &&
        startsAt.month == now.month &&
        startsAt.day == now.day;
  }

  bool _isWeekend(EventItem event) {
    final startsAt = event.startsAt;
    if (startsAt == null) {
      return event.time.startsWith('周六') || event.time.startsWith('周日');
    }
    return startsAt.weekday == DateTime.saturday ||
        startsAt.weekday == DateTime.sunday;
  }

  void _toggleFilter(String filter) {
    setState(() {
      if (!_selectedFilters.add(filter)) _selectedFilters.remove(filter);
    });
  }

  void _clearFilters() {
    _searchController.clear();
    setState(_selectedFilters.clear);
  }

  bool _isCurrentLocationRequest(int request) =>
      mounted && request == _locationRequest;

  Future<void> _restoreLocation(int request) async {
    try {
      final saved = await _locationService.readManualRegion();
      if (!_isCurrentLocationRequest(request)) return;
      if (saved == null) {
        await _locate(request);
        return;
      }
      final regions = await RegionService.load();
      if (!_isCurrentLocationRequest(request)) return;
      final location = _manualAppLocation(saved, regions);
      if (location != null) _applyLocation(location);
    } catch (_) {
      // Keep the saved region when the catalog is temporarily unavailable.
    } finally {
      if (_isCurrentLocationRequest(request) && _locating) {
        setState(() => _locating = false);
      }
    }
  }

  AppLocation? _manualAppLocation(
    ManualRegionSelection selection,
    List<AdministrativeRegion> regions,
  ) {
    final path = administrativeRegionPath(
      regions,
      selection.cityCode,
      selection.districtCode,
    );
    if (path.isEmpty) return null;
    final language = _locationLanguage ?? 'zh';
    return AppLocation(
      label: administrativeRegionLabel(path, language),
      cityCode: path.first.code,
      districtCode: path.length > 1 ? path.last.code : null,
    );
  }

  void _applyLocation(AppLocation location) {
    setState(() {
      _locationLabel = location.label;
      _manualLocation = location.isManual;
      _locating = false;
    });
    widget.onLocationChanged?.call(location);
  }

  Future<void> _locate(int request, {bool interactive = false}) async {
    setState(() => _locating = true);
    try {
      final location = await _locationService.locate(
        languageCode: _locationLanguage ?? 'zh',
        forceRefresh: interactive,
        allowPermissionPrompt: interactive,
      );
      if (!_isCurrentLocationRequest(request)) return;
      if (interactive) await _locationService.clearManualRegion();
      if (!_isCurrentLocationRequest(request)) return;
      _applyLocation(location);
    } on LocationFailure catch (error) {
      if (mounted && request == _locationRequest && interactive) {
        final settings = error.settings;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.tr(error.message)),
            action: settings == null
                ? null
                : SnackBarAction(
                    label: context.tr('permissionOpenSettings'),
                    onPressed: () => unawaited(
                      settings == LocationSettingsTarget.app
                          ? Geolocator.openAppSettings()
                          : Geolocator.openLocationSettings(),
                    ),
                  ),
          ),
        );
      }
    } catch (_) {
      if (mounted && request == _locationRequest && interactive) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.tr('locationFailed'))));
      }
    } finally {
      if (_isCurrentLocationRequest(request) && _locating) {
        setState(() => _locating = false);
      }
    }
  }

  Future<void> _showLocationOptions() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.my_location),
              title: Text(context.tr('useAutomaticLocation')),
              onTap: () => Navigator.pop(context, 'automatic'),
            ),
            ListTile(
              leading: const Icon(Icons.map_outlined),
              title: Text(context.tr('chooseLocationManually')),
              onTap: () => Navigator.pop(context, 'manual'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'automatic') {
      if (!await AppPermissions.ensure(context, AppPermission.location) ||
          !mounted) {
        return;
      }
      await _locate(++_locationRequest, interactive: true);
    } else if (action == 'manual') {
      await _chooseManualLocation();
    }
  }

  Future<void> _chooseManualLocation() async {
    List<AdministrativeRegion> regions;
    try {
      regions = await RegionService.load();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('regionsLoadFailed'))));
      return;
    }
    if (!mounted) return;
    final saved = await _locationService.readManualRegion();
    if (!mounted) return;
    final selection = await showModalBottomSheet<ManualRegionSelection>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ManualLocationSheet(
        regions: regions,
        languageCode: _locationLanguage ?? 'zh',
        initialSelection: saved,
      ),
    );
    if (!mounted || selection == null) return;
    final location = _manualAppLocation(selection, regions);
    if (location == null) return;
    final request = ++_locationRequest;
    await _locationService.saveManualRegion(selection);
    if (!_isCurrentLocationRequest(request)) return;
    _applyLocation(location);
  }

  @override
  Widget build(BuildContext context) {
    final events = _visibleEvents;
    final token = AuthScope.of(context).token;
    final loading = _mine ? _mineLoading && _mineRows.isEmpty : widget.loading;
    final failed = _mine ? _mineFailed && _mineRows.isEmpty : widget.loadFailed;
    final title = context.tr(_mine ? 'myEvents' : 'nearbyMoments');
    final list = CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: PagePadding(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('home'),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    const _CommunityMenu(),
                    IconButton(
                      onPressed: widget.onOpenNotifications,
                      tooltip: context.tr('notifications'),
                      icon: const Icon(Icons.notifications_none_outlined),
                    ),
                  ],
                ),
                InkWell(
                  onTap: _locating ? null : _showLocationOptions,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _locating
                              ? Icons.location_searching
                              : _manualLocation
                              ? Icons.location_on_outlined
                              : Icons.my_location,
                          size: 15,
                          color: _green,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _locating
                                ? context.tr('locating')
                                : _locationLabel ??
                                      context.tr('chooseLocation'),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppPalette.muted,
                            ),
                          ),
                        ),
                        const Icon(Icons.expand_more, size: 16),
                      ],
                    ),
                  ),
                ),
                HomeBanner(
                  key: _bannerKey,
                  fallback: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: _ink,
                      borderRadius: BorderRadius.circular(AppPalette.radius),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('homeEyebrow'),
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppPalette.primary,
                            letterSpacing: 2,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          context.tr('homeHeroTitle'),
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            height: 1.4,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr('homeHeroSubtitle'),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFBDD3E2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
        PinnedHeaderSliver(
          child: Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    key: const Key('home-search-field'),
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: context.tr('homeSearchHint'),
                      prefixIcon: const Icon(Icons.search, color: _green),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: context.tr('clearSearch'),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                              },
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: const ['今天', '周末']
                        .map(
                          (filter) => FilterChipLabel(
                            filter,
                            selected: _selectedFilters.contains(filter),
                            onTap: () => _toggleFilter(filter),
                          ),
                        )
                        .toList(),
                  ),
                  if (token != null) _homeTabs(),
                  if (widget.onSortChanged case final onSortChanged?)
                    ActivitySortPicker(
                      value: widget.sort,
                      onChanged: onSortChanged,
                      allowNearby: true,
                    ),
                  const SizedBox(height: 22),
                  SectionTitle(
                    title:
                        !_mine &&
                            _searchController.text.isEmpty &&
                            _selectedFilters.isEmpty &&
                            widget.totalCount != null &&
                            !widget.loading &&
                            !widget.loadFailed
                        ? '$title · ${widget.totalCount}'
                        : title,
                    action:
                        _searchController.text.isNotEmpty ||
                            _selectedFilters.isNotEmpty
                        ? context.tr('clearFilters')
                        : null,
                    onAction: _clearFilters,
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
          sliver: loading
              ? const SliverToBoxAdapter(child: _EventListSkeleton())
              : failed
              ? SliverToBoxAdapter(
                  child: LoadFailure(
                    onRetry: _mine ? _loadMine : widget.onRetry,
                  ),
                )
              : events.isEmpty
              ? SliverToBoxAdapter(child: _EmptySearch(onClear: _clearFilters))
              : kIsWeb
              ? SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.crossAxisExtent;
                    final columns = switch (width) {
                      >= 1010 => 4,
                      >= 710 => 3,
                      >= 470 => 2,
                      _ => 1,
                    };
                    final textScale =
                        MediaQuery.textScalerOf(context).scale(16) / 16;
                    return SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 20,
                        mainAxisExtent:
                            (columns == 1 ? 190 : 170) + 186 * textScale,
                      ),
                      itemCount: events.length,
                      itemBuilder: (context, index) => _WebEventCard(
                        event: events[index],
                        onTap: () => widget.onOpen(events[index]),
                      ),
                    );
                  },
                )
              : AdaptiveCardSliver(
                  itemCount: events.length,
                  itemBuilder: (_, index) => EventCard(
                    event: events[index],
                    onTap: () => widget.onOpen(events[index]),
                  ),
                ),
        ),
        if (_mine &&
            !loading &&
            !failed &&
            (_mineCursor != null || _mineFailed))
          SliverToBoxAdapter(
            child: Center(
              child: TextButton(
                onPressed: _mineLoading
                    ? null
                    : () => _loadMine(append: _mineCursor != null),
                child: Text(
                  context.tr(_mineFailed ? 'refresh' : 'myActivityLoadMore'),
                ),
              ),
            ),
          ),
        if (!_mine &&
            !widget.loading &&
            !widget.loadFailed &&
            widget.footer != null)
          SliverToBoxAdapter(child: widget.footer!),
      ],
    );
    return widget.onRefresh == null
        ? list
        : RefreshIndicator(
            onRefresh: () async {
              await Future.wait([
                _mine ? _loadMine() : widget.onRefresh!(),
                if (_bannerKey.currentState case final banner?)
                  banner.refresh(),
              ]);
            },
            child: list,
          );
  }

  Widget _homeTabs() => Wrap(
    spacing: 8,
    children: [
      ChoiceChip(
        label: Text(context.tr('nearbyMoments')),
        selected: !_mine,
        onSelected: (_) => setState(() => _mine = false),
      ),
      ChoiceChip(
        label: Text(context.tr('myEvents')),
        selected: _mine,
        onSelected: (_) {
          if (_mine) return;
          setState(() => _mine = true);
          unawaited(_loadMine());
        },
      ),
    ],
  );
}

class _WebEventCard extends StatelessWidget {
  const _WebEventCard({required this.event, required this.onTap});

  final EventItem event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final time = event.startsAt == null
        ? context.tr('activityTimeUnknown')
        : activityTime(context, event.startsAt!);
    final cover = event.approvedHomeCover;
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: cover == null || cover.isEmpty
                  ? _ActivityCategoryCover(event: event)
                  : Image.network(
                      absoluteImageUrl(cover),
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) =>
                          _ActivityCategoryCover(event: event),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ActivityListTags(
                    data: event.localizedContent,
                    category: event.category,
                    owned: event.isOwned,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    activityText(
                      context,
                      event.localizedContent,
                      'title',
                      event.title,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    [time, if (event.area.isNotEmpty) event.area].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  if (event.isInProgress) ...[
                    const SizedBox(height: 4),
                    const _ActivityInProgressPill(),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 5,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      RankedMemberName(
                        event.host,
                        level: event.localizedContent?['organizer_level'],
                        maxLines: 1,
                        style: theme.textTheme.labelSmall,
                      ),
                      MemberLevelBadge(
                        event.localizedContent?['organizer_level'],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _eventPriceLabel(context, event),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManualLocationSheet extends StatefulWidget {
  const _ManualLocationSheet({
    required this.regions,
    required this.languageCode,
    this.initialSelection,
  });

  final List<AdministrativeRegion> regions;
  final String languageCode;
  final ManualRegionSelection? initialSelection;

  @override
  State<_ManualLocationSheet> createState() => _ManualLocationSheetState();
}

class _ManualLocationSheetState extends State<_ManualLocationSheet> {
  String? _cityCode;
  String? _districtCode;
  String? _wardCode;
  int? _choosingLevel;

  List<AdministrativeRegion> get _cities =>
      widget.regions.where((region) => region.level == 1).toList();

  List<AdministrativeRegion> get _districts => widget.regions
      .where((region) => region.level == 2 && region.parentCode == _cityCode)
      .toList();

  List<AdministrativeRegion> get _wards => widget.regions
      .where(
        (region) => region.level == 3 && region.parentCode == _districtCode,
      )
      .toList();

  @override
  void initState() {
    super.initState();
    final cities = _cities;
    final initialCity = widget.initialSelection?.cityCode;
    _cityCode = cities.any((city) => city.code == initialCity)
        ? initialCity
        : (cities.isEmpty ? null : cities.first.code);
    final path = administrativeRegionPath(
      widget.regions,
      _cityCode,
      widget.initialSelection?.districtCode,
    );
    _districtCode = path.elementAtOrNull(1)?.code;
    _wardCode = path.elementAtOrNull(2)?.code;
  }

  @override
  Widget build(BuildContext context) {
    final cities = _cities;
    final districts = _districts;
    final wards = _wards;
    String? selectedName(List<AdministrativeRegion> options, String? code) =>
        options
            .where((region) => region.code == code)
            .firstOrNull
            ?.displayName(widget.languageCode);

    Widget selector(int level, String label, String value) => OutlinedButton(
      onPressed: level == 2 && _cityCode == null
          ? null
          : () => setState(() {
              _choosingLevel = _choosingLevel == level ? null : level;
            }),
      child: Row(
        children: [
          Expanded(child: Text('$label · $value')),
          Icon(_choosingLevel == level ? Icons.expand_less : Icons.expand_more),
        ],
      ),
    );

    final level = _choosingLevel;
    final options = switch (level) {
      1 => cities,
      2 => districts,
      _ => wards,
    };
    final selectedCode = switch (level) {
      1 => _cityCode,
      2 => _districtCode,
      _ => _wardCode,
    };
    void select(String? code) => setState(() {
      if (level == 1 && code != _cityCode) {
        _cityCode = code;
        _districtCode = null;
        _wardCode = null;
      } else if (level == 2 && code != _districtCode) {
        _districtCode = code;
        _wardCode = null;
      } else if (level == 3) {
        _wardCode = code;
      }
      _choosingLevel = null;
    });
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .72,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('chooseLocationManually'),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Text(
                      context.tr('manualLocationHint'),
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 12),
                    selector(
                      1,
                      context.tr('regionProvince'),
                      selectedName(cities, _cityCode) ??
                          context.tr('chooseLocation'),
                    ),
                    const SizedBox(height: 6),
                    selector(
                      2,
                      context.tr('district'),
                      selectedName(districts, _districtCode) ??
                          context.tr('wholeCity'),
                    ),
                    if (wards.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      selector(
                        3,
                        context.tr('regionWard'),
                        selectedName(wards, _wardCode) ??
                            context.tr('wholeCity'),
                      ),
                    ],
                    if (level != null)
                      Card(
                        color: AppPalette.soft,
                        margin: const EdgeInsets.only(top: 8),
                        child: Column(
                          children: [
                            if (level != 1)
                              ListTile(
                                title: Text(context.tr('wholeCity')),
                                trailing: selectedCode == null
                                    ? const Icon(Icons.check)
                                    : null,
                                onTap: () => select(null),
                              ),
                            for (final region in options)
                              ListTile(
                                title: Text(
                                  regionNameWithoutParent(
                                    region.displayName(widget.languageCode),
                                    level == 3
                                        ? selectedName(
                                                districts,
                                                _districtCode,
                                              ) ??
                                              ''
                                        : '',
                                  ),
                                ),
                                trailing: selectedCode == region.code
                                    ? const Icon(Icons.check)
                                    : null,
                                onTap: () => select(region.code),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _cityCode == null
                    ? null
                    : () => Navigator.pop(
                        context,
                        ManualRegionSelection(
                          cityCode: _cityCode!,
                          districtCode: _wardCode ?? _districtCode,
                        ),
                      ),
                icon: const Icon(Icons.check),
                label: Text(context.tr('useSelectedLocation')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FilterChipLabel extends StatelessWidget {
  const FilterChipLabel(
    this.label, {
    this.selected = false,
    required this.onTap,
    super.key,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppPalette.primary : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? _green : AppPalette.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? _green : _ink,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}

class _EmptySearch extends StatelessWidget {
  const _EmptySearch({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 24),
    alignment: Alignment.center,
    child: Column(
      children: [
        const Icon(Icons.search_off_rounded, size: 46, color: Colors.black38),
        const SizedBox(height: 12),
        const Text(
          '没有找到符合条件的活动',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text('试试其他关键词，或者减少筛选条件'),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: onClear, child: const Text('清除全部筛选')),
      ],
    ),
  );
}

class _EventListSkeleton extends StatelessWidget {
  const _EventListSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 48),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          SizedBox(height: 14),
          Text('正在加载活动…', style: TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle({
    required this.title,
    this.action,
    this.onAction,
    super.key,
  });
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        if (action != null)
          TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

class _ActivityCategoryCover extends StatelessWidget {
  const _ActivityCategoryCover({required this.event, this.coverUrl});

  final EventItem event;
  final String? coverUrl;

  String get _majorAsset {
    final category = switch (event.coverCategoryCode) {
      'food' ||
      'sports' ||
      'culture' ||
      'outdoors' ||
      'study' ||
      'social' => event.coverCategoryCode,
      _ => 'other',
    };
    return 'assets/activity-covers/$category.webp';
  }

  @override
  Widget build(BuildContext context) {
    final url = coverUrl;
    if (url != null && url.trim().isNotEmpty) {
      return Image.network(
        absoluteImageUrl(url),
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => _categoryCover(),
      );
    }
    return _categoryCover();
  }

  Widget _categoryCover() {
    final override = event.categoryCoverUrl;
    if (override != null && override.isNotEmpty) {
      return Image.network(
        absoluteImageUrl(override),
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => _bundledCover(),
      );
    }
    return _bundledCover();
  }

  Widget _bundledCover() {
    final subcategory = event.coverSubcategoryCode;
    Widget major() =>
        Image.asset(_majorAsset, fit: BoxFit.cover, excludeFromSemantics: true);
    if (subcategory == null || !RegExp(r'^[a-z0-9_]+$').hasMatch(subcategory)) {
      return major();
    }
    return Image.asset(
      'assets/activity-covers/sub/$subcategory.webp',
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => major(),
    );
  }
}

class EventCard extends StatelessWidget {
  const EventCard({required this.event, required this.onTap, super.key});
  final EventItem event;
  final VoidCallback onTap;

  String? _organizerAvatar(BuildContext context) {
    final currentUser = AuthScope.of(context).user;
    return event.organizerUserId == currentUser?.id
        ? currentUser?.avatarImageUrl
        : event.organizerAvatar;
  }

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 145,
            child: _ActivityCategoryCover(
              event: event,
              coverUrl: event.approvedHomeCover,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ActivityListTags(
                  data: event.localizedContent,
                  category: event.category,
                  owned: event.isOwned,
                ),
                if (event.isInProgress || event.organizerRiskTag != null)
                  const SizedBox(height: 5),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    if (event.isInProgress) const _ActivityInProgressPill(),
                    if (event.organizerRiskTag != null)
                      _RiskPill(
                        text: feedbackTagLabel(
                          context,
                          event.organizerRiskTag!,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        activityText(
                          context,
                          event.localizedContent,
                          'title',
                          event.title,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          height: 1.45,
                        ),
                      ),
                    ),
                    if (event.isJoined)
                      const Icon(Icons.check_circle, color: _green, size: 19),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  event.startsAt != null
                      ? activityTime(context, event.startsAt!)
                      : event.localizedContent != null
                      ? context.tr('activityTimeUnknown')
                      : event.time,
                  style: const TextStyle(fontSize: 12, color: AppPalette.muted),
                ),
                const SizedBox(height: 4),
                Text(
                  '${event.area} · ${event.distance == '距离待计算' ? context.tr('activityDistanceUnknown') : event.distance}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppPalette.muted),
                ),
                const Divider(height: 25),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UserAvatarImage(
                          nickname: event.host,
                          avatarUrl: _organizerAvatar(context),
                          radius: 13,
                        ),
                        const SizedBox(width: 7),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 140),
                          child: RankedMemberName(
                            '${event.host} · ★ ${event.hostScore.toStringAsFixed(1)}',
                            level: event.localizedContent?['organizer_level'],
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppPalette.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (event.localizedContent?['organizer_level'] != null)
                      MemberLevelBadge(
                        event.localizedContent?['organizer_level'],
                      ),
                    Text(
                      '${event.joined}/${event.capacity}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppPalette.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Text(
                      _eventPriceLabel(context, event),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      _eventAgeLabel(context, event),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppPalette.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    required this.events,
    required this.onOpen,
    this.footer,
    this.loadRegions = false,
    this.regionalLoader,
    this.enableFollowing = false,
    this.loading = false,
    this.loadFailed = false,
    this.onRetry,
    this.onRefresh,
    super.key,
  });
  final Future<void> Function()? onRefresh;
  final Widget? footer;
  final bool loadRegions;
  final ActivityPageLoader? regionalLoader;
  final bool enableFollowing;
  final bool loading;
  final bool loadFailed;
  final VoidCallback? onRetry;
  final List<EventItem> events;
  final ValueChanged<EventItem> onOpen;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  ActivitySort _sort = ActivitySort.soonest;
  bool _following = false;
  String? _city;
  String? _district;
  String? _ward;
  String? _majorCategory;
  String? _minorCategory;
  List<ActivityCategory> _categoryCatalog = [];
  bool _catalogFailed = false;
  final _filters = <String>{};
  final _search = TextEditingController();

  List<AdministrativeRegion> _regions = [];
  List<EventItem> _regionalEvents = [];
  String? _regionalCursor;
  bool _regionalLoading = false;
  bool _regionalFailed = false;
  bool _regionalHasMore = false;
  bool _regionsLoading = false;
  int _regionalRequest = 0;

  @override
  void initState() {
    super.initState();
    _loadBrowseCatalogs();
    if (widget.loadRegions) _loadRegional();
  }

  @override
  void didUpdateWidget(covariant DiscoverPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loadRegions && !oldWidget.loadRegions) {
      _loadBrowseCatalogs();
      if (_usesRegionalFeed) _loadRegional();
    }
  }

  Future<void> _loadBrowseCatalogs() async {
    if (!widget.loadRegions ||
        _regionsLoading ||
        (_regions.isNotEmpty && _categoryCatalog.isNotEmpty))
      return;
    setState(() {
      _regionsLoading = true;
      _catalogFailed = false;
    });
    Future<void> load<T>(
      Future<T> Function() fetch,
      ValueChanged<T> save,
    ) async {
      try {
        final value = await fetch();
        if (mounted) setState(() => save(value));
      } catch (_) {
        if (mounted) setState(() => _catalogFailed = true);
      }
    }

    await Future.wait([
      if (_regions.isEmpty)
        load(RegionService.load, (regions) => _regions = regions),
      if (_categoryCatalog.isEmpty)
        load(
          CategoryService.load,
          (categories) => _categoryCatalog = categories,
        ),
    ]);
    if (mounted) setState(() => _regionsLoading = false);
  }

  String? get _categoryId => _minorCategory ?? _majorCategory;

  bool get _usesRegionalFeed =>
      widget.loadRegions ||
      _following ||
      ((_city != null || _categoryId != null) && widget.regionalLoader != null);

  Future<void> _loadRegional({bool append = false}) async {
    if (!_usesRegionalFeed || (append && _regionalLoading)) return;
    final request = ++_regionalRequest;
    setState(() {
      _regionalLoading = true;
      _regionalFailed = false;
    });
    try {
      final page = widget.loadRegions || _following || _categoryId != null
          ? await EventService.list(
              city: _city,
              district: _ward ?? _district,
              categoryId: _categoryId,
              startingSoon: _sort == ActivitySort.soonest,
              cursor: append ? _regionalCursor : null,
              followingToken: _following ? AuthScope.of(context).token : null,
            )
          : await widget.regionalLoader!(
              city: _city,
              district: _ward ?? _district,
              limit: 20,
              cursor: append ? _regionalCursor : null,
            );
      if (!mounted || request != _regionalRequest) return;
      final events = page.items
          .map((item) => _eventFromApi(context, item))
          .toList();
      setState(() {
        if (!append) _regionalEvents = [];
        final loaded = _regionalEvents.map((event) => event.apiId).toSet();
        _regionalEvents.addAll(
          events.where((event) => loaded.add(event.apiId)),
        );
        _regionalCursor = page.nextCursor;
        _regionalHasMore = page.hasMore;
      });
    } catch (_) {
      if (mounted && request == _regionalRequest) {
        setState(() => _regionalFailed = true);
      }
    } finally {
      if (mounted && request == _regionalRequest) {
        setState(() => _regionalLoading = false);
      }
    }
  }

  void _selectRegion(String? city, String? district, [String? ward]) {
    setState(() {
      _city = city;
      _district = district;
      _ward = ward;
      _resetFeed();
    });
    _loadRegional();
  }

  void _selectCategories(String? major, String? minor) {
    setState(() {
      _majorCategory = major;
      _minorCategory = minor;
      _resetFeed();
    });
    _loadRegional();
  }

  void _resetFeed() {
    _regionalRequest++;
    _regionalLoading = false;
    _regionalFailed = false;
    _regionalEvents = [];
    _regionalHasMore = false;
    _regionalCursor = null;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final saturday = DateTime(
      now.year,
      now.month,
      now.day + (now.weekday == DateTime.sunday ? -1 : 6 - now.weekday),
    );
    final monday = DateTime(saturday.year, saturday.month, saturday.day + 2);
    String title(EventItem event) =>
        activityText(context, event.localizedContent, 'title', event.title);
    bool canJoin(EventItem event) =>
        !event.isPast &&
        (event.approval || event.joined < event.capacity) &&
        !event.isOwned &&
        !event.isJoined;
    final upcoming = (_usesRegionalFeed ? _regionalEvents : widget.events)
        .where((event) => !event.isPast)
        .toList();
    String city(EventItem event) =>
        event.localizedContent?['city_code']?.toString() ??
        event.area.split(' · ').first;
    String district(EventItem event) {
      final code = event.localizedContent?['district_code']?.toString();
      if (code != null) return code;
      final parts = event.area.split(' · ');
      return parts.length > 1 ? parts.last : '';
    }

    String? municipality(EventItem event) {
      final apiCode = event.localizedContent?['municipality_code']?.toString();
      if (apiCode != null) return apiCode;
      return _regions
          .where(
            (region) => region.level == 3 && region.code == district(event),
          )
          .firstOrNull
          ?.parentCode;
    }

    final language = Localizations.localeOf(context).languageCode;
    Map<String, String> categoryOptions(int level) => {
      for (final category in _categoryCatalog)
        if (category.level == level &&
            (level == 1 || category.parentId == _majorCategory))
          category.id: category.displayName(language),
    };
    final visible =
        upcoming.where((event) {
          final start = event.startsAt?.toLocal();
          if (_city != null && city(event) != _city) return false;
          if (_district != null &&
              district(event) != _district &&
              municipality(event) != _district) {
            return false;
          }
          if (_ward != null && district(event) != _ward) return false;
          if (!_usesRegionalFeed && _categoryId != null) {
            final eventCategory = event.localizedContent?['category_id'];
            final category = _categoryCatalog
                .where((item) => item.id == eventCategory)
                .firstOrNull;
            if (eventCategory != _categoryId &&
                category?.parentId != _categoryId)
              return false;
          }
          if (_filters.contains('discoverToday') &&
              (start == null || DateUtils.dateOnly(start) != today)) {
            return false;
          }
          if (_filters.contains('discoverWeekend') &&
              (start == null ||
                  start.isBefore(saturday) ||
                  !start.isBefore(monday))) {
            return false;
          }
          if (_filters.contains('discoverFree') && event.priceAmount != 0) {
            return false;
          }
          if (_filters.contains('discoverOpen') && !canJoin(event)) {
            return false;
          }
          return '${title(event)} ${event.area} ${activityRegionSearchText(event.localizedContent)}'
              .toLowerCase()
              .contains(query);
        }).toList()..sort((a, b) {
          if (_sort == ActivitySort.newest) return compareNewest(a, b);
          final first = a.startsAt;
          final second = b.startsAt;
          if (first == null) return second == null ? 0 : 1;
          if (second == null) return -1;
          return first.compareTo(second);
        });

    final loading = _usesRegionalFeed
        ? _regionalLoading && _regionalEvents.isEmpty
        : widget.loading;
    final failed = _usesRegionalFeed
        ? _regionalFailed && _regionalEvents.isEmpty
        : widget.loadFailed;

    final controls = SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('discover'),
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
              ),
              const _CommunityMenu(),
            ],
          ),
          ActivitySortPicker(
            value: _sort,
            onChanged: (value) {
              if (_sort == value) return;
              setState(() {
                _sort = value;
                _regionalEvents = [];
                _regionalCursor = null;
                _regionalHasMore = false;
              });
              _loadRegional();
            },
          ),
          if (widget.enableFollowing &&
              AuthScope.of(context).token != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final following in [false, true])
                  ChoiceChip(
                    label: Text(
                      context.tr(
                        following ? 'memberFollowFeed' : 'memberAllActivities',
                      ),
                    ),
                    selected: _following == following,
                    onSelected: (_) {
                      if (_following == following) return;
                      setState(() => _following = following);
                      _selectRegion(_city, _district, _ward);
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: context.tr('discoverSearch'),
              prefixIcon: const Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 12),
          BrowseRegionFields(
            regions: _regions,
            value: (city: _city, district: _district, ward: _ward),
            onChanged: (value) =>
                _selectRegion(value.city, value.district, value.ward),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: CatalogSelect(
                  label: context.tr('browseMajorCategory'),
                  value: _majorCategory,
                  options: categoryOptions(1),
                  onChanged: (value) => _selectCategories(value, null),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CatalogSelect(
                  label: context.tr('browseMinorCategory'),
                  value: _minorCategory,
                  options: categoryOptions(2),
                  onChanged: (value) =>
                      _selectCategories(_majorCategory, value),
                ),
              ),
            ],
          ),
          if (_catalogFailed)
            TextButton.icon(
              onPressed: _loadBrowseCatalogs,
              icon: const Icon(Icons.refresh),
              label: Text(context.tr('reloadBrowseCatalogs')),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final filter in [
                'discoverToday',
                'discoverWeekend',
                'discoverFree',
                'discoverOpen',
              ])
                FilterChip(
                  label: Text(context.tr(filter)),
                  selected: _filters.contains(filter),
                  onSelected: (selected) => setState(() {
                    if (selected) {
                      if (filter == 'discoverToday') {
                        _filters.remove('discoverWeekend');
                      }
                      if (filter == 'discoverWeekend') {
                        _filters.remove('discoverToday');
                      }
                      _filters.add(filter);
                    } else {
                      _filters.remove(filter);
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (failed)
            LoadFailure(
              onRetry: _usesRegionalFeed
                  ? () => _loadRegional()
                  : widget.onRetry ?? () {},
            )
          else if (visible.isEmpty) ...[
            Text(
              context.tr(
                _following ? 'memberFollowFeedEmpty' : 'discoverEmpty',
              ),
            ),
            if (_following)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () async {
                    await _openMemberLibrary(context, following: true);
                    if (mounted && _following) await _loadRegional();
                  },
                  child: Text(context.tr('memberFollowing')),
                ),
              ),
            if (query.isNotEmpty ||
                _city != null ||
                _categoryId != null ||
                _filters.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () {
                    _search.clear();
                    _filters.clear();
                    _selectRegion(null, null);
                  },
                  child: Text(context.tr('discoverReset')),
                ),
              ),
          ],
        ],
      ),
    );

    return RefreshIndicator(
      onRefresh: _usesRegionalFeed
          ? () => _loadRegional()
          : widget.onRefresh ?? () async {},
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            sliver: controls,
          ),
          if (!loading && !failed && visible.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: AdaptiveCardSliver(
                itemCount: visible.length,
                itemBuilder: (context, index) {
                  final event = visible[index];
                  return _DiscoverActivityCard(
                    event: event,
                    title: title(event),
                    joinable: canJoin(event),
                    showHost: _following,
                    onTap: () => widget.onOpen(event),
                  );
                },
              ),
            ),
          if (!loading && !failed)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: _usesRegionalFeed
                    ? _regionalHasMore
                          ? _EventPaginationFooter(
                              hasMore: true,
                              loading: _regionalLoading,
                              failed: _regionalFailed,
                              onLoadMore: () => _loadRegional(append: true),
                            )
                          : null
                    : widget.footer,
              ),
            ),
        ],
      ),
    );
  }
}

class _DiscoverActivityCard extends StatelessWidget {
  const _DiscoverActivityCard({
    required this.event,
    required this.title,
    required this.joinable,
    required this.showHost,
    required this.onTap,
  });

  final EventItem event;
  final String title;
  final bool joinable;
  final bool showHost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: _ActivityCategoryCover(
                event: event,
                coverUrl: event.coverUrl,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 7),
                  _DiscoverMetaLine(
                    icon: Icons.calendar_today_outlined,
                    text: event.startsAt != null
                        ? activityTime(context, event.startsAt!)
                        : event.localizedContent != null
                        ? context.tr('activityTimeUnknown')
                        : event.time,
                    emphasized: true,
                  ),
                  if (event.area.isNotEmpty)
                    _DiscoverMetaLine(
                      icon: Icons.location_on_outlined,
                      text: event.area,
                    ),
                  if (showHost)
                    _DiscoverMetaLine(
                      icon: Icons.person_outline,
                      text: event.host,
                    ),
                  const SizedBox(height: 8),
                  ActivityListTags(
                    data: event.localizedContent,
                    category: event.category,
                    owned: event.isOwned,
                  ),
                  const SizedBox(height: 7),
                  const Divider(height: 1, color: AppPalette.line),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (event.isInProgress) const _ActivityInProgressPill(),
                      _Pill(
                        joinable
                            ? context.tr('discoverOpen')
                            : event.joined >= event.capacity
                            ? context.tr('activityFull')
                            : context.tr('joiningConfirm'),
                        green: joinable,
                      ),
                      Text(
                        _eventAgeLabel(context, event),
                        style: textTheme.bodySmall,
                      ),
                      Text(
                        _eventPriceLabel(context, event),
                        style: textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiscoverMetaLine extends StatelessWidget {
  const _DiscoverMetaLine({
    required this.icon,
    required this.text,
    this.emphasized = false,
  });

  final IconData icon;
  final String text;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Row(
      children: [
        Icon(icon, size: 15, color: emphasized ? _green : AppPalette.muted),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: emphasized ? _ink : AppPalette.muted,
              fontWeight: emphasized ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _EventPaginationFooter extends StatelessWidget {
  const _EventPaginationFooter({
    required this.hasMore,
    required this.loading,
    required this.failed,
    required this.onLoadMore,
  });
  final bool hasMore;
  final bool loading;
  final bool failed;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
    child: Column(
      children: [
        if (hasMore)
          Text(context.tr('paginationFilterHint'), textAlign: TextAlign.center),
        if (failed)
          Text(context.tr('paginationFailed'), textAlign: TextAlign.center),
        if (loading)
          const Padding(
            padding: EdgeInsets.all(12),
            child: CircularProgressIndicator(),
          )
        else if (hasMore)
          OutlinedButton(
            onPressed: onLoadMore,
            child: Text(context.tr(failed ? 'retry' : 'loadMore')),
          )
        else
          Text(context.tr('paginationEnd')),
      ],
    ),
  );
}

EventItem _eventFromApi(BuildContext context, Map<String, dynamic> json) {
  final rawId = json['id'].toString();
  final startsAt = DateTime.tryParse('${json['starts_at']}')?.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  final time = startsAt == null
      ? '时间待定'
      : '${startsAt.month}月${startsAt.day}日 ${two(startsAt.hour)}:${two(startsAt.minute)}';
  final language = Localizations.localeOf(context).languageCode;
  final distanceMeters = json['distance_meters'] as num?;
  final priceAmount = (json['price_amount'] as num?)?.toInt();
  final priceMin = (json['price_min'] as num?)?.toInt();
  final priceMax = (json['price_max'] as num?)?.toInt();
  final minAge = (json['min_age'] as num?)?.toInt();
  final maxAge = (json['max_age'] as num?)?.toInt();
  final currentUserId = AuthScope.of(context).user?.id;
  return EventItem(
    id: rawId.hashCode,
    apiId: rawId,
    emoji: '${json['category_icon'] ?? '✨'}',
    emojiUrl: json['category_icon_url'] as String?,
    coverUrl: json['cover_url'] as String?,
    categoryCoverUrl: json['category_cover_url'] as String?,
    coverCategoryCode: json['cover_category_code'] as String?,
    coverSubcategoryCode: json['cover_subcategory_code'] as String?,
    localizedContent: json,
    priceAmount: priceAmount,
    priceMin: priceMin,
    priceMax: priceMax,
    minAge: minAge,
    maxAge: maxAge,
    distanceMeters: distanceMeters,
    organizerRiskTag: json['organizer_risk_tag'] as String?,
    title: '${json['title'] ?? ''}',
    category: '${json['category_name'] ?? ''}',
    time: time,
    area: _activityArea(json, language),
    distance: distanceMeters == null
        ? '距离待计算'
        : '${(distanceMeters / 1000).toStringAsFixed(1)} km',
    host: '${json['organizer_name'] ?? '活动组织者'}',
    organizerUserId: json['organizer_user_id']?.toString(),
    organizerAvatar: json['organizer_avatar'] as String?,
    hostScore: (json['organizer_score'] as num?)?.toDouble() ?? 0,
    joined: (json['approved_count'] as num?)?.toInt() ?? 0,
    capacity: (json['capacity'] as num?)?.toInt() ?? 0,
    price: activityPriceRange(
      context,
      exactAmount: priceAmount,
      minimum: priceMin,
      maximum: priceMax,
    ),
    approval: json['approval_mode'] == 'manual',
    isOwned:
        currentUserId != null &&
        '${json['organizer_user_id']}' == currentUserId,
    description: '${json['description'] ?? ''}',
    startsAt: startsAt,
    endsAt: DateTime.tryParse('${json["ends_at"]}')?.toLocal(),
    beginnerFriendly: json['beginner_friendly'] == true,
    beginnerFriendlyVerified: json['beginner_friendly_verified'] == true,
    tags: [
      '${json['category_name'] ?? ''}',
      context.tr(
        json['approval_mode'] == 'manual' ? 'joiningConfirm' : 'joiningDirect',
      ),
    ],
  );
}

class EventDetailPage extends StatefulWidget {
  const EventDetailPage({
    required this.event,
    required this.onChanged,
    required this.onOpenMyActivities,
    super.key,
  });
  final EventItem event;
  final VoidCallback onChanged;
  final VoidCallback onOpenMyActivities;

  @override
  State<EventDetailPage> createState() => _EventDetailPageState();
}

class _EventDetailPageState extends State<EventDetailPage> {
  bool _joining = false;
  bool _confirming = false;
  bool _openingEventChat = false;
  bool _detailStarted = false;
  Map<String, dynamic>? _detail;
  List<Map<String, dynamic>> _members = const [];
  String? _membershipStatus;
  int _partySize = 1;
  FeedbackEligibilityData? _feedback;
  Map<String, dynamic>? _seriesStory;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_detailStarted && widget.event.apiId != null) {
      _detailStarted = true;
      _loadDetail();
    }
  }

  Future<void> _loadDetail() async {
    final token = AuthScope.of(context).token;
    if (token == null || widget.event.apiId == null) return;
    try {
      final detail = await EventService.detailData(token, widget.event.apiId!);
      if (!mounted) return;
      setState(() {
        _detail = detail.item;
        _members = detail.members;
        _feedback = detail.feedback;
        _membershipStatus = detail.item['viewer_membership_status']?.toString();
        _partySize = (detail.item['viewer_party_size'] as num?)?.toInt() ?? 1;
        widget.event.joined =
            (detail.item['approved_count'] as num?)?.toInt() ??
            widget.event.joined;
        widget.event.isJoined =
            _membershipStatus == 'approved' || _membershipStatus == 'attended';
      });
      if (detail.item['visibility'] == 'public' &&
          ['published', 'full', 'completed'].contains(detail.item['status'])) {
        try {
          final story =
              await ActivitySeriesService.request(
                    '/events/${widget.event.apiId}/story',
                  )
                  as SeriesRow;
          if (mounted) setState(() => _seriesStory = story);
        } catch (_) {
          // Activity details remain usable if the story service is unavailable.
        }
      }
      widget.onChanged();
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    }
  }

  Future<void> _editParticipationSettings() async {
    final detail = _detail;
    final token = AuthScope.of(context).token;
    if (detail == null || token == null || widget.event.apiId == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ParticipationSettingsPage(
          token: token,
          eventId: widget.event.apiId!,
          event: detail,
        ),
      ),
    );
    if (changed == true && mounted) await _loadDetail();
  }

  @override
  Widget build(BuildContext context) =>
      AdaptiveContent(maxWidth: 840, child: _buildPage(context));

  Widget _buildPage(BuildContext context) {
    final e = widget.event;
    int? detailInt(String key, int? fallback) =>
        _detail?.containsKey(key) == true
        ? (_detail?[key] as num?)?.toInt()
        : fallback;
    final full = e.joined >= e.capacity;
    final cancelled =
        (_detail?['status'] ?? e.localizedContent?['event_status']) ==
        'cancelled';
    final content = _detail ?? e.localizedContent;
    final organizerName = _detail?['organizer_name'] as String? ?? e.host;
    final organizerScore =
        (_detail?['organizer_score'] as num?)?.toDouble() ?? e.hostScore;
    final uploadedCover = _detail == null
        ? e.coverUrl
        : _detail?['cover_original_url'] as String? ??
              _detail?['cover_url'] as String?;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            expandedHeight: 235,
            pinned: true,
            backgroundColor: _mint,
            actions: [const _HomeAction(), const SizedBox(width: 12)],
            leading: IconButton.filledTonal(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: _ActivityCategoryCover(event: e),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      _Pill(
                        activityText(context, content, 'category', e.category),
                      ),
                      if (cancelled) _Pill(context.tr('eventCancelled')),
                      if ((_detail?['confirmed_at'] ??
                              e.localizedContent?['confirmed_at']) !=
                          null)
                        _Pill(context.tr('eventConfirmed'), green: true),
                      if (!cancelled && e.isPast)
                        _Pill(context.tr('pastActivity')),
                      if (!cancelled && e.isInProgress)
                        _Pill(context.tr('activityInProgress'), green: true),
                      if (e.isOwned) const _Pill('我发布的', green: true),
                      if (e.approval) _Pill(context.tr('joiningConfirm')),
                      if (e.isJoined && !e.isOwned)
                        const _Pill('已参加', green: true),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    activityText(
                      context,
                      content,
                      'title',
                      _detail?['title'] as String? ?? e.title,
                    ),
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                  if (cancelled)
                    EventCancellationNotice(
                      reason:
                          '${_detail?['cancellation_reason'] ?? content?['cancellation_reason'] ?? ''}',
                    ),
                  if (uploadedCover != null && uploadedCover.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: _EventUploadedCover(
                        imageUrl: uploadedCover,
                        eventId: e.apiId ?? '${e.id}',
                      ),
                    ),
                  const SizedBox(height: 24),
                  _DetailRow(
                    icon: Icons.schedule,
                    title: e.startsAt == null
                        ? e.time
                        : activityTime(context, e.startsAt!),
                    subtitle: context.tr('activityReminder'),
                  ),
                  _DetailRow(
                    icon: Icons.location_on_outlined,
                    title: e.area,
                    subtitle: context.tr('activityLocationAfterApproval'),
                  ),
                  _DetailRow(
                    icon: Icons.payments_outlined,
                    title: _detail == null
                        ? _eventPriceLabel(context, e)
                        : activityPriceRange(
                            context,
                            exactAmount: detailInt(
                              'price_amount',
                              e.priceAmount,
                            ),
                            minimum: detailInt('price_min', e.priceMin),
                            maximum: detailInt('price_max', e.priceMax),
                          ),
                    subtitle: context.tr(
                      (e.priceAmount == 0 || e.price == '免费')
                          ? 'activityNoPayment'
                          : 'activityPayAtVenue',
                    ),
                  ),
                  _DetailRow(
                    icon: Icons.groups_2_outlined,
                    title: activityAgeRange(
                      context,
                      detailInt('min_age', e.minAge),
                      detailInt('max_age', e.maxAge),
                    ),
                    subtitle: context.tr('suggestedAgeHelp'),
                  ),
                  const Divider(height: 34),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    onTap: _organizerUserId == null
                        ? null
                        : () => _openPublicProfile(
                            context,
                            _organizerUserId!,
                            eventId: e.apiId,
                          ),
                    leading: UserAvatarImage(
                      nickname: organizerName,
                      avatarUrl:
                          _detail?['organizer_avatar'] as String? ??
                          e.organizerAvatar,
                      radius: 25,
                    ),
                    title: RankedMemberName(
                      organizerName,
                      level:
                          _detail?['organizer_level'] ??
                          e.localizedContent?['organizer_level'],
                      prefix: '组织者 · ',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        MemberLevelBadge(
                          _detail?['organizer_level'] ??
                              e.localizedContent?['organizer_level'],
                        ),
                        if (organizerScore > 0)
                          Text('${context.tr('trust')} $organizerScore'),
                      ],
                    ),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                  if (_detail?['visibility'] == 'public' &&
                      ['published', 'full'].contains(_detail?['status']) &&
                      !e.isOwned &&
                      !e.isPast &&
                      e.apiId != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.chat_bubble_outline),
                        label: Text(context.tr('contactInquiry')),
                        onPressed: () {
                          final token = AuthScope.of(context).token;
                          if (token != null) {
                            composeContact(context, token, 'inquiry', e.apiId!);
                          }
                        },
                      ),
                    ),
                  if (e.isOwned &&
                      ['published', 'full'].contains(_detail?['status']))
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.tune),
                          label: Text(context.tr('editParticipationSettings')),
                          onPressed: _editParticipationSettings,
                        ),
                        OutlinedButton.icon(
                          icon: Icon(
                            _detail?['confirmed_at'] == null
                                ? Icons.verified_outlined
                                : Icons.undo,
                          ),
                          label: Text(
                            context.tr(
                              _detail?['confirmed_at'] == null
                                  ? 'markEventConfirmed'
                                  : 'unmarkEventConfirmed',
                            ),
                          ),
                          onPressed: _confirming ? null : _toggleConfirmation,
                        ),
                      ],
                    ),
                  const SizedBox(height: 20),
                  Text(
                    context.tr('activityDescriptionHeading'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    activityText(
                      context,
                      content,
                      'description',
                      _detail?['description'] as String? ?? e.description,
                    ),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 14),
                  if (_seriesStory case final story?)
                    Wrap(
                      spacing: 8,
                      children: [
                        if (story['series_id'] != null)
                          TextButton(
                            onPressed: () => _openSeriesPage(
                              context,
                              seriesKey:
                                  (story['series_slug'] ?? story['series_id'])
                                      as String,
                            ),
                            child: Text(story['series_title'] as String),
                          ),
                        if (story['recap'] != null ||
                            (e.isOwned && story['ended'] == true))
                          TextButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ActivityRecapPage(
                                  id: e.apiId!,
                                  openEvent: _openSeriesEvent,
                                ),
                              ),
                            ),
                            child: Text(context.tr('seriesRecap')),
                          ),
                      ],
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: e.tags.map((t) => _Pill(t)).toList(),
                  ),
                  if ((_feedback?.eligible == true ||
                          (e.isPast && e.isOwned)) &&
                      e.apiId != null &&
                      !cancelled)
                    FeedbackActionGrid(
                      token: AuthScope.of(context).token ?? '',
                      eventId: e.apiId!,
                      targetType: 'activity',
                      initialEligibility:
                          _feedback ??
                          const FeedbackEligibilityData(eligible: false),
                      onPublishSimilar: e.isOwned
                          ? () => _openSimilarEvent(
                              context,
                              e.apiId!,
                              seriesId: _seriesStory?['series_id'] as String?,
                            )
                          : null,
                    ),
                  const SizedBox(height: 26),
                  Row(
                    children: [
                      const Text(
                        '参加成员',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${e.joined}/${e.capacity} 人',
                        style: const TextStyle(
                          color: _green,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_detail?['viewer_can_open_chat'] == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: FilledButton.icon(
                        key: const ValueKey('open-activity-chat'),
                        onPressed: _openingEventChat ? null : _openEventChat,
                        icon: const Icon(Icons.forum_outlined),
                        label: Text(context.tr('openActivityChat')),
                      ),
                    ),
                  if (_members.isEmpty)
                    const Text('暂无已通过的参加成员')
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _members
                          .map(
                            (member) => InkWell(
                              borderRadius: BorderRadius.circular(24),
                              onTap: () => _openPublicProfile(
                                context,
                                '${member['user_id']}',
                                eventId: e.apiId,
                              ),
                              child: UserAvatarImage(
                                nickname: '${member['nickname'] ?? '用户'}',
                                avatarUrl: member['avatar_url'] as String?,
                                radius: 20,
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  const SizedBox(height: 28),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: _mint,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.shield_outlined, color: _green),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.tr('activityGuidanceTitle'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(context.tr('activityGuidanceBody')),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomSheet: SafeArea(
        child: Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              if (_seriesStory != null) ...[
                IconButton.outlined(
                  onPressed: () => copyActivityShare(context, e.apiId!),
                  tooltip: context.tr('seriesShare'),
                  icon: const Icon(Icons.ios_share),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: FilledButton(
                  onPressed:
                      cancelled ||
                          _joining ||
                          (e.isPast && !e.isOwned) ||
                          (_membershipStatus != null &&
                              _membershipStatus != 'withdrawn' &&
                              !_canLeave) ||
                          (!e.approval && full && !e.isOwned && !_canLeave)
                      ? null
                      : e.isOwned
                      ? widget.onOpenMyActivities
                      : _canLeave
                      ? () => _leave(e)
                      : () => _join(e),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    backgroundColor: _canLeave && !e.isOwned
                        ? Colors.grey.shade700
                        : AppPalette.primary,
                    foregroundColor: _canLeave && !e.isOwned
                        ? Colors.white
                        : AppPalette.onPrimary,
                  ),
                  child: _joining
                      ? const _ButtonProgress(label: '提交中…')
                      : Text(
                          cancelled
                              ? context.tr('eventCancelled')
                              : e.isOwned
                              ? '查看我的活动'
                              : e.isPast
                              ? context.tr('pastActivity')
                              : _canLeave
                              ? '退出活动'
                              : _membershipLabel ??
                                    (e.approval
                                        ? '申请参加'
                                        : full
                                        ? '人数已满'
                                        : '立即参加'),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? get _organizerUserId =>
      _detail?['organizer_user_id']?.toString() ?? widget.event.organizerUserId;

  Future<void> _openEventChat() async {
    final token = AuthScope.of(context).token;
    final id = widget.event.apiId;
    if (token == null || id == null || _openingEventChat) return;
    setState(() => _openingEventChat = true);
    try {
      final result =
          await ActivitySeriesService.request(
                '/events/$id/conversation',
                token: token,
              )
              as SeriesRow;
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ChatPage(conversation: ConversationItem.fromJson(result)),
        ),
      );
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    } finally {
      if (mounted) setState(() => _openingEventChat = false);
    }
  }

  Future<void> _toggleConfirmation() async {
    final token = AuthScope.of(context).token;
    final id = widget.event.apiId;
    if (token == null || id == null || _confirming) return;
    setState(() => _confirming = true);
    try {
      await ActivitySeriesService.request(
        '/events/$id/confirmation',
        token: token,
        method: 'PUT',
        data: {'confirmed': _detail?['confirmed_at'] == null},
      );
      await _loadDetail();
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  bool get _canLeave =>
      _membershipStatus == 'approved' ||
      _membershipStatus == 'attended' ||
      _membershipStatus == 'waitlisted';

  String? get _membershipLabel => switch (_membershipStatus) {
    'applied' => context.tr('joiningPending'),
    'rejected' => context.tr('joiningNotAccepted'),
    'withdrawn' => null,
    'waitlisted' => '候补中',
    _ => null,
  };

  Future<void> _join(EventItem e) async {
    final eventId = e.apiId;
    if (eventId == null) {
      setState(() {
        _membershipStatus = 'approved';
        e.isJoined = true;
        e.joined++;
      });
      widget.onChanged();
      _showJoinResult('approved');
      return;
    }
    final token = AuthScope.of(context).token;
    if (token == null) {
      _showMessageError(context, '该活动暂时无法报名，请刷新后重试');
      return;
    }
    final signup = await _askSignup(approval: e.approval);
    if (signup == null || !mounted) return;
    setState(() => _joining = true);
    Map<String, dynamic> member;
    try {
      member = await EventService.join(
        token,
        eventId,
        partySize: signup.partySize,
        note: signup.note,
      );
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
      if (mounted) setState(() => _joining = false);
      return;
    }
    if (!mounted) return;
    final status = '${member['status']}';
    setState(() {
      _joining = false;
      _membershipStatus = status;
      _partySize = (member['party_size'] as num?)?.toInt() ?? signup.partySize;
      if (status == 'approved') {
        e.isJoined = true;
        e.joined += _partySize;
      }
    });
    widget.onChanged();
    _showJoinResult(status);
  }

  void _showJoinResult(String status) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: const BoxDecoration(
                color: _mint,
                shape: BoxShape.circle,
              ),
              child: Icon(
                status == 'waitlisted' ? Icons.hourglass_top : Icons.check,
                color: _green,
                size: 30,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              status == 'waitlisted'
                  ? '已加入候补'
                  : status == 'applied'
                  ? '申请已提交'
                  : '参加成功！',
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              status == 'waitlisted'
                  ? '有名额释放时会按顺序自动递补并通知你'
                  : status == 'applied'
                  ? context.tr('joiningResultHelp')
                  : '活动群聊已解锁，可在「消息」中查看',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('知道了'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<({int partySize, String note})?> _askSignup({required bool approval}) {
    var partySize = 1;
    var note = '';
    final submitLabel = context.tr(approval ? 'joiningApply' : 'joinSubmit');
    return showDialog<({int partySize, String note})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(submitLabel),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(context.tr('partySize')),
              Wrap(
                spacing: 8,
                children: [
                  for (final count in [1, 2])
                    ChoiceChip(
                      label: Text('$count'),
                      selected: partySize == count,
                      onSelected: (_) => update(() => partySize = count),
                    ),
                ],
              ),
              if (approval) ...[
                const SizedBox(height: 12),
                Text(context.tr('scheduleConflictConsent')),
                const SizedBox(height: 12),
                TextField(
                  onChanged: (value) => note = value,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: context.tr('joinNoteOptional'),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.tr('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, (
                partySize: partySize,
                note: note,
              )),
              child: Text(submitLabel),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _leave(EventItem e) async {
    final eventId = e.apiId;
    final token = AuthScope.of(context).token;
    if (eventId == null || token == null || _joining) return;
    setState(() => _joining = true);
    try {
      await EventService.leave(token, eventId);
      if (!mounted) return;
      setState(() {
        _joining = false;
        _membershipStatus = 'withdrawn';
        if (e.isJoined) e.joined = (e.joined - _partySize).clamp(0, e.capacity);
        e.isJoined = false;
      });
      widget.onChanged();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已退出活动')));
    } catch (error) {
      if (mounted) {
        setState(() => _joining = false);
        _showMessageError(context, '$error');
      }
    }
  }
}

class _EventUploadedCover extends StatelessWidget {
  const _EventUploadedCover({required this.imageUrl, required this.eventId});

  final String imageUrl;
  final String eventId;

  @override
  Widget build(BuildContext context) {
    final resolved = absoluteImageUrl(imageUrl);
    final heroTag = 'event-uploaded-cover-$eventId';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('eventCoverPhoto'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        GestureDetector(
          key: const ValueKey('event-uploaded-cover'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ChatImagePreviewPage(
                imageUrl: resolved,
                titleKey: 'eventCoverPreview',
                heroTag: heroTag,
              ),
            ),
          ),
          child: Hero(
            tag: heroTag,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: Image.network(
                  resolved,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const ColoredBox(
                    color: _mint,
                    child: Center(
                      child: Icon(Icons.broken_image_outlined, size: 44),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

void _openPublicProfile(
  BuildContext context,
  String userId, {
  String? eventId,
}) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => PublicUserProfilePage(userId: userId, eventId: eventId),
    ),
  );
}

class PublicUserProfilePage extends StatefulWidget {
  const PublicUserProfilePage({required this.userId, this.eventId, super.key});

  final String userId;
  final String? eventId;

  @override
  State<PublicUserProfilePage> createState() => _PublicUserProfilePageState();
}

class _PublicUserProfilePageState extends State<PublicUserProfilePage> {
  Future<Map<String, dynamic>>? _future;
  bool _countedLikeSubmission = false;
  String _activitySection = 'profileUpcomingActivities';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<Map<String, dynamic>> _load() => EventService.publicProfile(
    widget.userId,
    token: AuthScope.of(context).token,
    eventId: widget.eventId,
  );

  @override
  Widget build(BuildContext context) =>
      AdaptiveContent(maxWidth: 840, child: _buildPage(context));

  Widget _buildPage(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('用户信息'), actions: const [_HomeAction()]),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: FilledButton.icon(
              onPressed: () => setState(() => _future = _load()),
              icon: const Icon(Icons.refresh),
              label: const Text('重新加载'),
            ),
          );
        }
        final profile = snapshot.data!;
        final nickname = '${profile['nickname'] ?? '用户'}';
        final currentTime = DateTime.now();
        final activities = (profile['activities'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        String section(Map activity) {
          if (activity['event_status'] == 'cancelled')
            return 'profileCancelledActivities';
          final end = DateTime.tryParse('${activity['ends_at'] ?? ''}');
          return activity['event_status'] == 'completed' ||
                  (end != null && !end.isAfter(currentTime))
              ? 'profilePastActivities'
              : 'profileUpcomingActivities';
        }

        final tags = (profile['positive_tags'] as List? ?? const [])
            .whereType<Map>()
            .take(6)
            .toList();
        final avatarUrl = profile['avatar_url'] as String?;
        final auth = AuthScope.of(context);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ProfileOrbit(
                  tags: tags,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: context.tr('viewAvatar'),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(48),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AvatarPreviewPage(
                                nickname: nickname,
                                avatarUrl: avatarUrl,
                              ),
                            ),
                          ),
                          child: UserAvatarImage(
                            nickname: nickname,
                            avatarUrl: avatarUrl,
                            radius: 48,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      RankedMemberName(
                        nickname,
                        level: profile['member_level'],
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 6),
                      MemberLevelGuideButton(
                        profileLevel: (profile['member_level'] as num?)
                            ?.toInt(),
                        foreground: Colors.white,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '♥ ${context.tr('profileLikes')} ${profile['like_count'] ?? 0}',
                        style: const TextStyle(
                          color: Color(0xFFFFB9DB),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (tags.isEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          context.tr('profileNoTags'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFC8D9F5)),
                        ),
                      ],
                    ],
                  ),
                ),
                if (profile['member_level'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ProfileLevelMedal(profile['member_level']),
                  ),
                if (auth.token != null && auth.user?.id != widget.userId)
                  DirectContactActions(
                    token: auth.token!,
                    userId: widget.userId,
                    nickname: nickname,
                    onOpen: (id, name) => _openDirectChat(context, id, name),
                  ),
                MemberPublicDetails(profile: profile),
                TextButton(
                  onPressed: () =>
                      _openSeriesPage(context, ownerId: widget.userId),
                  child: Text(context.tr('seriesOrganizer')),
                ),
                if (profile['activities'] is List &&
                    (profile['activities'] as List).isNotEmpty)
                  Text(
                    context.tr('seriesHosted'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                if (activities.isNotEmpty)
                  Wrap(
                    spacing: 7,
                    children: [
                      for (final key in [
                        'profileUpcomingActivities',
                        'profilePastActivities',
                        if (auth.user?.id == widget.userId)
                          'profileCancelledActivities',
                      ])
                        ChoiceChip(
                          label: Text(context.tr(key)),
                          selected: _activitySection == key,
                          onSelected: (_) =>
                              setState(() => _activitySection = key),
                        ),
                    ],
                  ),
                if (activities.isNotEmpty &&
                    !activities.any(
                      (activity) => section(activity) == _activitySection,
                    ))
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(context.tr('profileNoActivitiesInSection')),
                  ),
                for (final activity in activities.where(
                  (activity) => section(activity) == _activitySection,
                ))
                  ListTile(
                    title: Text(activity['title'] as String),
                    subtitle: activity['category_name'] is String
                        ? Text(activity['category_name'] as String)
                        : null,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        _openSeriesEvent(context, activity['id'] as String),
                  ),
                if (widget.eventId != null &&
                    profile['feedback_eligible'] == true)
                  FeedbackActionGrid(
                    token: AuthScope.of(context).token ?? '',
                    eventId: widget.eventId!,
                    targetType: 'user',
                    targetUserId: widget.userId,
                    initialEligibility: FeedbackEligibilityData(
                      eligible: true,
                      likeTag: profile['viewer_like_tag'] as String?,
                      reportTag: profile['viewer_report_tag'] as String?,
                    ),
                    onLikeSubmitted: () {
                      if (profile['viewer_like_tag'] == null &&
                          !_countedLikeSubmission) {
                        setState(() {
                          _countedLikeSubmission = true;
                          profile['like_count'] =
                              ((profile['like_count'] as num?)?.toInt() ?? 0) +
                              1;
                        });
                      }
                    },
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _ProfileOrbit extends StatefulWidget {
  const _ProfileOrbit({required this.tags, required this.child});

  final List<Map> tags;
  final Widget child;

  @override
  State<_ProfileOrbit> createState() => _ProfileOrbitState();
}

class _ProfileOrbitState extends State<_ProfileOrbit>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animate =
        widget.tags.isNotEmpty && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_motion.isAnimating) _motion.repeat();
    if (!animate && _motion.isAnimating) _motion.stop();

    final anchors = switch (widget.tags.length) {
      1 => const [Alignment(.50, -.63)],
      2 => const [Alignment(-.52, -.62), Alignment(.52, .66)],
      _ => const [
        Alignment(-.62, -.65),
        Alignment(.66, -.49),
        Alignment(.57, .68),
        Alignment(-.67, .52),
        Alignment(.1, -.91),
        Alignment(-.1, .91),
      ],
    };
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxWidth: 480, minHeight: 338),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const RadialGradient(
          radius: .83,
          colors: [Color(0xFF405B8B), Color(0xFF232A54), Color(0xFF15182F)],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Positioned.fill(child: CustomPaint(painter: _OrbitLines())),
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 104, 30, 104),
            child: widget.child,
          ),
          for (var i = 0; i < widget.tags.length; i++)
            Positioned.fill(
              child: Align(
                alignment: anchors[i],
                child: FractionallySizedBox(
                  widthFactor: .48,
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: AnimatedBuilder(
                      animation: _motion,
                      child: _tag(context, widget.tags[i]),
                      builder: (_, child) {
                        final phase = _motion.value * 2 * math.pi + i * 1.4;
                        return Transform.translate(
                          offset: animate
                              ? Offset(3 * math.cos(phase), 5 * math.sin(phase))
                              : Offset.zero,
                          child: child,
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tag(BuildContext context, Map tag) {
    final label = feedbackTagLabel(context, '${tag['tag_code']}');
    final count = tag['count'] as num?;
    final text = count == null ? label : '$label ×${count.toInt()}';
    return ActionChip(
      label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      backgroundColor: const Color(0xD4364770),
      labelStyle: const TextStyle(
        color: Color(0xFFE1EEFF),
        fontWeight: FontWeight.w600,
      ),
      shape: const StadiumBorder(),
      side: const BorderSide(color: Color(0xFF7185AC)),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(text),
          content: Text(context.tr('profileTagSource')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                MaterialLocalizations.of(dialogContext).okButtonLabel,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrbitLines extends CustomPainter {
  const _OrbitLines();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final line = Paint()
      ..color = const Color(0x507990C4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-.24);
    for (final scale in [.64, .84, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: size.width * .85 * scale,
          height: size.height * .63 * scale,
        ),
        line,
      );
    }
    canvas.restore();
    final star = Paint()..color = const Color(0x907EC9FF);
    for (var i = 0; i < 24; i++) {
      canvas.drawCircle(
        Offset(
          size.width * ((i * 37 + 11) % 101) / 101,
          size.height * ((i * 59 + 17) % 103) / 103,
        ),
        i % 5 == 0 ? 1.6 : .7,
        star,
      );
    }
  }

  @override
  bool shouldRepaint(_OrbitLines oldDelegate) => false;
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.green = false});
  final String text;
  final bool green;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
    decoration: BoxDecoration(
      color: green ? _mint : AppPalette.soft,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: green ? _green : _ink,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _ActivityInProgressPill extends StatelessWidget {
  const _ActivityInProgressPill();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: const Color(0xFFE6F5EB),
      borderRadius: BorderRadius.circular(7),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.circle, size: 6, color: Color(0xFF206540)),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            context.tr('activityInProgress'),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: const Color(0xFF206540),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class _RiskPill extends StatelessWidget {
  const _RiskPill({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.orange.shade50,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Colors.orange.shade300),
    ),
    child: Text(
      '${context.tr('riskSignal')}: $text',
      style: TextStyle(
        color: Colors.orange.shade900,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 17),
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: _mint,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: _green),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class ParticipationSettingsPage extends StatefulWidget {
  const ParticipationSettingsPage({
    required this.token,
    required this.eventId,
    required this.event,
    super.key,
  });

  final String token;
  final String eventId;
  final Map<String, dynamic> event;

  @override
  State<ParticipationSettingsPage> createState() =>
      _ParticipationSettingsPageState();
}

class _ParticipationSettingsPageState extends State<ParticipationSettingsPage> {
  static const _ages = <int>[20, 25, 30, 35, 40, 45, 50, 55, 60];
  final _amount = TextEditingController();
  late String _cost;
  int? _minAge;
  int? _maxAge;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final exact = (widget.event['price_amount'] as num?)?.toInt();
    final minimum = (widget.event['price_min'] as num?)?.toInt();
    final maximum = (widget.event['price_max'] as num?)?.toInt();
    if (exact != null && exact <= 50000 && exact % 5000 == 0) {
      _cost = exact == 0 ? 'free' : '$exact';
    } else if (exact == null && minimum == 50000 && maximum == null) {
      _cost = 'above';
    } else {
      _cost = 'manual';
      _amount.text = formatThousands(exact ?? minimum ?? 0);
    }
    _minAge = (widget.event['min_age'] as num?)?.toInt();
    _maxAge = (widget.event['max_age'] as num?)?.toInt();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final manual = _cost == 'manual'
        ? parseFormattedAmount(_amount.text)
        : null;
    if (_cost == 'manual' && (manual == null || manual < 0)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入有效的预计人均费用')));
      return;
    }
    final minimum = switch (_cost) {
      'free' => 0,
      'above' => 50000,
      'manual' => manual!,
      _ => int.parse(_cost),
    };
    setState(() => _saving = true);
    try {
      await EventService.updateParticipationSettings(
        token: widget.token,
        eventId: widget.eventId,
        rowVersion: (widget.event['row_version'] as num).toInt(),
        priceMin: minimum,
        priceMax: _cost == 'above' ? null : minimum,
        minAge: _minAge,
        maxAge: _maxAge,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('changesSaved'))));
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessageError(context, '$error');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('editParticipationSettings'))),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          FieldLabel('预计人均费用', help: context.tr('estimatedCostHelp')),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text(context.tr('costFree')),
                selected: _cost == 'free',
                onSelected: (_) => setState(() => _cost = 'free'),
              ),
              for (var value = 5000; value <= 50000; value += 5000)
                ChoiceChip(
                  label: Text(formatThousands(value)),
                  selected: _cost == '$value',
                  onSelected: (_) => setState(() => _cost = '$value'),
                ),
              ChoiceChip(
                label: Text(context.tr('costAbove50000')),
                selected: _cost == 'above',
                onSelected: (_) => setState(() => _cost = 'above'),
              ),
              ChoiceChip(
                label: Text(context.tr('costManual')),
                selected: _cost == 'manual',
                onSelected: (_) => setState(() => _cost = 'manual'),
              ),
            ],
          ),
          if (_cost == 'manual') ...[
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: const [ThousandsInputFormatter()],
              decoration: InputDecoration(
                labelText: context.tr('manualCost'),
                prefixText: '₩ ',
              ),
            ),
          ],
          const SizedBox(height: 24),
          FieldLabel(
            context.tr('suggestedAge'),
            help: context.tr('suggestedAgeHelp'),
          ),
          Text(
            activityAgeRange(context, _minAge, _maxAge),
            style: const TextStyle(color: _green, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Text(context.tr('minimumAge')),
          const SizedBox(height: 6),
          _ageChoices(
            value: _minAge,
            enabled: (age) => _maxAge == null || age <= _maxAge!,
            onChanged: (age) => setState(() => _minAge = age),
          ),
          const SizedBox(height: 14),
          Text(context.tr('maximumAge')),
          const SizedBox(height: 6),
          _ageChoices(
            value: _maxAge,
            enabled: (age) => _minAge == null || age >= _minAge!,
            onChanged: (age) => setState(() => _maxAge = age),
          ),
          const SizedBox(height: 28),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const _ButtonProgress(label: '保存中…')
                : Text(context.tr('saveChanges')),
          ),
        ],
      ),
    ),
  );

  Widget _ageChoices({
    required int? value,
    required bool Function(int age) enabled,
    required ValueChanged<int?> onChanged,
  }) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      ChoiceChip(
        label: Text(context.tr('unlimited')),
        selected: value == null,
        onSelected: (_) => onChanged(null),
      ),
      for (final age in _ages)
        ChoiceChip(
          label: Text('$age'),
          selected: value == age,
          onSelected: enabled(age) ? (_) => onChanged(age) : null,
        ),
    ],
  );
}

class CreateEventPage extends StatefulWidget {
  const CreateEventPage({
    required this.onCreated,
    this.loadRemoteData = true,
    this.sourceEventId,
    super.key,
  });
  final String? sourceEventId;
  final ValueChanged<EventItem> onCreated;
  final bool loadRemoteData;

  @override
  State<CreateEventPage> createState() => _CreateEventPageState();
}

class _CreateEventPageState extends State<CreateEventPage> {
  bool _allowLeave = false;
  bool _selectionEdited = false;

  bool get _hasDraft =>
      _title.text.trim().isNotEmpty ||
      _description.text.trim().isNotEmpty ||
      _customSubcategory.text.trim().isNotEmpty ||
      _coverBytes != null ||
      _meetingPoint.text.trim().isNotEmpty ||
      _costChoice != 'free' ||
      _minAge != null ||
      _maxAge != null ||
      _startsAt != null ||
      _endsAt != null ||
      _step != 0 ||
      _capacity != 6 ||
      !_approval ||
      _beginnerFriendly ||
      _selectionEdited ||
      _sourceId != null;

  Future<bool> _confirmLeave() async {
    if (_allowLeave || !_hasDraft) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.tr('discardDraftTitle')),
        content: Text(dialogContext.tr('discardDraftMessage')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('discardDraft')),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      setState(() => _allowLeave = true);
      await WidgetsBinding.instance.endOfFrame;
    }
    return leave == true;
  }

  bool _loadingSource = false;
  bool _sourceFailed = false;
  bool _sourceInitialized = false;
  String? _sourceId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_sourceInitialized) {
      _sourceInitialized = true;
      if (widget.sourceEventId != null) _loadSource(widget.sourceEventId!);
    }
  }

  Future<void> _loadSource(String id) async {
    setState(() {
      _sourceId = id;
      _loadingSource = true;
      _sourceFailed = false;
    });
    try {
      final auth = AuthScope.of(context);
      final data = await EventService.detail(auth.token!, id);
      final categories = await _categoryFuture;
      final regions = await _regionFuture;
      if (!mounted) return;
      if (data['organizer_user_id'] != auth.user?.id) {
        throw const EventServiceException('');
      }
      final category = categories.where((c) => c.id == data['category_id']);
      setState(() {
        _title.text = data['title'] as String? ?? '';
        _description.text = data['description'] as String? ?? '';
        _leafCategoryId = category.isEmpty ? null : category.first.id;
        _majorCategoryId = category.isEmpty ? null : category.first.parentId;
        _customSubcategory.text = data['custom_subcategory'] as String? ?? '';
        _cityCode = regions.any((r) => r.code == data['city_code'])
            ? data['city_code'] as String
            : null;
        _districtCode = regions.any((r) => r.code == data['district_code'])
            ? data['district_code'] as String
            : null;
        _meetingPoint.text = data['place_name'] as String? ?? '';
        final exact = (data['price_amount'] as num?)?.toInt();
        final minimum = (data['price_min'] as num?)?.toInt();
        final maximum = (data['price_max'] as num?)?.toInt();
        if (exact != null &&
            exact >= 0 &&
            exact <= 50000 &&
            exact % 5000 == 0) {
          _costChoice = exact == 0 ? 'free' : '$exact';
        } else if (exact == null && minimum == 50000 && maximum == null) {
          _costChoice = 'above';
        } else {
          _costChoice = 'manual';
          _price.text = formatThousands(exact ?? minimum ?? 0);
        }
        _minAge = (data['min_age'] as num?)?.toInt();
        _maxAge = (data['max_age'] as num?)?.toInt();
        _capacity = (data['capacity'] as num).toInt();
        _approval = data['approval_mode'] == 'manual';
        _beginnerFriendly = data['beginner_friendly_claimed'] == true;
        _startsAt = null;
        _endsAt = null;
        _repeat = const AppRepeat();
        _step = 0;
      });
    } catch (_) {
      if (mounted) setState(() => _sourceFailed = true);
    } finally {
      if (mounted) setState(() => _loadingSource = false);
    }
  }

  Future<void> _chooseSource() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => MyActivitiesPage(
          token: AuthScope.of(context).token!,
          selectSource: true,
        ),
      ),
    );
    if (id != null && mounted) await _loadSource(id);
  }

  int _step = 0;
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _customSubcategory = TextEditingController();
  String _category = '户外';
  late Future<List<ActivityCategory>> _categoryFuture;
  late Future<List<AdministrativeRegion>> _regionFuture;
  String? _majorCategoryId;
  String? _leafCategoryId;
  bool _showMoreCategories = false;
  bool _otherSelected = false;
  int _capacity = 6;
  bool _approval = true;
  bool _beginnerFriendly = false;
  bool _publishing = false;
  Uint8List? _coverBytes;
  bool _coverBusy = false;
  DateTime? _startsAt;
  DateTime? _endsAt;
  AppRepeat _repeat = const AppRepeat();

  int get _recurringLimit {
    final level = AuthScope.of(context).user?.memberLevel;
    return MemberLevelCatalog.of(context)[level]?.recurring ??
        switch (level) {
          3 => 4,
          4 => 12,
          _ => 0,
        };
  }

  String? _cityCode;
  String? _districtCode;
  String _city = '';
  String _district = '';
  final _meetingPoint = TextEditingController();
  final _price = TextEditingController();
  String _costChoice = 'free';
  int? _minAge;
  int? _maxAge;
  static const _ageOptions = <int>[20, 25, 30, 35, 40, 45, 50, 55, 60];

  Future<void> _chooseCover() async {
    if (_coverBusy) return;
    setState(() => _coverBusy = true);
    try {
      final source = await _chooseImageSource(context);
      if (source == null || !mounted) return;
      if (!await AppPermissions.ensureImage(context, source) || !mounted) {
        return;
      }
      final picked = await ImagePicker().pickImage(
        requestFullMetadata: false,
        source: source,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 92,
      );
      if (picked == null || !mounted) return;
      await validatePickedImage(
        picked,
        allowHeic: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS,
      );
      if (source == ImageSource.camera) {
        // The iOS picker can return before its native dismissal completes.
        // Give the user a Flutter preview before presenting the native cropper.
        final photo = await picked.readAsBytes();
        if (!mounted) return;
        final proceed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(context.tr('eventCoverPreview')),
            content: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.45,
              ),
              child: Image.memory(photo, fit: BoxFit.contain),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(context.tr('eventCoverCancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(context.tr('eventCoverCrop')),
              ),
            ],
          ),
        );
        if (proceed != true) return;
      }
      if (!mounted) return;
      final webLayout = webCropperLayout(context);
      final cropped = await ImageCropper().cropImage(
        sourcePath: picked.path,
        aspectRatio: const CropAspectRatio(ratioX: 4, ratioY: 3),
        compressFormat: ImageCompressFormat.jpg,
        compressQuality: 90,
        maxWidth: 1600,
        maxHeight: 1200,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: context.tr('eventCoverCrop'),
            toolbarColor: _green,
            toolbarWidgetColor: Colors.white,
            lockAspectRatio: true,
          ),
          IOSUiSettings(
            title: context.tr('eventCoverCrop'),
            aspectRatioLockEnabled: true,
            resetAspectRatioEnabled: false,
          ),
          WebUiSettings(
            context: context,
            presentStyle: webLayout.presentStyle,
            viewwMode: WebViewMode.mode_1,
            guides: true,
            rotatable: true,
            size: webLayout.size,
            translations: WebTranslations(
              title: context.tr('eventCoverCrop'),
              rotateLeftTooltip: context.tr('eventCoverRotateLeft'),
              rotateRightTooltip: context.tr('eventCoverRotateRight'),
              cancelButton: context.tr('eventCoverCancel'),
              cropButton: context.tr('eventCoverConfirmCrop'),
            ),
            themeData: const WebThemeData(rotateIconColor: _green),
          ),
        ],
      );
      if (cropped == null || !mounted) return;
      final bytes = prepareEventCover(await cropped.readAsBytes());
      if (mounted) setState(() => _coverBytes = bytes);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException
                  ? context.tr(error.message)
                  : context.tr('largePhotoProcessingFailed'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _coverBusy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.sourceEventId != null) _activeRouteDraft = this;
    for (final controller in [
      _title,
      _description,
      _customSubcategory,
      _meetingPoint,
      _price,
    ]) {
      controller.addListener(_refreshLeaveGuard);
    }
    _categoryFuture = widget.loadRemoteData
        ? CategoryService.load()
        : Future.value(const []);
    _regionFuture = widget.loadRemoteData
        ? RegionService.load()
        : Future.value(const []);
  }

  void _refreshLeaveGuard() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (identical(_activeRouteDraft, this)) _activeRouteDraft = null;
    _title.dispose();
    _description.dispose();
    _customSubcategory.dispose();
    _meetingPoint.dispose();
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AdaptiveContent(maxWidth: 700, child: _buildPage(context));

  Widget _buildPage(BuildContext context) => PopScope(
    canPop: _allowLeave || !_hasDraft,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop || _allowLeave || !_hasDraft) return;
      if (!await _confirmLeave() || !context.mounted) return;
      Navigator.of(context).pop();
    },
    child: _loadingSource
        ? const Center(child: CircularProgressIndicator())
        : _sourceFailed
        ? LoadFailure(
            onRetry: () {
              _categoryFuture = CategoryService.load();
              _regionFuture = RegionService.load();
              if (_sourceId != null) {
                _loadSource(_sourceId!);
              } else {
                setState(() => _sourceFailed = false);
                _chooseSource();
              }
            },
          )
        : Column(
            children: [
              PagePadding(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '发布活动',
                        style: Theme.of(context).textTheme.headlineLarge,
                      ),
                    ),
                    Text(
                      '${_step + 1}/3',
                      style: const TextStyle(
                        color: _green,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              LinearProgressIndicator(value: (_step + 1) / 3, minHeight: 3),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: [_basic(), _schedule(), _rules()][_step],
                  ),
                ),
              ),
              SafeArea(
                child: Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  child: Row(
                    children: [
                      if (_step > 0)
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => setState(() => _step--),
                            child: const Text('上一步'),
                          ),
                        ),
                      if (_step > 0) const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          onPressed: _publishing || _coverBusy ? null : _next,
                          child: _publishing
                              ? const _ButtonProgress(label: '发布中…')
                              : Text(_step == 2 ? '确认发布' : '下一步'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
  );

  Widget _basic() => Column(
    key: const ValueKey(0),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      OutlinedButton.icon(
        onPressed: _chooseSource,
        icon: const Icon(Icons.copy_outlined),
        label: Text(context.tr('createFromPrevious')),
      ),
      const SizedBox(height: 20),
      const Text(
        '先介绍一下活动',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 24),
      const FieldLabel('活动名称'),
      TextField(
        controller: _title,
        decoration: const InputDecoration(hintText: '例如：汉江日落野餐局'),
      ),
      const SizedBox(height: 20),
      FieldLabel(
        context.tr('eventCoverLabel'),
        help: context.tr('eventCoverRule'),
      ),
      const SizedBox(height: 8),
      if (_coverBytes != null) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Image.memory(_coverBytes!, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          context
              .tr('eventCoverReady')
              .replaceFirst('{size}', '${(_coverBytes!.length / 1024).ceil()}'),
          style: TextStyle(color: Colors.grey.shade600),
        ),
        const SizedBox(height: 8),
      ],
      Wrap(
        spacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: _coverBusy ? null : _chooseCover,
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(
              context.tr(
                _coverBytes == null ? 'eventCoverChoose' : 'eventCoverReplace',
              ),
            ),
          ),
          if (_coverBytes != null)
            TextButton.icon(
              onPressed: _coverBusy
                  ? null
                  : () => setState(
                      () => _coverBytes = flipEventCover(_coverBytes!),
                    ),
              icon: const Icon(Icons.flip),
              label: Text(context.tr('flipPhoto')),
            ),
          if (_coverBytes != null)
            TextButton(
              onPressed: _coverBusy
                  ? null
                  : () => setState(() => _coverBytes = null),
              child: Text(context.tr('eventCoverRemove')),
            ),
        ],
      ),
      const SizedBox(height: 20),
      const FieldLabel('活动分类'),
      FutureBuilder<List<ActivityCategory>>(
        future: _categoryFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const _InlineLoading(label: '正在加载活动分类…');
          }
          if (snapshot.hasError) {
            return LoadFailure(
              onRetry: () => setState(() {
                _categoryFuture = CategoryService.load();
              }),
            );
          }
          final categories = snapshot.data ?? const <ActivityCategory>[];
          if (categories.isEmpty) {
            return const Text('暂时无法加载分类，请确认 API 已启动');
          }
          final majors = categories.where((item) => item.level == 1).toList();
          if (!majors.any((item) => item.id == _majorCategoryId)) {
            _majorCategoryId = majors.first.id;
          }
          final selectedMajor = majors.firstWhere(
            (item) => item.id == _majorCategoryId,
          );
          final leaves = categories
              .where((item) => item.parentId == _majorCategoryId)
              .toList();
          if (!leaves.any((item) => item.id == _leafCategoryId)) {
            _leafCategoryId = leaves.isEmpty
                ? null
                : selectedMajor.code == 'other'
                ? leaves
                      .where((item) => item.code == 'other_custom')
                      .firstOrNull
                      ?.id
                : leaves.first.id;
          }
          final selected = leaves.where((item) => item.id == _leafCategoryId);
          _otherSelected =
              selected.isNotEmpty && selected.first.requiresCustomLabel;
          if (selected.isNotEmpty) {
            _category = _otherSelected
                ? _customSubcategory.text.trim()
                : selected.first.name;
          }
          final featured = majors
              .where((item) => item.isFeatured && item.code != 'other')
              .take(6)
              .toList();
          final defaultMajors = featured.isEmpty
              ? majors.where((item) => item.code != 'other').take(6).toList()
              : featured;
          final extras = majors
              .where(
                (item) =>
                    item.code != 'other' &&
                    !defaultMajors.any((shown) => shown.id == item.id),
              )
              .toList();
          final other = majors.where((item) => item.code == 'other').toList();
          final visibleMajors = [
            ...defaultMajors,
            ...other,
            ...extras.where(
              (item) => _showMoreCategories || item.id == _majorCategoryId,
            ),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  const spacing = 8.0;
                  final columns = constraints.maxWidth >= 600 ? 4 : 2;
                  final width =
                      (constraints.maxWidth - spacing * (columns - 1)) /
                      columns;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: visibleMajors.map((major) {
                      final isSelected = major.id == _majorCategoryId;
                      return SizedBox(
                        width: width,
                        child: Semantics(
                          button: true,
                          selected: isSelected,
                          child: Material(
                            color: isSelected ? _mint : Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(
                                color: isSelected ? _green : AppPalette.line,
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: InkWell(
                              key: ValueKey('major-category-${major.id}'),
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                _customSubcategory.clear();
                                setState(() {
                                  _selectionEdited = true;
                                  _majorCategoryId = major.id;
                                  _leafCategoryId = null;
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 16,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    EmojiPicture(
                                      major.icon,
                                      url: major.iconUrl,
                                      label: major.name,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        major.name,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isSelected ? _green : _ink,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: 10),
              if (extras.isNotEmpty)
                TextButton.icon(
                  onPressed: () => setState(
                    () => _showMoreCategories = !_showMoreCategories,
                  ),
                  icon: Icon(
                    _showMoreCategories ? Icons.expand_less : Icons.expand_more,
                  ),
                  label: Text(
                    context.tr(
                      _showMoreCategories
                          ? 'showFewerCategories'
                          : 'showMoreCategories',
                    ),
                  ),
                ),
              if (selectedMajor.code != 'other')
                _CategoryDropdown(
                  key: ValueKey('leaf-category-$_majorCategoryId'),
                  label: '小分类',
                  value: _leafCategoryId,
                  items: leaves,
                  onChanged: (value) => setState(() {
                    _selectionEdited = true;
                    _leafCategoryId = value;
                    _customSubcategory.clear();
                  }),
                ),
              if (selectedMajor.code == 'other') const FieldLabel('小分类'),
              if (_otherSelected)
                TextField(
                  key: const ValueKey('custom-subcategory'),
                  controller: _customSubcategory,
                  maxLength: 15,
                  decoration: InputDecoration(
                    hintText: context.tr('customSubcategoryHint'),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 20),
      const FieldLabel('活动介绍'),
      TextField(
        controller: _description,
        maxLines: 5,
        decoration: const InputDecoration(hintText: '活动内容、适合谁，以及参加者需要准备什么…'),
      ),
    ],
  );

  Widget _schedule() => Column(
    key: const ValueKey(1),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        '时间与集合点',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      const Text('公开页面只展示区域，通过审核后再显示详细地点'),
      const SizedBox(height: 24),
      const FieldLabel('开始时间'),
      TextFormField(
        key: ValueKey('start-${_startsAt?.millisecondsSinceEpoch}'),
        initialValue: _startsAt == null ? null : _formatDateTime(_startsAt!),
        readOnly: true,
        onTap: () => _pickDateTime(isStart: true),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.calendar_today),
          hintText: _startsAt == null ? '请选择开始日期和时间' : null,
          suffixIcon: const Icon(Icons.chevron_right),
        ),
      ),
      const SizedBox(height: 18),
      const FieldLabel('结束时间'),
      TextFormField(
        key: ValueKey('end-${_endsAt?.millisecondsSinceEpoch}'),
        initialValue: _endsAt == null ? null : _formatDateTime(_endsAt!),
        readOnly: true,
        onTap: () => _pickDateTime(isStart: false),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.schedule),
          hintText: _endsAt == null ? '请选择结束日期和时间' : null,
          suffixIcon: const Icon(Icons.chevron_right),
        ),
      ),
      const SizedBox(height: 18),
      if (!kIsWeb && _startsAt != null && _endsAt != null) ...[
        AppRepeatEditor(
          value: _repeat,
          start: _startsAt!,
          end: _endsAt!,
          levelLimit: _recurringLimit,
          onChanged: (value) => setState(() => _repeat = value),
        ),
        const SizedBox(height: 18),
      ],
      FutureBuilder<List<AdministrativeRegion>>(
        future: _regionFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const _InlineLoading(label: '正在加载地区…');
          }
          if (snapshot.hasError) {
            return LoadFailure(
              onRetry: () => setState(() {
                _regionFuture = RegionService.load();
              }),
            );
          }
          final regions = snapshot.data ?? const <AdministrativeRegion>[];
          final language = Localizations.localeOf(context).languageCode;
          final cities = regions.where((region) => region.level == 1).toList();
          if (cities.isEmpty) return const Text('暂无可选择的地区');
          if (!cities.any((region) => region.code == _cityCode)) {
            _cityCode = cities.first.code;
          }
          final districts = regions
              .where(
                (region) => region.level == 2 && region.parentCode == _cityCode,
              )
              .toList();
          final path = administrativeRegionPath(
            regions,
            _cityCode,
            _districtCode,
          );
          final district = path.elementAtOrNull(1) ?? districts.firstOrNull;
          final ward = path.elementAtOrNull(2);
          final wards = regions
              .where(
                (region) =>
                    region.level == 3 && region.parentCode == district?.code,
              )
              .toList();
          _districtCode = ward?.code ?? district?.code;
          _city = path.first.displayName(language);
          _district = administrativeRegionLabel([?district, ?ward], language);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FieldLabel(context.tr('regionProvince')),
              DropdownButtonFormField<String>(
                initialValue: _cityCode,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.location_city),
                ),
                items: cities
                    .map(
                      (city) => DropdownMenuItem(
                        value: city.code,
                        child: Text(city.displayName(language)),
                      ),
                    )
                    .toList(),
                onChanged: (code) => setState(() {
                  _selectionEdited = true;
                  _cityCode = code;
                  _districtCode = null;
                }),
              ),
              const SizedBox(height: 18),
              FieldLabel(context.tr('regionMunicipality')),
              DropdownButtonFormField<String>(
                key: ValueKey(_cityCode),
                initialValue: district?.code,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.map_outlined),
                ),
                items: districts
                    .map(
                      (district) => DropdownMenuItem(
                        value: district.code,
                        child: Text(district.displayName(language)),
                      ),
                    )
                    .toList(),
                onChanged: (code) => setState(() {
                  _selectionEdited = true;
                  _districtCode = code;
                }),
              ),
              if (wards.isNotEmpty) ...[
                const SizedBox(height: 18),
                FieldLabel(context.tr('regionWard')),
                DropdownButtonFormField<String>(
                  key: ValueKey(('ward', district?.code, ward?.code)),
                  initialValue: ward?.code,
                  hint: Text(context.tr('wholeCity')),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.place_outlined),
                  ),
                  items: [
                    DropdownMenuItem(child: Text(context.tr('wholeCity'))),
                    for (final region in wards)
                      DropdownMenuItem(
                        value: region.code,
                        child: Text(
                          regionNameWithoutParent(
                            region.displayName(language),
                            district?.displayName(language) ?? '',
                          ),
                        ),
                      ),
                  ],
                  onChanged: (code) => setState(() {
                    _selectionEdited = true;
                    _districtCode = code ?? district?.code;
                  }),
                ),
              ],
            ],
          );
        },
      ),
      const SizedBox(height: 18),
      const FieldLabel('准确集合点'),
      TextField(
        controller: _meetingPoint,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.pin_drop_outlined),
          hintText: '报名通过后可见',
        ),
      ),
      const SizedBox(height: 18),
      const _InfoBox(text: '为保护隐私，未加入活动的用户只能看到大致区域。'),
    ],
  );

  Future<void> _pickDateTime({required bool isStart}) async {
    final now = DateTime.now();
    final current = isStart
        ? (_startsAt ?? now.add(const Duration(days: 1)))
        : (_endsAt ??
              _startsAt?.add(const Duration(hours: 2)) ??
              now.add(const Duration(days: 1, hours: 2)));
    final date = await showDatePicker(
      context: context,
      initialDate: current.isBefore(now) ? now : current,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    final selected = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (isStart) {
        _startsAt = selected;
        if (_endsAt == null || !_endsAt!.isAfter(selected)) {
          _endsAt = selected.add(const Duration(hours: 2));
        }
      } else {
        _endsAt = selected;
      }
    });
  }

  String _formatDateTime(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)}  ${two(value.hour)}:${two(value.minute)}';
  }

  Widget _rules() => Column(
    key: const ValueKey(2),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        '名额与参加方式',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      const Text('你可以在组织者面板审核成员并群发提醒'),
      const SizedBox(height: 25),
      FieldLabel('预计人均费用', help: context.tr('estimatedCostHelp')),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            label: Text(context.tr('costFree')),
            selected: _costChoice == 'free',
            onSelected: (_) => setState(() => _costChoice = 'free'),
          ),
          for (var amount = 5000; amount <= 50000; amount += 5000)
            ChoiceChip(
              label: Text(formatThousands(amount)),
              selected: _costChoice == '$amount',
              onSelected: (_) => setState(() => _costChoice = '$amount'),
            ),
          ChoiceChip(
            label: Text(context.tr('costAbove50000')),
            selected: _costChoice == 'above',
            onSelected: (_) => setState(() => _costChoice = 'above'),
          ),
          ChoiceChip(
            label: Text(context.tr('costManual')),
            selected: _costChoice == 'manual',
            onSelected: (_) => setState(() => _costChoice = 'manual'),
          ),
        ],
      ),
      if (_costChoice == 'manual') ...[
        const SizedBox(height: 12),
        TextField(
          controller: _price,
          keyboardType: TextInputType.number,
          inputFormatters: const [ThousandsInputFormatter()],
          decoration: InputDecoration(
            labelText: context.tr('manualCost'),
            prefixText: '₩ ',
          ),
        ),
      ],
      const SizedBox(height: 10),
      const _InfoBox(text: '平台不收取活动费用，也不提供支付或转账担保。请勿提前向陌生人转账。'),
      const SizedBox(height: 20),
      FieldLabel(
        context.tr('suggestedAge'),
        help: context.tr('suggestedAgeHelp'),
      ),
      Text(
        activityAgeRange(context, _minAge, _maxAge),
        style: const TextStyle(color: _green, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 10),
      Text(context.tr('minimumAge')),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            label: Text(context.tr('unlimited')),
            selected: _minAge == null,
            onSelected: (_) => setState(() => _minAge = null),
          ),
          for (final age in _ageOptions)
            ChoiceChip(
              label: Text('$age'),
              selected: _minAge == age,
              onSelected: _maxAge != null && age > _maxAge!
                  ? null
                  : (_) => setState(() => _minAge = age),
            ),
        ],
      ),
      const SizedBox(height: 12),
      Text(context.tr('maximumAge')),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            label: Text(context.tr('unlimited')),
            selected: _maxAge == null,
            onSelected: (_) => setState(() => _maxAge = null),
          ),
          for (final age in _ageOptions)
            ChoiceChip(
              label: Text('$age'),
              selected: _maxAge == age,
              onSelected: _minAge != null && age < _minAge!
                  ? null
                  : (_) => setState(() => _maxAge = age),
            ),
        ],
      ),
      const SizedBox(height: 20),
      const FieldLabel('人数上限'),
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              const Text(
                '最多参加人数',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              IconButton(
                onPressed: _capacity > 2
                    ? () => setState(() => _capacity--)
                    : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text(
                '$_capacity',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              IconButton(
                onPressed: () => setState(() => _capacity++),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),
      ApprovalModeSelector(
        value: _approval,
        onChanged: (value) => setState(() => _approval = value),
      ),
      const SizedBox(height: 18),
      Card(
        child: SwitchListTile.adaptive(
          value: _beginnerFriendly,
          onChanged: (value) => setState(() => _beginnerFriendly = value),
          title: Text(
            context.tr('beginnerFriendly'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FormHelpButton(
              message: context.tr('beginnerFriendlyClaimHelp'),
            ),
          ),
        ),
      ),
      const SizedBox(height: 18),
      const _InfoBox(text: '发布即代表同意社区规范。禁止商业导流、歧视、危险或违法活动。'),
    ],
  );

  Future<void> _next() async {
    if (_coverBusy || _publishing) return;
    if (_step == 0 && _title.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先填写活动名称')));
      return;
    }
    if (_step == 0 && _leafCategoryId == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择大分类和小分类')));
      return;
    }
    if (_step == 0 &&
        _otherSelected &&
        _customSubcategory.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('customSubcategoryRequired'))),
      );
      return;
    }
    if (_step == 1 && (_startsAt == null || _endsAt == null)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择活动的开始时间和结束时间')));
      return;
    }
    if (_step == 1 && !_endsAt!.isAfter(_startsAt!)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('结束时间必须晚于开始时间')));
      return;
    }
    if (_step == 1 && (_cityCode == null || _districtCode == null)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择城市和所在区域')));
      return;
    }
    if (_step >= 1 &&
        _repeat.enabled &&
        !_repeat.fits(_startsAt!, _endsAt!, _recurringLimit)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('appRepeatInvalid'))));
      return;
    }
    if (_step < 2) {
      setState(() => _step++);
      return;
    }
    final manualAmount = _costChoice == 'manual'
        ? parseFormattedAmount(_price.text)
        : null;
    if (_costChoice == 'manual' && (manualAmount == null || manualAmount < 0)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入有效的预计人均费用')));
      return;
    }
    final priceMin = switch (_costChoice) {
      'free' => 0,
      'above' => 50000,
      'manual' => manualAmount!,
      _ => int.parse(_costChoice),
    };
    final int? priceMax = _costChoice == 'above' ? null : priceMin;
    final int? priceAmount = priceMax == priceMin ? priceMin : null;
    setState(() => _publishing = true);
    String? uploadedCoverId;
    String? createdEventId;
    bool createdBeginnerFriendly = _beginnerFriendly;
    bool createdBeginnerFriendlyVerified = false;
    String? token;
    try {
      token = AuthScope.of(context).token;
      if (token == null) throw Exception('登录已失效，请重新登录');
      if (_coverBytes != null) {
        final upload = await EventService.uploadCover(token, _coverBytes!);
        uploadedCoverId = upload.id;
      }
      final created = await EventService.create(
        token: token,
        categoryId: _leafCategoryId!,
        coverMediaId: uploadedCoverId,
        customSubcategory: _otherSelected
            ? _customSubcategory.text.trim()
            : null,
        title: _title.text.trim(),
        description: _description.text.trim().isEmpty
            ? '一起度过轻松愉快的时间，欢迎第一次参加的新朋友。'
            : _description.text.trim(),
        cityCode: _cityCode!,
        districtCode: _districtCode!,
        startsAt: _startsAt!,
        endsAt: _endsAt!,
        capacity: _capacity,
        priceMin: priceMin,
        priceMax: priceMax,
        minAge: _minAge,
        maxAge: _maxAge,
        approvalRequired: _approval,
        beginnerFriendly: _beginnerFriendly,
        meetingPoint: _meetingPoint.text,
        appRecurrence: _repeat.enabled,
        repeatFrequency: _repeat.frequency,
        repeatCount: _repeat.occurrenceCount,
        repeatDates: _repeat.requestedDates,
      );
      createdEventId = created.id;
      createdBeginnerFriendly = created.beginnerFriendly;
      createdBeginnerFriendlyVerified = created.beginnerFriendlyVerified;
    } catch (error) {
      if (uploadedCoverId != null && token != null) {
        try {
          await EventService.deleteCover(token, uploadedCoverId);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() => _publishing = false);
      final message = error.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    if (!mounted) return;
    _allowLeave = true;
    if (uploadedCoverId != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('activityCoverPending'))),
      );
    }
    widget.onCreated(
      EventItem(
        id: DateTime.now().millisecondsSinceEpoch,
        apiId: createdEventId,
        emoji: '✨',
        title: _title.text.trim(),
        category: _otherSelected ? _customSubcategory.text.trim() : _category,
        time: _formatDateTime(_startsAt!),
        area: '$_city · $_district',
        distance: '你发布的',
        host: AuthScope.of(context).user?.nickname ?? '我',
        hostScore: 4.8,
        joined: 1,
        capacity: _capacity,
        price: activityPriceRange(
          context,
          exactAmount: priceAmount,
          minimum: priceMin,
          maximum: priceMax,
        ),
        priceAmount: priceAmount,
        priceMin: priceMin,
        priceMax: priceMax,
        minAge: _minAge,
        maxAge: _maxAge,
        approval: _approval,
        isOwned: true,
        startsAt: _startsAt,
        endsAt: _endsAt,
        beginnerFriendly: createdBeginnerFriendly,
        beginnerFriendlyVerified: createdBeginnerFriendlyVerified,
        description: _description.text.trim().isEmpty
            ? '一起度过轻松愉快的时间，欢迎第一次参加的新朋友。'
            : _description.text.trim(),
        tags: [
          _category,
          context.tr(_approval ? 'joiningConfirm' : 'joiningDirect'),
        ],
      ),
    );
    _title.clear();
    _description.clear();
    _meetingPoint.clear();
    _price.clear();
    setState(() {
      _publishing = false;
      _step = 0;
      _startsAt = null;
      _endsAt = null;
      _repeat = const AppRepeat();
      _beginnerFriendly = false;
      _costChoice = 'free';
      _minAge = null;
      _maxAge = null;
      _selectionEdited = false;
    });
  }
}

class _ButtonProgress extends StatelessWidget {
  const _ButtonProgress({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const SizedBox(
        width: 17,
        height: 17,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: AppPalette.onPrimary,
        ),
      ),
      const SizedBox(width: 9),
      Text(label),
    ],
  );
}

class _InlineLoading extends StatelessWidget {
  const _InlineLoading({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LinearProgressIndicator(minHeight: 3),
        const SizedBox(height: 9),
        Text(
          label,
          style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
        ),
      ],
    ),
  );
}

class LoadFailure extends StatelessWidget {
  const LoadFailure({required this.onRetry, super.key});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 180;
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 4 : 32,
            vertical: compact ? 8 : 28,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: compact ? 48 : 88,
                height: compact ? 48 : 88,
                decoration: BoxDecoration(
                  color: _mint,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Icon(
                  Icons.cloud_off_rounded,
                  size: compact ? 24 : 42,
                  color: _green,
                ),
              ),
              SizedBox(height: compact ? 8 : 22),
              if (!compact)
                Text(
                  context.tr('loadErrorTitle'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              if (!compact) const SizedBox(height: 8),
              if (!compact)
                Text(
                  context.tr('loadErrorMessage'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, height: 1.5),
                ),
              SizedBox(height: compact ? 8 : 22),
              if (compact)
                IconButton(
                  onPressed: onRetry,
                  tooltip: context.tr('retry'),
                  icon: const Icon(Icons.refresh_rounded),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 24,
                    minHeight: 24,
                  ),
                )
              else
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(context.tr('retry')),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class ApprovalModeSelector extends StatelessWidget {
  const ApprovalModeSelector({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FormFieldLabel(
            context.tr('joiningMode'),
            help: context.tr(
              value ? 'joiningConfirmHelp' : 'joiningDirectHelp',
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              key: const ValueKey('approval-mode-selector'),
              expandedInsets: EdgeInsets.zero,
              segments: [
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: Text(context.tr('joiningConfirm')),
                ),
                ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.flash_on_outlined),
                  label: Text(context.tr('joiningDirect')),
                ),
              ],
              selected: {value},
              onSelectionChanged: (selection) => onChanged(selection.first),
            ),
          ),
        ],
      ),
    ),
  );
}

class FieldLabel extends FormFieldLabel {
  const FieldLabel(super.label, {super.help, super.key});
}

class _CategoryDropdown extends StatelessWidget {
  const _CategoryDropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    super.key,
  });

  final String label;
  final String? value;
  final List<ActivityCategory> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: items
        .map(
          (item) => DropdownMenuItem(
            value: item.id,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                EmojiPicture(item.icon, url: item.iconUrl, size: 20),
                const SizedBox(width: 8),
                Flexible(child: Text(item.name)),
              ],
            ),
          ),
        )
        .toList(),
    onChanged: items.isEmpty ? null : onChanged,
  );
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: _mint,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        const Icon(Icons.info_outline, color: _green),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

const _wideInboxMinWidth = 570.0;

class MessagesPage extends StatefulWidget {
  const MessagesPage({
    required this.onUnreadChanged,
    required this.onConversationChanged,
    required this.active,
    this.hingeInboxWidth,
    this.hingeGap = 0,
    super.key,
  });

  final Future<void> Function() onUnreadChanged;
  final ValueChanged<bool> onConversationChanged;
  final bool active;
  final double? hingeInboxWidth;
  final double hingeGap;

  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  void _selectSegment(int index) {
    if (_segment == index) return;
    _selectConversation(null);
    setState(() => _segment = index);
  }

  String? _selectedConversationId;
  int _segment = 0;
  bool _loading = true;
  bool _hasLoadedInbox = false;
  bool _readingAll = false;
  bool _onlyUnreadNotices = false;
  String? _error;
  List<ConversationItem> _conversations = const [];
  List<NotificationItem> _notifications = const [];
  StreamSubscription<RealtimeEvent>? _realtimeSubscription;
  StreamSubscription<void>? _pushSubscription;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _realtimeSubscription = RealtimeService.instance.events.listen((event) {
      if (event.type == 'message.created' ||
          event.type == 'notification.created' ||
          event.type == 'conversation.removed' ||
          event.type == 'conversation.changed' ||
          event.type == 'notification.removed' ||
          event.type == 'unread.changed') {
        _scheduleRealtimeRefresh();
      }
    });
    _pushSubscription = PushNotificationService.instance.events.listen((_) {
      _scheduleRealtimeRefresh();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _realtimeSubscription?.cancel();
    _pushSubscription?.cancel();
    super.dispose();
  }

  void _scheduleRealtimeRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer(
      const Duration(milliseconds: 150),
      () => _load(showProgress: false),
    );
  }

  Future<void> _load({bool showProgress = true}) async {
    final auth = AuthScope.of(context);
    final token = auth.token;
    final userId = auth.user?.id;
    if (token == null || userId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (mounted && showProgress && !_hasLoadedInbox) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        SocialService.conversations(token),
        SocialService.notifications(token),
      ]);
      if (!mounted) return;
      setState(() {
        _conversations = results[0] as List<ConversationItem>;
        _notifications = results[1] as List<NotificationItem>;
        _hasLoadedInbox = true;
        _error = null;
        _loading = false;
      });
      if (_selectedConversationId != null &&
          !_conversations.any(
            (item) =>
                item.id == _selectedConversationId &&
                _inChatSegment(item, _segment == 0 ? 'event' : 'direct'),
          )) {
        _selectConversation(null);
      }
      await widget.onUnreadChanged();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          if (!_hasLoadedInbox) _error = '$error';
        });
        if (_hasLoadedInbox && showProgress) {
          _showMessageError(context, '$error');
        }
      }
    }
  }

  Future<void> _readAll() async {
    final token = AuthScope.of(context).token;
    if (token == null || _readingAll) return;
    setState(() => _readingAll = true);
    try {
      await SocialService.readAll(token);
      await _load();
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    } finally {
      if (mounted) setState(() => _readingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide =
          widget.hingeInboxWidth != null ||
          constraints.maxWidth >= _wideInboxMinWidth;
      if (_segment == 2 && wide && widget.hingeInboxWidth == null) {
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: _inbox(context, wide: false),
          ),
        );
      }
      final conversation = _conversations
          .where((item) => item.id == _selectedConversationId)
          .firstOrNull;
      final showInbox = wide || conversation == null;
      return PopScope(
        canPop: !widget.active || wide || conversation == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && widget.active && !wide && conversation != null) {
            _selectConversation(null);
          }
        },
        child: Row(
          children: [
            SizedBox(
              width: wide
                  ? widget.hingeInboxWidth ??
                        (constraints.maxWidth * .36).clamp(238.0, 330.0)
                  : showInbox
                  ? constraints.maxWidth
                  : 0,
              child: showInbox ? _inbox(context, wide: wide) : null,
            ),
            SizedBox(
              width: widget.hingeInboxWidth != null
                  ? widget.hingeGap
                  : (wide ? 1 : 0),
              child: wide && widget.hingeInboxWidth == null
                  ? const VerticalDivider(width: 1)
                  : null,
            ),
            Expanded(
              child: conversation == null
                  ? (wide && _segment != 2
                        ? Center(child: Text(context.tr('pickConversation')))
                        : const SizedBox.shrink())
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        ChatPage(
                          key: ValueKey(conversation.id),
                          conversation: conversation,
                          embedded: true,
                          active: widget.active,
                          onBack: wide ? null : () => _selectConversation(null),
                          onRead: () => _load(showProgress: false),
                        ),
                        if (!kIsWeb &&
                            widget.active &&
                            !wide &&
                            Theme.of(context).platform == TargetPlatform.iOS)
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: 20,
                            child: ChatEdgeBack(
                              onBack: () => _selectConversation(null),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      );
    },
  );

  Widget _inbox(BuildContext context, {required bool wide}) => Column(
    children: [
      Padding(
        padding: EdgeInsets.fromLTRB(wide ? 12 : 20, 12, wide ? 12 : 20, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr('messagesTitle'),
                    style: wide
                        ? Theme.of(context).textTheme.titleLarge
                        : Theme.of(context).textTheme.headlineLarge,
                  ),
                ),
                TextButton(
                  onPressed: _readingAll ? null : _readAll,
                  child: Text(
                    _readingAll
                        ? context.tr('markingRead')
                        : context.tr('markAllRead'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(
                3,
                (index) => ChoiceChip(
                  label: _segmentLabel(
                    context.tr(
                      ['eventChats', 'directMessages', 'notifications'][index],
                    ),
                    index == 2
                        ? _notifications.where((item) => !item.read).length
                        : _chatUnread(index == 0 ? 'event' : 'direct'),
                  ),
                  selected: _segment == index,
                  onSelected: (_) => _selectSegment(index),
                  showCheckmark: false,
                  selectedColor: AppPalette.soft,
                  backgroundColor: Colors.transparent,
                  labelStyle: const TextStyle(
                    color: AppPalette.onPrimary,
                    fontSize: 13,
                  ),
                  side: BorderSide(
                    color: _segment == index
                        ? AppPalette.primary
                        : Colors.transparent,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      Expanded(child: _content()),
    ],
  );

  int _chatUnread(String type) => _conversations
      .where((item) => _inChatSegment(item, type))
      .fold(0, (total, item) => total + item.unreadCount);

  bool _inChatSegment(ConversationItem item, String type) => type == 'direct'
      ? item.type == 'group' || (item.type == 'direct' && item.isFriend)
      : item.type == type;

  Widget _segmentLabel(String label, int unread) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label),
      if (unread > 0) ...[
        const SizedBox(width: 5),
        Badge(label: Text('$unread')),
      ],
    ],
  );

  Widget _content() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: FilledButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: Text(context.tr('reloadMessages')),
        ),
      );
    }
    if (_segment == 2) return _notices();
    final type = _segment == 0 ? 'event' : 'direct';
    final items = _conversations
        .where((item) => _inChatSegment(item, type))
        .toList();
    if (items.isEmpty && _segment == 0) {
      return Center(child: Text(context.tr('noConversations')));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: PageStorageKey('messages-$_segment'),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text(context.tr('noConversations'))),
            ),
          ...items.map(
            (item) => Slidable(
              key: ValueKey('conversation-${item.id}'),
              startActionPane: ActionPane(
                motion: const StretchMotion(),
                extentRatio: .26,
                children: [
                  SlidableAction(
                    onPressed: (_) => _markConversationRead(item),
                    backgroundColor: AppPalette.primary,
                    foregroundColor: AppPalette.onPrimary,
                    icon: Icons.done_all,
                    label: '已读',
                  ),
                ],
              ),
              endActionPane: ActionPane(
                motion: const StretchMotion(),
                extentRatio: .3,
                children: [
                  SlidableAction(
                    onPressed: (_) => _removeConversation(item),
                    backgroundColor: _orange,
                    foregroundColor: Colors.white,
                    icon: Icons.delete_outline,
                    label: item.type == 'group'
                        ? context.tr('communityGroupHide')
                        : item.type == 'event'
                        ? '退出群聊'
                        : '删除',
                  ),
                ],
              ),
              child: _ChatTile(
                avatarUrl: item.avatarUrl,
                showAvatar: item.type != 'event',
                title: item.title,
                details: [
                  if (item.type == 'group') context.tr('communityGroupChat'),
                  if (item.eventStartsAt != null)
                    activityTime(context, item.eventStartsAt!),
                  ...?item.eventCategories[Localizations.localeOf(
                    context,
                  ).languageCode],
                ].join(' · '),
                message: item.lastMessageType == 'event_cancelled'
                    ? '${context.tr('eventCancelled')} · ${context.tr('cancellationReason')}：${item.lastMessageBody ?? ''}'
                    : item.lastMessageType == 'activity_share'
                    ? context.tr('friendSharedActivity')
                    : item.lastMessageBody ?? context.tr('chatCreated'),
                time: _relativeTime(item.lastMessageAt),
                unread: item.unreadCount,
                selected: _selectedConversationId == item.id,
                onTap: () => _selectConversation(item.id),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notices() {
    final today = DateTime.now();
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final groups = <String, List<NotificationItem>>{
      'noticeToday': [],
      'noticeYesterday': [],
      'noticeEarlier': [],
    };
    for (final item in _notifications) {
      if (_onlyUnreadNotices && item.read) continue;
      final day = DateUtils.isSameDay(today, item.createdAt)
          ? 'noticeToday'
          : DateUtils.isSameDay(yesterday, item.createdAt)
          ? 'noticeYesterday'
          : 'noticeEarlier';
      groups[day]!.add(item);
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        key: const PageStorageKey('message-notices'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: Wrap(
                    spacing: 6,
                    children: [
                      for (final unreadOnly in [false, true])
                        ChoiceChip(
                          label: Text(
                            context.tr(
                              unreadOnly ? 'noticeUnreadOnly' : 'noticeAll',
                            ),
                          ),
                          selected: _onlyUnreadNotices == unreadOnly,
                          showCheckmark: false,
                          selectedColor: AppPalette.soft,
                          side: const BorderSide(color: AppPalette.line),
                          labelStyle: const TextStyle(fontSize: 12),
                          onSelected: (_) =>
                              setState(() => _onlyUnreadNotices = unreadOnly),
                        ),
                    ],
                  ),
                ),
                if (groups.values.every((group) => group.isEmpty))
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.notifications_none_rounded,
                            size: 32,
                            color: AppPalette.accent,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            context.tr(
                              _onlyUnreadNotices
                                  ? 'noticeNoUnread'
                                  : 'noNotifications',
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                for (final entry in groups.entries)
                  if (entry.value.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
                        child: Semantics(
                          header: true,
                          child: Text(
                            context.tr(entry.key),
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(color: AppPalette.accent),
                          ),
                        ),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: entry.value.length,
                      itemBuilder: (context, index) => Material(
                        key: ValueKey(entry.value[index].id),
                        color: Colors.white,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(index == 0 ? 14 : 0),
                          bottom: Radius.circular(
                            index == entry.value.length - 1 ? 14 : 0,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (index > 0)
                              const Divider(
                                height: 1,
                                indent: 54,
                                endIndent: 12,
                                color: AppPalette.line,
                              ),
                            _noticeRow(
                              entry.value[index],
                              showDate: entry.key == 'noticeEarlier',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _noticeRow(NotificationItem item, {required bool showDate}) {
    final formats = MaterialLocalizations.of(context);
    final time = showDate
        ? formats.formatCompactDate(item.createdAt)
        : formats.formatTimeOfDay(
            TimeOfDay.fromDateTime(item.createdAt),
            alwaysUse24HourFormat: true,
          );
    return Slidable(
      key: ValueKey('notification-${item.id}'),
      startActionPane: item.read
          ? null
          : ActionPane(
              motion: const StretchMotion(),
              extentRatio: .29,
              children: [
                SlidableAction(
                  onPressed: (_) => _readNotification(item),
                  backgroundColor: AppPalette.primary,
                  foregroundColor: AppPalette.onPrimary,
                  icon: Icons.done_all,
                  label: context.tr('noticeMarkRead'),
                ),
              ],
            ),
      endActionPane: ActionPane(
        motion: const StretchMotion(),
        extentRatio: .26,
        children: [
          SlidableAction(
            onPressed: (_) => _deleteNotification(item),
            backgroundColor: _orange,
            foregroundColor: Colors.white,
            icon: Icons.delete_outline,
            label: context.tr('noticeDelete'),
          ),
        ],
      ),
      child: _NoticeTile(
        item: item,
        time: time,
        onTap: () => _openNotification(item),
      ),
    );
  }

  Future<void> _readNotification(NotificationItem item) async {
    if (item.read) return;
    final token = AuthScope.of(context).token;
    if (token == null) return;
    try {
      await SocialService.readNotification(token, item.id);
      await _load();
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    }
  }

  Future<void> _openNotification(NotificationItem item) async {
    final token = AuthScope.of(context).token;
    if (token != null && !item.read) {
      try {
        await SocialService.readNotification(token, item.id);
      } catch (error) {
        if (mounted) _showMessageError(context, '$error');
      }
    }
    if (!mounted) return;
    if (item.type == 'new_message' && item.conversationId != null) {
      final conversation = _conversations
          .where((conversation) => conversation.id == item.conversationId)
          .firstOrNull;
      if (conversation != null) {
        final type = _inChatSegment(conversation, 'event')
            ? 'event'
            : _inChatSegment(conversation, 'direct')
            ? 'direct'
            : null;
        if (type != null) {
          _selectSegment(type == 'event' ? 0 : 1);
          _selectConversation(conversation.id);
          await _load(showProgress: false);
          return;
        }
      }
    }
    if (item.type == 'contact_request' || item.type == 'contact_accepted') {
      await _openContactRequests();
      return;
    }
    if (item.type == 'friend_request' || item.type == 'friend_accepted') {
      await _openFriendsFromInbox(requests: item.type == 'friend_request');
      return;
    }
    if (item.type == 'series_event' && item.eventId != null) {
      await _openSeriesEvent(context, item.eventId!);
      if (mounted) await _load(showProgress: false);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => item.type == 'suggestion_replied' && token != null
            ? SuggestionPage(token: token)
            : NotificationDetailPage(item: item),
      ),
    );
    await _load(showProgress: false);
  }

  Future<void> _markConversationRead(ConversationItem item) async {
    final token = AuthScope.of(context).token;
    if (token == null) return;
    try {
      await SocialService.readConversationLatest(token, item.id);
      await _load(showProgress: false);
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    }
  }

  Future<void> _removeConversation(ConversationItem item) async {
    final token = AuthScope.of(context).token;
    if (token == null) return;
    try {
      await SocialService.removeConversation(token, item.id);
      if (!mounted) return;
      setState(
        () => _conversations = _conversations
            .where((conversation) => conversation.id != item.id)
            .toList(),
      );
      if (_selectedConversationId == item.id) _selectConversation(null);
      await widget.onUnreadChanged();
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    }
  }

  Future<void> _deleteNotification(NotificationItem item) async {
    final token = AuthScope.of(context).token;
    if (token == null) return;
    try {
      await SocialService.deleteNotification(token, item.id);
      if (!mounted) return;
      setState(
        () => _notifications = _notifications
            .where((notification) => notification.id != item.id)
            .toList(),
      );
      await widget.onUnreadChanged();
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    }
  }

  void _selectConversation(String? id) {
    if (id == _selectedConversationId) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _selectedConversationId = id);
    widget.onConversationChanged(id != null);
  }

  Future<void> _openContactRequests() async {
    final token = AuthScope.of(context).token;
    if (token == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ContactRequestsPage(
          token: token,
          onOpen: (id, name) => _openDirectChat(context, id, name),
        ),
      ),
    );
    if (mounted) await _load(showProgress: false);
  }

  Future<void> _openFriendsFromInbox({required bool requests}) async {
    final token = AuthScope.of(context).token;
    if (token == null) return;
    await _openFriends(context, token, requests: requests);
    if (mounted) await _load(showProgress: false);
  }
}

Future<void> _openFriends(
  BuildContext context,
  String token, {
  bool requests = false,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (pageContext) => FriendsPage(
      token: token,
      requests: requests,
      onOpen: (id, name) => _openDirectChat(pageContext, id, name),
    ),
  ),
);

void _openDirectChat(BuildContext context, String id, String name) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ChatPage(
        conversation: ConversationItem(
          id: id,
          title: name,
          type: 'direct',
          unreadCount: 0,
          memberCount: 2,
        ),
      ),
    ),
  );
}

String _relativeTime(DateTime? value) {
  if (value == null) return '';
  final difference = DateTime.now().difference(value);
  if (difference.inMinutes < 1) return '刚刚';
  if (difference.inHours < 1) return '${difference.inMinutes}分钟前';
  if (difference.inDays < 1) return '${difference.inHours}小时前';
  if (difference.inDays < 7) return '${difference.inDays}天前';
  return '${value.month}/${value.day}';
}

IconData _notificationIcon(String type) {
  if (type == 'announcement') return Icons.campaign_outlined;
  if (type == 'new_message') return Icons.chat_bubble_outline;
  if (type == 'suggestion_replied') return Icons.rate_review_outlined;
  if (type == 'event_cover_reviewed') return Icons.image_outlined;
  if (type == 'event_cancelled') return Icons.event_busy_outlined;
  if (type.contains('approved')) return Icons.check_circle_outline;
  if (type.contains('rejected')) return Icons.cancel_outlined;
  if (type.contains('application') ||
      type.startsWith('friend_') ||
      type.startsWith('contact_')) {
    return Icons.person_add_alt_1;
  }
  return Icons.notifications_outlined;
}

final _notificationIdBody = RegExp(
  r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  caseSensitive: false,
);

String _noticeBody(BuildContext context, NotificationItem item) =>
    item.type == 'new_message' && _notificationIdBody.hasMatch(item.body.trim())
    ? context.tr('noticeMessagePreview')
    : item.body;

class NotificationDetailPage extends StatelessWidget {
  const NotificationDetailPage({required this.item, super.key});

  final NotificationItem item;

  @override
  Widget build(BuildContext context) =>
      AdaptiveContent(child: _buildPage(context));

  Widget _buildPage(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.tr('noticeDetail')),
      actions: const [_HomeAction()],
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        CircleAvatar(
          radius: 30,
          backgroundColor: _mint,
          child: Icon(_notificationIcon(item.type), color: _green, size: 30),
        ),
        const SizedBox(height: 20),
        Text(
          item.title,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          _notificationTime(item.createdAt),
          style: const TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 24),
        Text(
          _noticeBody(context, item),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ],
    ),
  );
}

String _notificationTime(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({
    required this.title,
    required this.message,
    required this.time,
    required this.onTap,
    this.selected = false,
    this.unread = 0,
    this.avatarUrl,
    this.showAvatar = true,
    this.details = '',
  });
  final String title;
  final String message;
  final String time;
  final VoidCallback onTap;
  final bool selected;
  final int unread;
  final String? avatarUrl;
  final bool showAvatar;
  final String details;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: ListTile(
      tileColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      onTap: onTap,
      selected: selected,
      selectedTileColor: AppPalette.soft,
      leading: showAvatar
          ? UserAvatarImage(nickname: title, radius: 26, avatarUrl: avatarUrl)
          : null,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: details.isEmpty
          ? Text(message, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(details, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(message, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            time,
            style: const TextStyle(fontSize: 12, color: Colors.black45),
          ),
          const SizedBox(height: 5),
          if (unread > 0) Badge(label: Text('$unread')),
        ],
      ),
    ),
  );
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({
    required this.item,
    required this.time,
    required this.onTap,
  });

  final NotificationItem item;
  final String time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final caution =
        item.type == 'event_cancelled' || item.type.contains('rejected');
    final color = caution ? const Color(0xFF9C3544) : AppPalette.accent;
    final iconSurface = caution ? const Color(0xFFFBEDEF) : AppPalette.soft;
    final body = _noticeBody(context, item);
    return Semantics(
      button: true,
      child: Ink(
        color: item.read ? Colors.white : const Color(0xFFF1F8FE),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 12, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox.square(
                  dimension: 34,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: iconSurface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      _notificationIcon(item.type),
                      size: 18,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleSmall?.copyWith(
                                color: AppPalette.ink,
                                fontWeight: item.read
                                    ? FontWeight.w600
                                    : FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            flex: 2,
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Text(
                                time,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelSmall?.copyWith(
                                  color: const Color(0xFF526B7E),
                                ),
                              ),
                            ),
                          ),
                          if (!item.read) ...[
                            const SizedBox(width: 6),
                            Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Semantics(
                                label: context.tr('noticeUnread'),
                                child: const DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: AppPalette.accent,
                                    shape: BoxShape.circle,
                                  ),
                                  child: SizedBox.square(dimension: 7),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (body.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: const Color(0xFF526B7E),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ChatPage extends StatefulWidget {
  const ChatPage({
    required this.conversation,
    this.embedded = false,
    this.active = true,
    this.onBack,
    this.onRead,
    super.key,
  });

  final ConversationItem conversation;
  final bool embedded;
  final bool active;
  final VoidCallback? onBack;
  final VoidCallback? onRead;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  late String _conversationStatus = widget.conversation.status;
  late bool _isFriend = widget.conversation.isFriend;
  String? _shareActivityId;
  String? _shareClientId;
  final _input = TextEditingController();
  bool _loading = true;
  bool _sending = false;
  bool _loadingOlder = false;
  String? _error;
  String? _nextCursor;
  bool _hasMore = false;
  ChatMessage? _replyingTo;
  ChatMessage? _editingMessage;
  List<ChatMessage> _messages = const [];
  StreamSubscription<RealtimeEvent>? _realtimeSubscription;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _realtimeSubscription = RealtimeService.instance.events.listen((event) {
      final selected =
          event.data['conversationId']?.toString() == widget.conversation.id;
      if ((event.type == 'conversation.changed' &&
              (widget.conversation.type == 'direct' || selected)) ||
          ((event.type == 'message.created' ||
                  event.type == 'message.updated') &&
              event.data['conversationId']?.toString() ==
                  widget.conversation.id)) {
        _refreshTimer?.cancel();
        _refreshTimer = Timer(
          const Duration(milliseconds: 100),
          () => _load(showProgress: false),
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant ChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.active) _load(showProgress: false);
      });
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _realtimeSubscription?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _load({bool showProgress = true}) async {
    final auth = AuthScope.of(context);
    final token = auth.token;
    final userId = auth.user?.id;
    if (token == null || userId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (showProgress && mounted) {
      final cached = await SocialService.cachedMessages(
        userId,
        widget.conversation.id,
      );
      final pending = await SocialService.pendingMessages(
        userId,
        widget.conversation.id,
      );
      if (!mounted) return;
      setState(() {
        _messages = [...cached, ...pending];
        _loading = cached.isEmpty && pending.isEmpty;
        _error = null;
      });
    }
    try {
      final page = await SocialService.messages(token, widget.conversation.id);
      final pending = await SocialService.pendingMessages(
        userId,
        widget.conversation.id,
      );
      if (!mounted) return;
      setState(() {
        _messages = [...page.items, ...pending];
        _conversationStatus = page.status ?? _conversationStatus;
        _isFriend = page.isFriend ?? _isFriend;
        _pinnedAnnouncement = page.pinnedAnnouncement;
        if (_conversationStatus != 'active') {
          _replyingTo = null;
          _editingMessage = null;
        }
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
      await SocialService.cacheMessages(
        userId,
        widget.conversation.id,
        page.items,
      );
      if (_conversationStatus == 'active') {
        for (final message in pending) {
          unawaited(_deliverPending(message));
        }
      }
      if (mounted && widget.active && page.items.isNotEmpty) {
        await SocialService.readConversation(
          token,
          widget.conversation.id,
          page.items.last.id,
        );
        if (mounted && widget.active) widget.onRead?.call();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _messages.isEmpty ? '$error' : null;
        });
      }
    }
  }

  String? _pinnedAnnouncement;

  @override
  Widget build(BuildContext context) =>
      AdaptiveContent(maxWidth: 840, child: _buildPage(context));

  Widget _buildPage(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: !widget.embedded,
      leading: widget.onBack == null
          ? null
          : BackButton(onPressed: widget.onBack),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.conversation.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          Text(
            widget.conversation.type == 'event'
                ? context
                      .tr('eventChatMembers')
                      .replaceFirst(
                        '{count}',
                        '${widget.conversation.memberCount}',
                      )
                : context.tr(
                    widget.conversation.type == 'group'
                        ? 'communityGroupChat'
                        : _isFriend
                        ? 'friendChat'
                        : 'privateChat',
                  ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.normal),
          ),
        ],
      ),
      actions: [if (!widget.embedded) const _HomeAction()],
    ),
    body: Column(
      children: [
        if ((_pinnedAnnouncement ?? widget.conversation.pinnedAnnouncement)
            case final String announcement)
          ListTile(
            dense: true,
            leading: const Icon(Icons.push_pin_outlined),
            title: Text(context.tr('communityGroupPinned')),
            subtitle: Text(announcement),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: FilledButton(
                    onPressed: _load,
                    child: Text(context.tr('reload')),
                  ),
                )
              : _messages.isEmpty
              ? Center(child: Text(context.tr('emptyChat')))
              : Align(
                  alignment: Alignment.topCenter,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                    shrinkWrap: true,
                    reverse: true,
                    itemCount: _messages.length + (_hasMore ? 1 : 0),
                    itemBuilder: (_, index) {
                      if (index == _messages.length) {
                        return Center(
                          child: TextButton.icon(
                            onPressed: _loadingOlder ? null : _loadOlder,
                            icon: _loadingOlder
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.history),
                            label: Text(context.tr('loadOlderMessages')),
                          ),
                        );
                      }
                      final messageIndex = _messages.length - index - 1;
                      final message = _messages[messageIndex];
                      if (message.messageType == 'event_cancelled') {
                        return EventCancellationNotice(reason: message.body);
                      }
                      if (message.senderUserId == null ||
                          message.messageType == 'system') {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Center(
                            child: Text(
                              '${context.tr('platformReminder')}: ${message.body}',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: Colors.black54),
                            ),
                          ),
                        );
                      }
                      final viewer = AuthScope.of(context).user;
                      final mine = message.senderUserId == viewer?.id;
                      final Widget bubble =
                          message.messageType == 'activity_share' &&
                              message.recalledAt == null
                          ? Align(
                              alignment: mine
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: Card(
                                clipBehavior: Clip.antiAlias,
                                child: ListTile(
                                  leading: message.activityCoverUrl == null
                                      ? const Icon(Icons.event_outlined)
                                      : ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          child: Image.network(
                                            message.activityCoverUrl!,
                                            width: 58,
                                            errorBuilder: (_, _, _) =>
                                                const Icon(
                                                  Icons.event_outlined,
                                                ),
                                            height: 58,
                                            fit: BoxFit.cover,
                                            headers: privateImageHeaders(
                                              context,
                                              message.activityCoverUrl!,
                                            ),
                                          ),
                                        ),
                                  title: message.activityId == null
                                      ? Text(
                                          message.activityTitle ??
                                              context.tr(
                                                'friendActivityUnavailable',
                                              ),
                                        )
                                      : OutlinedButton(
                                          onPressed: () => _openSeriesEvent(
                                            context,
                                            message.activityId!,
                                          ),
                                          child: Text(
                                            message.activityTitle ??
                                                context.tr('activityShared'),
                                          ),
                                        ),
                                  subtitle: Text(
                                    [
                                          if (message.activityStartsAt != null)
                                            MaterialLocalizations.of(
                                              context,
                                            ).formatMediumDate(
                                              message.activityStartsAt!,
                                            ),
                                          message.activityCategory,
                                          message.activityOrganizer,
                                        ]
                                        .whereType<String>()
                                        .where((value) => value.isNotEmpty)
                                        .join(' · '),
                                  ),
                                  onLongPress: () =>
                                      _showMessageActions(message),
                                ),
                              ),
                            )
                          : _Bubble(
                              key: ValueKey(message.id),
                              text: message.recalledAt == null
                                  ? message.body
                                  : context.tr('messageRecalled'),
                              mine: mine,
                              sender: message.senderName,
                              senderLevel: message.senderLevel,
                              pending: message.pending,
                              failed: message.failed,
                              recalled: message.recalledAt != null,
                              mediaUrl:
                                  message.mediaThumbnailUrl ?? message.mediaUrl,
                              mediaPreviewUrl: message.mediaUrl,
                              replyText: message.replyToMessageId == null
                                  ? null
                                  : (message.replyToBody ??
                                        context.tr('messageRecalled')),
                              onLongPress: message.pending
                                  ? () => _deliverPending(message)
                                  : () => _showMessageActions(message),
                            );
                      if (message.senderUserId == null) {
                        return bubble;
                      }
                      final avatar = IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        tooltip: context.tr('viewSenderProfile'),
                        onPressed: () =>
                            _openMemberPerson(context, message.senderUserId!),
                        icon: UserAvatarImage(
                          nickname:
                              message.senderName ??
                              (mine ? viewer?.nickname ?? '' : ''),
                          radius: 17,
                          avatarUrl:
                              message.senderAvatar ??
                              (mine
                                  ? viewer?.avatarImageUrl ?? viewer?.avatarUrl
                                  : null),
                        ),
                      );
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!mine) ...[avatar, const SizedBox(width: 8)],
                            Flexible(
                              child: Column(
                                crossAxisAlignment: mine
                                    ? CrossAxisAlignment.end
                                    : CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (message.senderLevel != null)
                                    MemberLevelBadge(message.senderLevel),
                                  bubble,
                                ],
                              ),
                            ),
                            if (mine) ...[const SizedBox(width: 8), avatar],
                          ],
                        ),
                      );
                    },
                  ),
                ),
        ),
        if (_replyingTo != null || _editingMessage != null)
          Material(
            color: _mint,
            child: ListTile(
              dense: true,
              leading: Icon(_editingMessage == null ? Icons.reply : Icons.edit),
              title: Text(
                context.tr(
                  _editingMessage == null
                      ? 'replyingToMessage'
                      : 'editingMessage',
                ),
              ),
              subtitle: Text(
                (_editingMessage ?? _replyingTo)!.body,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                onPressed: () => setState(() {
                  _replyingTo = null;
                  _editingMessage = null;
                  _input.clear();
                }),
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        if (_conversationStatus != 'active')
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              context.tr(
                widget.conversation.type == 'direct'
                    ? 'friendReadOnly'
                    : 'conversationReadOnly',
              ),
            ),
          )
        else
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                children: [
                  IconButton(
                    tooltip: context.tr('chatAddAttachment'),
                    onPressed: _sending ? null : _showAttachmentMenu,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      decoration: InputDecoration(
                        hintText: context.tr('sendMessage'),
                        isDense: true,
                      ),
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      minLines: 1,
                      maxLines: 5,
                    ),
                  ),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.arrow_upward),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Future<void> _shareActivity() async {
    final token = AuthScope.of(context).token;
    if (token == null ||
        _sending ||
        !_isFriend ||
        _conversationStatus != 'active') {
      return;
    }
    final item = await showDialog<SeriesRow>(
      context: context,
      builder: (_) => const ShareActivityDialog(),
    );
    if (!mounted ||
        item == null ||
        _sending ||
        _conversationStatus != 'active') {
      return;
    }
    final id = item['id'] as String;
    if (_shareActivityId != id) {
      _shareActivityId = id;
      _shareClientId = SocialService.newClientMessageId();
    }
    setState(() => _sending = true);
    try {
      await SocialService.sendMessage(
        token,
        widget.conversation.id,
        id,
        _shareClientId!,
        activityShare: true,
      );
      _shareActivityId = null;
      _shareClientId = null;
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        await _load(showProgress: false);
      }
    }
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    final token = AuthScope.of(context).token;
    if (body.isEmpty ||
        token == null ||
        _sending ||
        _conversationStatus != 'active') {
      return;
    }
    if (_editingMessage != null) {
      final editing = _editingMessage!;
      setState(() => _sending = true);
      try {
        final edited = await SocialService.editMessage(
          token,
          widget.conversation.id,
          editing.id,
          body,
        );
        if (!mounted) return;
        setState(() {
          _messages = _messages
              .map((item) => item.id == edited.id ? edited : item)
              .toList();
          _editingMessage = null;
          _input.clear();
        });
      } catch (error) {
        if (mounted) _showMessageError(context, '$error');
      } finally {
        if (mounted) setState(() => _sending = false);
      }
      return;
    }
    final clientId = SocialService.newClientMessageId();
    final pending = ChatMessage(
      id: clientId,
      senderUserId: AuthScope.of(context).user?.id,
      body: body,
      createdAt: DateTime.now(),
      clientMessageId: clientId,
      replyToMessageId: _replyingTo?.id,
      replyToBody: _replyingTo?.body,
      pending: true,
    );
    final userId = AuthScope.of(context).user!.id;
    setState(() => _sending = true);
    try {
      await SocialService.savePending(userId, widget.conversation.id, pending);
      if (!mounted) return;
      setState(() {
        _messages = [..._messages, pending];
        _input.clear();
        _replyingTo = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _sending = false);
        _showMessageError(context, '$error');
      }
      return;
    }
    await _deliverPending(pending);
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _showAttachmentMenu() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(context.tr('takePhoto')),
              onTap: () => Navigator.pop(sheetContext, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(context.tr('chooseFromGallery')),
              onTap: () => Navigator.pop(sheetContext, 'gallery'),
            ),
            if (_isFriend)
              ListTile(
                leading: const Icon(Icons.event_outlined),
                title: Text(context.tr('friendShareActivity')),
                onTap: () => Navigator.pop(sheetContext, 'activity'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'activity') return _shareActivity();
    await _pickChatImage(
      action == 'camera' ? ImageSource.camera : ImageSource.gallery,
    );
  }

  Future<void> _pickChatImage(ImageSource source) async {
    final token = AuthScope.of(context).token;
    if (token == null || _sending) return;
    final tooLargeMessage = context.tr('chatImageTooLarge');
    final processFailedMessage = context.tr('chatImageProcessFailed');
    XFile? picked;
    try {
      if (!await AppPermissions.ensureImage(context, source) || !mounted) {
        return;
      }
      picked = await ImagePicker().pickImage(
        requestFullMetadata: false,
        source: source,
        imageQuality: 90,
        maxWidth: 2400,
        maxHeight: 2400,
      );
    } catch (_) {
      if (mounted) _showMessageError(context, processFailedMessage);
      return;
    }
    if (picked == null || !mounted) return;
    setState(() => _sending = true);
    String? uploadedMediaId;
    try {
      await validatePickedImage(picked);
      final originalBytes = await picked.readAsBytes();
      final bytes = await compressChatImage(originalBytes);
      if (bytes.length > chatImageTargetBytes) {
        throw Exception(tooLargeMessage);
      }
      final uploaded = await SocialService.uploadChatImage(
        token,
        widget.conversation.id,
        bytes,
        'chat-${DateTime.now().millisecondsSinceEpoch}.jpg',
        'image/jpeg',
      );
      uploadedMediaId = uploaded['mediaAssetId'];
      await SocialService.sendMessage(
        token,
        widget.conversation.id,
        '',
        SocialService.newClientMessageId(),
        mediaAssetId: uploadedMediaId,
      );
      uploadedMediaId = null;
      await _load(showProgress: false);
    } on FormatException {
      if (mounted) _showMessageError(context, processFailedMessage);
    } catch (error) {
      if (uploadedMediaId != null) {
        try {
          await SocialService.deleteChatMedia(
            token,
            widget.conversation.id,
            uploadedMediaId,
          );
        } catch (_) {
          // The media remains unreferenced and can be removed by maintenance.
        }
      }
      if (mounted) _showMessageError(context, '$error');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deliverPending(ChatMessage pending) async {
    final auth = AuthScope.of(context);
    final token = auth.token;
    final userId = auth.user?.id;
    final clientId = pending.clientMessageId;
    if (token == null || userId == null || clientId == null) return;
    try {
      final message = await SocialService.sendMessage(
        token,
        widget.conversation.id,
        pending.body,
        clientId,
        replyToMessageId: pending.replyToMessageId,
      );
      await SocialService.removePending(
        userId,
        widget.conversation.id,
        clientId,
      );
      if (!mounted) return;
      setState(() {
        _messages = [
          ..._messages.where(
            (item) => item.clientMessageId != clientId && item.id != message.id,
          ),
          message,
        ];
      });
      await SocialService.cacheMessages(
        userId,
        widget.conversation.id,
        _messages.where((item) => !item.pending).toList(),
      );
      await SocialService.readConversation(
        token,
        widget.conversation.id,
        message.id,
      );
      unawaited(_load(showProgress: false));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _messages = _messages
            .map(
              (item) => item.clientMessageId == clientId
                  ? item.copyWith(pending: true, failed: true)
                  : item,
            )
            .toList();
      });
      _showMessageError(context, context.tr('messageQueuedForRetry'));
    }
  }

  Future<void> _loadOlder() async {
    final token = AuthScope.of(context).token;
    if (token == null || _nextCursor == null || _loadingOlder) return;
    setState(() => _loadingOlder = true);
    try {
      final page = await SocialService.messages(
        token,
        widget.conversation.id,
        cursor: _nextCursor,
      );
      if (!mounted) return;
      setState(() {
        final existing = _messages.map((item) => item.id).toSet();
        _messages = [
          ...page.items.where((item) => !existing.contains(item.id)),
          ..._messages,
        ];
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
      });
      await SocialService.cacheMessages(
        AuthScope.of(context).user!.id,
        widget.conversation.id,
        _messages.where((item) => !item.pending).toList(),
      );
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _showMessageActions(ChatMessage message) async {
    if (message.recalledAt != null) return;
    final mine = message.senderUserId == AuthScope.of(context).user?.id;
    final canRecall =
        mine &&
        DateTime.now().difference(message.createdAt) <=
            const Duration(minutes: 5);
    final canEdit =
        mine &&
        message.messageType == 'text' &&
        _conversationStatus == 'active' &&
        DateTime.now().difference(message.createdAt) <=
            const Duration(minutes: 15);
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_conversationStatus == 'active' &&
                message.messageType != 'activity_share')
              ListTile(
                leading: const Icon(Icons.reply),
                title: Text(context.tr('replyMessage')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  setState(() {
                    _replyingTo = message;
                    _editingMessage = null;
                    _input.clear();
                  });
                },
              ),
            if (canRecall)
              ListTile(
                leading: const Icon(Icons.undo),
                title: Text(context.tr('recallMessage')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _recall(message);
                },
              ),
            if (canEdit)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(context.tr('editMessage')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  setState(() {
                    _editingMessage = message;
                    _replyingTo = null;
                    _input.text = message.body;
                    _input.selection = TextSelection.collapsed(
                      offset: _input.text.length,
                    );
                  });
                },
              ),
            if (!mine)
              ListTile(
                leading: const Icon(Icons.error_outline, color: Colors.red),
                title: Text(
                  context.tr('reportMessage'),
                  style: const TextStyle(color: Colors.red),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _report(message);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _recall(ChatMessage message) async {
    final token = AuthScope.of(context).token;
    if (token == null) return;
    try {
      final recalled = await SocialService.recallMessage(
        token,
        widget.conversation.id,
        message.id,
      );
      if (mounted) {
        setState(
          () => _messages = _messages
              .map((item) => item.id == message.id ? recalled : item)
              .toList(),
        );
      }
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    }
  }

  Future<void> _report(ChatMessage message) async {
    const categories = [
      'harassment',
      'inappropriate_content',
      'spam',
      'fraud',
      'privacy_violation',
      'unsafe_behavior',
    ];
    final category = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(context.tr('chooseMessageReportReason')),
        children: categories
            .map(
              (value) => SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, value),
                child: Text(context.tr('messageReport_$value')),
              ),
            )
            .toList(),
      ),
    );
    if (category == null || !mounted) return;
    final descriptionController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('reportMessage')),
        content: TextField(
          controller: descriptionController,
          maxLength: 1000,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: context.tr('reportDescription'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('eventCoverCancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('submitFeedback')),
          ),
        ],
      ),
    );
    final description = descriptionController.text.trim();
    descriptionController.dispose();
    if (confirmed != true || !mounted) return;
    final token = AuthScope.of(context).token;
    if (token == null) return;
    try {
      await SocialService.reportMessage(
        token,
        widget.conversation.id,
        message.id,
        category,
        description.isEmpty ? null : description,
      );
      if (mounted) {
        _showMessageError(context, context.tr('messageReportSubmitted'));
      }
    } catch (error) {
      if (mounted) _showMessageError(context, '$error');
    }
  }
}

void _showMessageError(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.text,
    required this.mine,
    this.sender,
    this.senderLevel,
    this.pending = false,
    this.failed = false,
    this.recalled = false,
    this.mediaUrl,
    this.mediaPreviewUrl,
    this.replyText,
    this.onLongPress,
    super.key,
  });
  final String text;
  final bool mine;
  final String? sender;
  final int? senderLevel;
  final bool pending;
  final bool failed;
  final bool recalled;
  final String? mediaUrl;
  final String? mediaPreviewUrl;
  final String? replyText;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (!mine && sender != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 3),
            child: RankedMemberName(
              sender!,
              level: senderLevel,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ),
        GestureDetector(
          onLongPress: onLongPress,
          child: Container(
            constraints: BoxConstraints(
              maxWidth: (MediaQuery.sizeOf(context).width * 0.65).clamp(
                280,
                420,
              ),
            ),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
            decoration: BoxDecoration(
              color: mine ? AppPalette.primary : Colors.white,
              borderRadius: BorderRadius.circular(18).copyWith(
                bottomRight: mine ? const Radius.circular(4) : null,
                bottomLeft: mine ? null : const Radius.circular(4),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (replyText != null)
                  Container(
                    width: 220,
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: mine ? Colors.white12 : _cream,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      replyText!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: AppPalette.muted),
                    ),
                  ),
                if (mediaUrl != null)
                  GestureDetector(
                    key: ValueKey('chat-image-${mediaPreviewUrl ?? mediaUrl}'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ChatImagePreviewPage(
                          imageUrl: mediaPreviewUrl ?? mediaUrl!,
                        ),
                      ),
                    ),
                    child: Hero(
                      tag: 'chat-image-${mediaPreviewUrl ?? mediaUrl}',
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          mediaUrl!,
                          headers: privateImageHeaders(context, mediaUrl!),
                          width: 220,
                          height: 165,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox(
                            width: 220,
                            height: 80,
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (text.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: mediaUrl == null ? 0 : 8),
                    child: _ExpandableMessageText(
                      text: text,
                      style: TextStyle(
                        color: _ink,
                        fontStyle: recalled ? FontStyle.italic : null,
                      ),
                    ),
                  ),
                if (pending)
                  Icon(
                    failed ? Icons.error_outline : Icons.schedule,
                    size: 14,
                    color: AppPalette.muted,
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _ExpandableMessageText extends StatefulWidget {
  const _ExpandableMessageText({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_ExpandableMessageText> createState() => _ExpandableMessageTextState();
}

class _ExpandableMessageTextState extends State<_ExpandableMessageText> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _ExpandableMessageText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _expanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 5,
        )..layout(maxWidth: constraints.maxWidth);
        final overflow = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              style: style,
              maxLines: _expanded && overflow ? null : 5,
              overflow: _expanded && overflow
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
            ),
            if (overflow)
              TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: style.color,
                  alignment: AlignmentDirectional.centerStart,
                ),
                child: Text(
                  context.tr(_expanded ? 'chatCollapseText' : 'chatExpandText'),
                  style: const TextStyle(decoration: TextDecoration.underline),
                ),
              ),
          ],
        );
      },
    );
  }
}

class ChatImagePreviewPage extends StatelessWidget {
  const ChatImagePreviewPage({
    required this.imageUrl,
    this.titleKey = 'chatImagePreview',
    this.heroTag,
    super.key,
  });

  final String imageUrl;
  final String titleKey;
  final String? heroTag;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text(context.tr(titleKey)),
    ),
    body: SafeArea(
      child: SizedBox.expand(
        child: InteractiveViewer(
          minScale: 0.8,
          maxScale: 5,
          child: Center(
            child: Hero(
              tag: heroTag ?? 'chat-image-$imageUrl',
              child: Image.network(
                imageUrl,
                headers: privateImageHeaders(context, imageUrl),
                fit: BoxFit.contain,
                loadingBuilder: (_, child, progress) => progress == null
                    ? child
                    : const Center(child: CircularProgressIndicator()),
                errorBuilder: (_, _, _) => const Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white70,
                  size: 64,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final user = auth.user!;
    final trustScore = (user.reviewCount ?? 0) > 0 ? user.trustScore : null;
    final attendance = user.attendancePercentage;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
      children: [
        Text(
          context.tr('profile'),
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                Row(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        UserAvatar(user: user),
                        Positioned(
                          right: -5,
                          bottom: -5,
                          child: Material(
                            color: AppPalette.primary,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => showAvatarEditor(context),
                              child: const Padding(
                                padding: EdgeInsets.all(6),
                                child: Icon(
                                  Icons.camera_alt,
                                  size: 15,
                                  color: AppPalette.onPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          RankedMemberName(
                            user.nickname,
                            level: user.memberLevel,
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          MemberLevelGuideButton(
                            profileLevel: user.memberLevel,
                          ),
                          Text(user.email),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: context.tr('editNickname'),
                      onPressed: () => _showNicknameEditor(context, auth),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Divider(),
                const SizedBox(height: 12),
                if ((user.memberLevel ?? 0) > 0) ...[
                  ProfileLevelMedal(user.memberLevel),
                  const SizedBox(height: 12),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _Stat(
                      value: trustScore?.toStringAsFixed(1) ?? '—',
                      label: context.tr('trust'),
                    ),
                    _Stat(
                      value: user.joinedCount?.toString() ?? '—',
                      label: context.tr('joined'),
                    ),
                    _Stat(
                      value: user.organizedCount?.toString() ?? '—',
                      label: context.tr('organized'),
                    ),
                    _Stat(
                      value: attendance == null ? '—' : '$attendance%',
                      label: context.tr('attendance'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          context.tr('activitiesCommunity'),
          style: const TextStyle(
            fontSize: 14,
            color: Colors.black54,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              _Menu(
                icon: Icons.event_available_outlined,
                title: context.tr('myEvents'),
                subtitle: '查看我发布和参加的活动',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MyActivitiesPage(token: auth.token!),
                  ),
                ),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.badge_outlined,
                title: context.tr('memberEditProfile'),
                subtitle: context.tr('memberProfileSummary'),
                onTap: () => Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => MemberProfileEditor(token: auth.token!),
                  ),
                ),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.account_circle_outlined,
                title: context.tr('memberPreview'),
                onTap: () => _openMemberPerson(context, user.id),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.people_outline,
                title: context.tr('memberFollowing'),
                onTap: () => _openMemberLibrary(context, following: true),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.group_outlined,
                title: context.tr('friendList'),
                onTap: () => _openFriends(context, auth.token!),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.bookmark_outline,
                title: context.tr('memberSaved'),
                onTap: () => _openMemberLibrary(context, following: false),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.star_outline,
                title: context.tr('trustReviews'),
                subtitle: '守时 · 友善 · 沟通顺畅',
                onTap: () => _openInfo(
                  context,
                  context.tr('trustReviews'),
                  '参加活动并完成签到后，双方可以提交信誉评价。评价记录接口将在活动闭环的评价阶段接入。',
                ),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.block_outlined,
                title: context.tr('blocksReports'),
                onTap: () => _openInfo(
                  context,
                  context.tr('blocksReports'),
                  '你可以在活动详情或用户资料中屏蔽用户、提交举报，并在这里查看处理进度。',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Card(
          child: Column(
            children: [
              _Menu(
                icon: Icons.help_outline,
                title: context.tr('helpRules'),
                onTap: () => _openInfo(
                  context,
                  context.tr('helpRules'),
                  context.tr('activityGuidanceBody'),
                ),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.rate_review_outlined,
                title: context.tr('suggestions'),
                onTap: () {
                  final token = auth.token;
                  if (token == null) return;
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SuggestionPage(token: token),
                    ),
                  );
                },
              ),
              _Menu(
                icon: Icons.privacy_tip_outlined,
                title: context.tr('privacyAccount'),
                subtitle: context.tr('privacySubtitle'),
                onTap: () => _openPrivacyPolicy(context),
              ),
              _Menu(
                icon: Icons.tune_rounded,
                title: context.tr('permissionSettings'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (pageContext) => OnboardingPage(
                      review: true,
                      onChoiceChanged: (permission, enabled) async {
                        if (permission != AppPermission.notifications ||
                            auth.token == null) {
                          return;
                        }
                        if (enabled) {
                          await PushNotificationService.instance.start(
                            auth.token!,
                          );
                        } else {
                          await PushNotificationService.instance.stop(
                            auth.token,
                          );
                        }
                      },
                      onFinished: () async {
                        if (pageContext.mounted) Navigator.pop(pageContext);
                      },
                    ),
                  ),
                ),
              ),
              ExternalProcessingSettings(
                onPushChanged: (enabled) async {
                  if (auth.token == null) return;
                  if (enabled) {
                    if (!await AppPermissions.ensure(
                      context,
                      AppPermission.notifications,
                    )) {
                      return;
                    }
                    await PushNotificationService.instance.start(auth.token!);
                  } else {
                    await PushNotificationService.instance.stop(auth.token);
                  }
                },
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.language,
                title: context.tr('language'),
                subtitle:
                    languageLabels[Localizations.localeOf(
                      context,
                    ).languageCode],
                onTap: () => _showLanguagePicker(context),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.delete_forever_outlined,
                title: context.tr('deleteAccount'),
                subtitle: context.tr('deleteAccountSubtitle'),
                onTap: () => _confirmAccountDeletion(context, auth),
              ),
              const Divider(height: 1, indent: 58),
              _Menu(
                icon: Icons.logout,
                title: context.tr('logout'),
                onTap: auth.logout,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _confirmAccountDeletion(
    BuildContext context,
    AuthController auth,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.tr('deleteAccountTitle')),
        content: Text(dialogContext.tr('deleteAccountMessage')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.tr('deleteAccountConfirm')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await auth.deleteAccount();
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('deleteAccountFailed'))),
      );
    }
  }

  void _openInfo(BuildContext context, String title, String message) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ProfileInfoPage(title: title, message: message),
      ),
    );
  }
}

Future<void> _showNicknameEditor(
  BuildContext context,
  AuthController auth,
) async {
  final controller = TextEditingController(text: auth.user?.nickname ?? '');
  final formKey = GlobalKey<FormState>();
  var saving = false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(context.tr('editNickname')),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            maxLength: 30,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(labelText: context.tr('nickname')),
            validator: (value) {
              final length = value?.trim().length ?? 0;
              return length < 2 || length > 30
                  ? context.tr('nicknameLengthError')
                  : null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(dialogContext),
            child: Text(context.tr('cancel')),
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    if (formKey.currentState?.validate() != true) return;
                    setDialogState(() => saving = true);
                    try {
                      await auth.updateNickname(controller.text);
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                    } catch (error) {
                      if (dialogContext.mounted) {
                        setDialogState(() => saving = false);
                        _showMessageError(dialogContext, '$error');
                      }
                    }
                  },
            child: saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(context.tr('save')),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
}

Future<void> _openSimilarEvent(
  BuildContext context,
  String eventId, {
  String? seriesId,
}) async {
  final token = AuthScope.of(context).token;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (routeContext) => Scaffold(
        appBar: AppBar(
          title: Text(routeContext.tr('publishSimilar')),
          actions: const [_HomeAction()],
        ),
        body: CreateEventPage(
          sourceEventId: eventId,
          onCreated: (event) async {
            Navigator.of(routeContext).pop();
            if (seriesId != null && token != null && event.apiId != null) {
              try {
                await ActivitySeriesService.request(
                  '/series/$seriesId/events/${event.apiId}',
                  token: token,
                  method: 'PUT',
                );
              } catch (error) {
                if (context.mounted) _showMessageError(context, '$error');
                return;
              }
            }
            if (!context.mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(context.tr('eventCreated'))));
          },
        ),
      ),
    ),
  );
}

class _CommunityMenu extends StatelessWidget {
  const _CommunityMenu();

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: context.tr('browseCommunityMenu'),
    onSelected: (item) {
      switch (item) {
        case 'series':
          _openSeriesPage(context);
        case 'groups':
          _openGroupsPage(context);
        case 'calendar':
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ActivityCalendarPage(openEvent: _openSeriesEvent),
            ),
          );
      }
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.tr('communityMenuLabel'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const Icon(Icons.expand_more, size: 18),
        ],
      ),
    ),
    itemBuilder: (context) => [
      for (final (value, icon, label) in [
        ('series', Icons.event_repeat_outlined, 'seriesTitle'),
        ('groups', Icons.groups_outlined, 'communityGroups'),
        ('calendar', Icons.calendar_month_outlined, 'activityCalendar'),
      ])
        PopupMenuItem(
          value: value,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon),
            title: Text(context.tr(label)),
          ),
        ),
    ],
  );
}

void _openGroupsPage(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CommunityGroupsPage(
        openActivity: _openSeriesEvent,
        openPerson: _openMemberPerson,
        openChat: (context, group) => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ChatPage(
              conversation: ConversationItem(
                id: group['conversation_id'] as String,
                type: 'group',
                title: group['title'] as String,
                unreadCount: 0,
                memberCount: (group['member_count'] as num).toInt(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void _openSeriesPage(
  BuildContext context, {
  String? ownerId,
  String? seriesKey,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ActivitySeriesPage(
        ownerId: ownerId,
        seriesKey: seriesKey,
        openEvent: _openSeriesEvent,
      ),
    ),
  );
}

Future<void> _openMemberPerson(BuildContext context, String id) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PublicUserProfilePage(userId: id),
      ),
    );

Future<void> _openMemberLibrary(
  BuildContext context, {
  required bool following,
}) async {
  final token = AuthScope.of(context).token;
  if (token == null) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MemberLibraryPage(
        token: token,
        following: following,
        openPerson: _openMemberPerson,
        openActivity: _openSeriesEvent,
        activityThumbnail: (context, item) {
          final event = _eventFromApi(context, {...item, 'id': item['target']});
          return _ActivityCategoryCover(event: event, coverUrl: event.coverUrl);
        },
      ),
    ),
  );
}

Future<void> _openSeriesEvent(BuildContext context, String id) async {
  final auth = AuthScope.of(context);
  final token = auth.token;
  if (token == null) return;
  try {
    final result =
        await ActivitySeriesService.request('/events/$id', token: token)
            as SeriesRow;
    final schedules = ActivitySeriesService.rows(result['schedules']);
    final schedule = schedules
        .where((row) => row['status'] == 'scheduled')
        .firstOrNull;
    if (!context.mounted) return;
    final item = _eventFromApi(context, {
      ...result['item'] as SeriesRow,
      ...?schedule,
      'id': id,
    });
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EventDetailPage(
          event: item,
          onChanged: () {},
          onOpenMyActivities: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MyActivitiesPage(token: token),
            ),
          ),
        ),
      ),
    );
  } catch (error) {
    if (context.mounted) _showMessageError(context, '$error');
  }
}

class MyActivitiesPage extends StatefulWidget {
  const MyActivitiesPage({
    required this.token,
    this.selectSource = false,
    super.key,
  });
  final bool selectSource;
  final String token;

  @override
  State<MyActivitiesPage> createState() => _MyActivitiesPageState();
}

class _MyActivitiesPageState extends State<MyActivitiesPage> {
  bool _owned = false;
  MyActivityFilter? _filter;
  List<MyActivityFilter> _filters = MyActivityFilter.defaults;
  String get _activityState => _filter?.state ?? 'all';
  final _search = TextEditingController();
  final List<Map<String, dynamic>> _rows = [];
  Timer? _searchDebounce;
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _failed = false;
  int _generation = 0;

  Future<void> _reload() => _load(reset: true);

  Future<void> _refresh() async {
    await _reloadFilters(reloadSelection: false);
    if (mounted) await _load(reset: true, preserveRows: true);
  }

  Future<void> _reloadFilters({bool reloadSelection = true}) async {
    if (widget.selectSource) return;
    try {
      final filters = await MyActivityFilter.load();
      if (!mounted) return;
      final selected = filters
          .where(
            (filter) => filter.id == _filter?.id && filter.appliesTo(_owned),
          )
          .firstOrNull;
      final stateChanged = _activityState != (selected?.state ?? 'all');
      setState(() {
        _filters = filters;
        _filter = selected;
      });
      if (stateChanged && reloadSelection) await _reload();
    } catch (_) {
      // Keep usable status filters during an outage or an API rollout.
    }
  }

  Future<void> _load({bool reset = false, bool preserveRows = false}) async {
    if (!reset && (_loadingMore || !_hasMore)) return;
    if (reset) {
      _generation++;
      if (!preserveRows) {
        _cursor = null;
        _rows.clear();
      }
    }
    final generation = _generation;
    setState(() {
      _loading = reset && _rows.isEmpty;
      _loadingMore = true;
      _failed = false;
    });
    try {
      final page = await EventService.myActivityPage(
        widget.token,
        cursor: reset ? null : _cursor,
        query: _search.text,
        state: widget.selectSource ? 'all' : _activityState,
        owned: widget.selectSource || _owned,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        if (reset) _rows.clear();
        _rows.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _failed = true;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _reload();
    unawaited(_reloadFilters());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AdaptiveContent(child: _buildPage(context));

  Widget _buildPage(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.selectSource
            ? context.tr('createFromPrevious')
            : context.tr('myEvents'),
      ),
      actions: [
        if (!widget.selectSource)
          IconButton(
            tooltip: context.tr('recurringPlans'),
            icon: const Icon(Icons.event_repeat),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => RecurringPlansPage(
                  token: widget.token,
                  openEvent: _openSeriesEvent,
                ),
              ),
            ),
          ),
        const _HomeAction(),
      ],
    ),
    body: Column(
      children: [
        if (!widget.selectSource)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DefaultTabController(
                  length: 2,
                  initialIndex: _owned ? 1 : 0,
                  child: TabBar(
                    labelStyle: const TextStyle(fontWeight: FontWeight.w800),
                    tabs: [
                      Tab(text: context.tr('myActivityJoined')),
                      Tab(text: context.tr('myActivityHosted')),
                    ],
                    onTap: (index) {
                      final owned = index == 1;
                      if (owned == _owned) return;
                      _owned = owned;
                      if (_filter?.appliesTo(owned) == false) _filter = null;
                      _reload();
                    },
                  ),
                ),
                if (_filters.any((filter) => filter.appliesTo(_owned))) ...[
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final filter in _filters.where(
                          (filter) => filter.appliesTo(_owned),
                        ))
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 8),
                            child: FilterChip(
                              label: Text(filter.label(context)),
                              showCheckmark: false,
                              selected: _filter?.id == filter.id,
                              onSelected: (selected) {
                                _filter = selected ? filter : null;
                                _reload();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: TextField(
            controller: _search,
            maxLength: 100,
            decoration: InputDecoration(
              labelText: context.tr('myActivitySearch'),
              prefixIcon: const Icon(Icons.search),
              counterText: '',
            ),
            onChanged: (_) {
              _searchDebounce?.cancel();
              _searchDebounce = Timer(
                const Duration(milliseconds: 350),
                _reload,
              );
            },
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _failed && _rows.isEmpty
              ? LoadFailure(onRetry: _reload)
              : widget.selectSource
              ? _activityList(
                  _rows,
                  context.tr('noPreviousEvents'),
                  storageKey: 'organized',
                  isOrganizer: true,
                )
              : _activityList(
                  _rows,
                  context.tr('myActivityEmpty'),
                  storageKey: '$_owned:$_activityState',
                ),
        ),
      ],
    ),
  );

  Widget _activityList(
    List<Map<String, dynamic>> rows,
    String emptyText, {
    required String storageKey,
    bool isOrganizer = false,
  }) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.extentAfter < 400 && !_failed) _load();
          return false;
        },
        child: ListView.separated(
          key: PageStorageKey('$storageKey:${_search.text}'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          itemCount: rows.isEmpty
              ? 1
              : rows.length + (_hasMore || _failed ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            if (rows.isEmpty && !_hasMore && !_failed) {
              return Center(child: Text(emptyText));
            }
            if (index >= rows.length) {
              if (_loadingMore) {
                return const Center(child: CircularProgressIndicator());
              }
              return Center(
                child: TextButton(
                  onPressed: _failed ? _refresh : _load,
                  child: Text(
                    context.tr(_failed ? 'refresh' : 'myActivityLoadMore'),
                  ),
                ),
              );
            }
            final row = rows[index];
            final organizedByMe =
                isOrganizer || row['member_role'] == 'organizer';
            final startsAt = DateTime.tryParse(
              '${row['starts_at']}',
            )?.toLocal();
            final endsAt = DateTime.tryParse('${row['ends_at']}');
            final isPast =
                row['event_status'] == 'completed' ||
                (endsAt != null && !endsAt.isAfter(DateTime.now()));
            final cancelled = row['event_status'] == 'cancelled';
            final price = (row['price_amount'] as num?)?.toInt() ?? 0;
            final event = _eventFromApi(context, row);
            return Card(
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: .10,
                        child: _ActivityCategoryCover(
                          event: event,
                          coverUrl: event.coverUrl,
                        ),
                      ),
                    ),
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.all(14),
                    leading: CircleAvatar(
                      backgroundColor: _mint,
                      child: EmojiPicture(
                        '${row['category_icon'] ?? '✨'}',
                        url: row['category_icon_url'] as String?,
                      ),
                    ),
                    title: Text(
                      activityText(
                        context,
                        row,
                        'title',
                        '${row['title'] ?? ''}',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (cancelled || isPast)
                          Chip(
                            avatar: Icon(
                              cancelled
                                  ? Icons.cancel_outlined
                                  : Icons.event_available_outlined,
                              color: cancelled
                                  ? Colors.red.shade900
                                  : Colors.blueGrey.shade900,
                              size: 16,
                            ),
                            label: Text(
                              context.tr(
                                cancelled ? 'eventCancelled' : 'pastActivity',
                              ),
                              style: TextStyle(
                                color: cancelled
                                    ? Colors.red.shade900
                                    : Colors.blueGrey.shade900,
                              ),
                            ),
                            backgroundColor: cancelled
                                ? Colors.red.shade50
                                : Colors.blueGrey.shade50,
                            visualDensity: VisualDensity.compact,
                          ),
                        ActivityListTags(
                          data: row,
                          category: row['category_name'] as String? ?? '',
                          owned: organizedByMe,
                        ),
                        Text(
                          '${_activityArea(row, Localizations.localeOf(context).languageCode)}\n'
                          '${_formatActivityDate(startsAt)} · ${activityPrice(context, price)}',
                        ),
                      ],
                    ),
                    isThreeLine: true,
                    trailing: organizedByMe && !widget.selectSource
                        ? TextButton(
                            onPressed: () => _openManagement(row),
                            child: Text(context.tr('activityManagement')),
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: () async {
                      if (widget.selectSource) {
                        Navigator.of(context).pop('${row['id']}');
                        return;
                      }
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => EventDetailPage(
                            event: event,
                            onChanged: () {},
                            onOpenMyActivities: () => _openManagement(row),
                          ),
                        ),
                      );
                      if (mounted) {
                        _reload();
                      }
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openManagement(Map<String, dynamic> row) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _MyActivityRecordPage(
          activity: row,
          token: widget.token,
          isOrganizer: true,
        ),
      ),
    );
    if (mounted) {
      _reload();
    }
  }

  String _formatActivityDate(DateTime? value) {
    if (value == null) return '时间待定';
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} ${two(value.hour)}:${two(value.minute)}';
  }
}

class _MyActivityRecordPage extends StatefulWidget {
  const _MyActivityRecordPage({
    required this.activity,
    required this.token,
    required this.isOrganizer,
  });
  final Map<String, dynamic> activity;
  final String token;
  final bool isOrganizer;

  @override
  State<_MyActivityRecordPage> createState() => _MyActivityRecordPageState();
}

class _MyActivityRecordPageState extends State<_MyActivityRecordPage> {
  late final Map<String, dynamic> activity = Map.of(widget.activity);
  String get token => widget.token;
  bool get isOrganizer => widget.isOrganizer;
  bool get activityEnded {
    final endsAt = DateTime.tryParse('${activity['ends_at'] ?? ''}')?.toLocal();
    return activity['event_status'] == 'completed' ||
        (endsAt != null && !endsAt.isAfter(DateTime.now()));
  }

  Future<void> _cancel() async {
    final reason = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          CancelEventDialog(token: token, eventId: '${activity['id']}'),
    );
    if (!mounted || reason == null) return;
    setState(() {
      activity['event_status'] = 'cancelled';
      activity['cancellation_reason'] = reason;
    });
  }

  @override
  Widget build(BuildContext context) {
    final price = (activity['price_amount'] as num?)?.toInt() ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(isOrganizer ? context.tr('activityManagement') : '活动记录'),
        actions: const [_HomeAction()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            activityText(
              context,
              activity,
              'title',
              '${activity['title'] ?? ''}',
            ),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 18),
          _InfoBox(
            text: activityText(
              context,
              activity,
              'description',
              '${activity['description'] ?? ''}',
            ),
          ),
          const SizedBox(height: 18),
          ListTile(
            leading: const Icon(Icons.location_on_outlined),
            title: const Text('活动区域'),
            subtitle: Text(
              _activityArea(
                activity,
                Localizations.localeOf(context).languageCode,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.payments_outlined),
            title: const Text('预计人均费用'),
            subtitle: Text(
              price == 0 ? '免费' : '₩${formatThousands(price)}/人，线下自行结算',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.verified_outlined),
            title: const Text('活动状态'),
            subtitle: Text(
              '${activity['event_status'] == 'cancelled' ? context.tr('eventCancelled') : activity['event_status']} · 报名状态 ${activity['membership_status']}',
            ),
          ),
          if (activity['event_status'] == 'cancelled')
            EventCancellationNotice(
              reason: '${activity['cancellation_reason'] ?? ''}',
            ),
          if (isOrganizer) ...[
            _EventCoverReviewCard(
              token: token,
              eventId: '${activity['id']}',
              coverMediaId: activity['cover_media_id']?.toString(),
              status: activity['cover_review_status']?.toString(),
              reason: activity['cover_review_reason']?.toString(),
              onSubmitted: (coverMediaId) => setState(() {
                activity['cover_media_id'] = coverMediaId;
                activity['cover_review_status'] = 'pending';
                activity['cover_review_reason'] = null;
              }),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (activityEnded || activity['event_status'] == 'cancelled')
                  FeedbackActionCard(
                    icon: Icons.copy_outlined,
                    label: context.tr('publishSimilar'),
                    onTap: () =>
                        _openSimilarEvent(context, '${activity['id']}'),
                  ),
                if (activity['event_status'] != 'cancelled' && !activityEnded)
                  FeedbackActionCard(
                    icon: Icons.event_busy_outlined,
                    label: context.tr('cancelEvent'),
                    color: Theme.of(context).colorScheme.error,
                    onTap: _cancel,
                  ),
              ],
            ),
            if (activity['event_status'] != 'cancelled' && !activityEnded) ...[
              const Divider(height: 34),
              _OrganizerApplications(
                token: token,
                eventId: '${activity['id']}',
              ),
            ],
          ] else if (activityEnded &&
              activity['event_status'] != 'cancelled') ...[
            FeedbackActionGrid(
              token: token,
              eventId: '${activity['id']}',
              targetType: 'activity',
            ),
          ],
        ],
      ),
    );
  }
}

class _EventCoverReviewCard extends StatefulWidget {
  const _EventCoverReviewCard({
    required this.token,
    required this.eventId,
    required this.onSubmitted,
    this.coverMediaId,
    this.status,
    this.reason,
  });
  final String token;
  final String eventId;
  final String? coverMediaId;
  final String? status;
  final String? reason;
  final ValueChanged<String> onSubmitted;
  @override
  State<_EventCoverReviewCard> createState() => _EventCoverReviewCardState();
}

class _EventCoverReviewCardState extends State<_EventCoverReviewCard> {
  Uint8List? _bytes;
  bool _busy = false;

  Future<void> _choose() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final source = await _chooseImageSource(context);
      if (source == null || !mounted) return;
      if (!await AppPermissions.ensureImage(context, source) || !mounted) {
        return;
      }
      final picked = await ImagePicker().pickImage(
        requestFullMetadata: false,
        source: source,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 92,
      );
      if (picked == null || !mounted) return;
      await validatePickedImage(
        picked,
        allowHeic: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS,
      );
      if (!mounted) return;
      final webLayout = webCropperLayout(context);
      final cropped = await ImageCropper().cropImage(
        sourcePath: picked.path,
        aspectRatio: const CropAspectRatio(ratioX: 4, ratioY: 3),
        compressFormat: ImageCompressFormat.jpg,
        compressQuality: 90,
        maxWidth: 1600,
        maxHeight: 1200,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: context.tr('eventCoverCrop'),
            toolbarColor: _green,
            toolbarWidgetColor: Colors.white,
            lockAspectRatio: true,
          ),
          IOSUiSettings(
            title: context.tr('eventCoverCrop'),
            aspectRatioLockEnabled: true,
            resetAspectRatioEnabled: false,
          ),
          WebUiSettings(
            context: context,
            presentStyle: webLayout.presentStyle,
            viewwMode: WebViewMode.mode_1,
            guides: true,
            rotatable: true,
            size: webLayout.size,
          ),
        ],
      );
      if (cropped == null || !mounted) return;
      final prepared = prepareEventCover(await cropped.readAsBytes());
      if (mounted) setState(() => _bytes = prepared);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException
                  ? context.tr(error.message)
                  : context.tr('largePhotoProcessingFailed'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final bytes = _bytes;
    if (bytes == null || _busy) return;
    setState(() => _busy = true);
    String? uploadedId;
    try {
      final uploaded = await EventService.uploadCover(widget.token, bytes);
      uploadedId = uploaded.id;
      await EventService.replaceCover(
        widget.token,
        widget.eventId,
        uploaded.id,
      );
      if (!mounted) return;
      widget.onSubmitted(uploaded.id);
      setState(() => _bytes = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('eventCoverResubmitted'))),
      );
    } catch (error) {
      if (uploadedId != null) {
        try {
          await EventService.deleteCover(widget.token, uploadedId);
        } catch (_) {}
      }
      if (mounted) _showMessageError(context, '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.coverMediaId == null
        ? 'none'
        : widget.status ?? 'pending';
    final rejected = status == 'rejected';
    final icon = rejected
        ? Icons.error_outline_rounded
        : status == 'approved'
        ? Icons.check_circle_outline_rounded
        : status == 'pending'
        ? Icons.schedule_rounded
        : Icons.add_photo_alternate_outlined;
    final titleKey = switch (status) {
      'approved' => 'eventCoverApproved',
      'rejected' => 'eventCoverRejected',
      'pending' => 'eventCoverPending',
      _ => 'eventCoverMissing',
    };
    return Card(
      color: rejected
          ? Theme.of(context).colorScheme.errorContainer
          : status == 'approved'
          ? _mint
          : _cream,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.tr(titleKey),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            if (rejected && (widget.reason?.trim().isNotEmpty ?? false)) ...[
              const SizedBox(height: 8),
              Text('${context.tr('eventCoverRejectReason')}：${widget.reason}'),
            ],
            if (_bytes != null) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Image.memory(_bytes!, fit: BoxFit.cover),
                ),
              ),
            ],
            if (rejected || status == 'none' || _bytes != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _choose,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(
                      context.tr(
                        _bytes == null
                            ? 'eventCoverUploadReplacement'
                            : 'eventCoverReplace',
                      ),
                    ),
                  ),
                  if (_bytes != null)
                    FilledButton.icon(
                      onPressed: _busy ? null : _submit,
                      icon: _busy
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.upload_rounded),
                      label: Text(context.tr('eventCoverSubmitReview')),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OrganizerApplications extends StatefulWidget {
  const _OrganizerApplications({required this.token, required this.eventId});

  final String token;
  final String eventId;

  @override
  State<_OrganizerApplications> createState() => _OrganizerApplicationsState();
}

class _OrganizerApplicationsState extends State<_OrganizerApplications> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  final Set<String> _processing = {};

  Future<List<Map<String, dynamic>>> _load() =>
      EventService.applications(widget.token, widget.eventId);

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snapshot) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  context.tr('applications'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Spacer(),
                IconButton(
                  tooltip: context.tr('refresh'),
                  onPressed: snapshot.connectionState == ConnectionState.waiting
                      ? null
                      : _reload,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!snapshot.hasData &&
                snapshot.connectionState == ConnectionState.waiting)
              const Center(child: CircularProgressIndicator())
            else if (snapshot.hasError)
              LoadFailure(onRetry: _reload)
            else if ((snapshot.data ?? const []).isEmpty)
              _InfoBox(text: context.tr('noPendingApplications'))
            else
              ...(snapshot.data ?? const <Map<String, dynamic>>[]).map(
                _applicationCard,
              ),
          ],
        );
      },
    );
  }

  Widget _applicationCard(Map<String, dynamic> application) {
    final userId = '${application['user_id']}';
    final processing = _processing.contains(userId);
    final partySize = (application['party_size'] as num?)?.toInt() ?? 1;
    final note = '${application['application_note'] ?? ''}'.trim();
    final trustScore = application['trust_score'] ?? 0;
    final nickname = '${application['nickname'] ?? context.tr('applicant')}';
    final createdAt = DateTime.tryParse(
      '${application['created_at'] ?? ''}',
    )?.toLocal();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _openPublicProfile(
                    context,
                    userId,
                    eventId: widget.eventId,
                  ),
                  child: UserAvatarImage(
                    nickname: nickname,
                    avatarUrl: application['avatar_url'] as String?,
                    radius: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: () => _openPublicProfile(
                      context,
                      userId,
                      eventId: widget.eventId,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nickname,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${context.tr('partySize')}: $partySize · '
                          '${context.tr('trust')}: $trustScore',
                        ),
                        Text.rich(
                          TextSpan(
                            children: [
                              const WidgetSpan(
                                child: EmojiPicture('❤', size: 16),
                              ),
                              TextSpan(
                                text: " ${application['like_count'] ?? 0}",
                              ),
                            ],
                          ),
                          style: const TextStyle(
                            color: Colors.pink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (application['member_risk_tag'] != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: _RiskPill(
                              text: feedbackTagLabel(
                                context,
                                '${application['member_risk_tag']}',
                              ),
                            ),
                          ),
                        if (createdAt != null)
                          Text(
                            '申请时间：${_notificationTime(createdAt)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.black38),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${context.tr('applicationNote')}: '
              '${note.isEmpty ? '未填写' : note}',
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: processing
                        ? null
                        : () => _decide(application, approve: false),
                    child: Text(context.tr('reject')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: processing
                        ? null
                        : () => _decide(application, approve: true),
                    child: processing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(context.tr('approve')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _decide(
    Map<String, dynamic> application, {
    required bool approve,
  }) async {
    final userId = '${application['user_id']}';
    String? reason;
    if (!approve) {
      reason = await _requestRejectionReason();
      if (reason == null) return;
    }
    setState(() => _processing.add(userId));
    try {
      if (approve) {
        await EventService.approveApplication(
          widget.token,
          widget.eventId,
          userId,
        );
      } else {
        await EventService.rejectApplication(
          widget.token,
          widget.eventId,
          userId,
          reason!,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('applicationUpdated'))));
      _reload();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _processing.remove(userId));
    }
  }

  Future<String?> _requestRejectionReason() async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('rejectionReason')),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: context.tr('rejectionReasonHint'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.tr('cancel')),
          ),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.length >= 2) Navigator.pop(dialogContext, value);
            },
            child: Text(context.tr('confirmReject')),
          ),
        ],
      ),
    );
    controller.dispose();
    return reason;
  }
}

class _ProfileInfoPage extends StatelessWidget {
  const _ProfileInfoPage({required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: const [_HomeAction()]),
    body: Padding(
      padding: const EdgeInsets.all(20),
      child: _InfoBox(text: message),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        value,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
      ),
      Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
    ],
  );
}

Future<void> _showLanguagePicker(BuildContext context) async {
  final current = Localizations.localeOf(context).languageCode;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                context.tr('languageTitle'),
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            for (final entry in languageLabels.entries)
              ListTile(
                title: Text(entry.value),
                trailing: entry.key == current
                    ? const Icon(Icons.check_circle, color: _green)
                    : null,
                onTap: () {
                  AppLocaleScope.of(context).onChanged(Locale(entry.key));
                  Navigator.pop(sheetContext);
                },
              ),
          ],
        ),
      ),
    ),
  );
}

class _Menu extends StatelessWidget {
  const _Menu({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    leading: Icon(icon, color: _green),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: const Icon(Icons.chevron_right),
  );
}
