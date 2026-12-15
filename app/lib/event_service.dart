import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'session_transport.dart';
import 'package:http_parser/http_parser.dart' as parser;
import 'feedback_model.dart';
import 'l10n.dart';

const _apiBase = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://api.damumu.com/api/v1',
);

class EventServiceException implements Exception {
  const EventServiceException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

Map<String, dynamic> _decodeResponse(
  http.Response response,
  String fallbackMessage,
) {
  if (response.bodyBytes.isEmpty) {
    throw EventServiceException(fallbackMessage);
  }

  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    throw EventServiceException(fallbackMessage);
  }

  if (decoded is! Map) {
    throw EventServiceException(fallbackMessage);
  }
  final envelope = decoded.cast<String, dynamic>();
  if (response.statusCode < 200 || response.statusCode >= 300) {
    final error = envelope['error'];
    final message = error is Map ? error['message'] : null;
    final code = error is Map ? error['code'] : null;
    throw EventServiceException(
      message is String &&
              message.trim().isNotEmpty &&
              !_looksTechnical(message)
          ? message
          : fallbackMessage,
      code: code is String ? code : null,
    );
  }
  return envelope;
}

bool _looksTechnical(String message) {
  final normalized = message.toLowerCase();
  return normalized.contains('npgsql') ||
      normalized.contains('syntaxerror') ||
      normalized.contains('formatexception') ||
      normalized.contains('sqlstate') ||
      normalized.contains('stack trace') ||
      normalized.contains('exception:') ||
      normalized.contains('is not valid json');
}

class AdministrativeRegion {
  const AdministrativeRegion({
    required this.code,
    required this.level,
    required this.nameZhCn,
    required this.nameKoKr,
    required this.nameEnUs,
    this.parentCode,
  });

  final String code;
  final String? parentCode;
  final int level;
  final String nameZhCn;
  final String nameKoKr;
  final String nameEnUs;

  String displayName(String languageCode) {
    final zh = nameZhCn.trim();
    final candidates = switch (languageCode) {
      'ko' => [nameKoKr, nameEnUs, zh],
      'en' => [nameEnUs, nameKoKr, zh],
      _ => [if (!RegExp(r'[가-힣]').hasMatch(zh)) zh, nameKoKr, nameEnUs, zh],
    };
    for (final candidate in candidates) {
      final name = candidate.trim();
      if (name.isNotEmpty && name.toUpperCase() != code.toUpperCase()) {
        return name;
      }
    }
    return appTranslation(languageCode, 'unnamedArea');
  }

  factory AdministrativeRegion.fromJson(Map<String, dynamic> json) =>
      AdministrativeRegion(
        code: json['code'] as String,
        parentCode: json['parent_code'] as String?,
        level: json['level'] as int,
        nameZhCn: json['name_zh_cn'] as String,
        nameKoKr: json['name_ko_kr'] as String? ?? '',
        nameEnUs: json['name_en_us'] as String? ?? '',
      );
}

List<AdministrativeRegion> administrativeRegionPath(
  List<AdministrativeRegion> regions,
  String? cityCode,
  String? districtCode,
) {
  final city = regions
      .where((region) => region.code == cityCode && region.level == 1)
      .firstOrNull;
  if (city == null) return [];
  final selected = regions
      .where((region) => region.code == districtCode)
      .firstOrNull;
  if (selected == null) return [city];
  final district = selected.level == 3
      ? regions
            .where((region) => region.code == selected.parentCode)
            .firstOrNull
      : selected;
  if (district?.level != 2 || district?.parentCode != city.code) return [city];
  return [city, district!, if (selected.level == 3) selected];
}

String regionNameWithoutParent(String name, String parent) =>
    parent.isNotEmpty && name.startsWith('$parent ')
    ? name.substring(parent.length).trimLeft()
    : name;

String administrativeRegionLabel(
  List<AdministrativeRegion> path,
  String language,
) {
  final names = path.map((region) => region.displayName(language)).toList();
  if (path.isNotEmpty && path.last.level == 3 && names.length >= 2) {
    names[names.length - 1] = regionNameWithoutParent(
      names.last,
      names[names.length - 2],
    );
  }
  return names.join(' · ');
}

class RegionService {
  static Future<List<AdministrativeRegion>> resolve({
    required http.Client client,
    required double latitude,
    required double longitude,
  }) async {
    final response = await client
        .post(
          Uri.parse('$_apiBase/regions/resolve'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'latitude': latitude, 'longitude': longitude}),
        )
        .timeout(const Duration(seconds: 4));
    return _regionsFromResponse(response);
  }

  static Future<List<AdministrativeRegion>> load() async {
    final response = await SessionTransport.client
        .get(Uri.parse('$_apiBase/regions'))
        .timeout(const Duration(seconds: 8));
    return _regionsFromResponse(response);
  }

  static List<AdministrativeRegion> _regionsFromResponse(
    http.Response response,
  ) {
    final decoded = _decodeResponse(response, '地区暂时无法加载，请稍后再试');
    return (decoded['data'] as List)
        .map(
          (item) => AdministrativeRegion.fromJson(item as Map<String, dynamic>),
        )
        .toList();
  }
}

class ActivityPage {
  const ActivityPage({
    required this.items,
    required this.nextCursor,
    required this.hasMore,
    this.totalCount,
  });
  final List<Map<String, dynamic>> items;
  final String? nextCursor;
  final bool hasMore;
  final int? totalCount;
}

class EventDetailData {
  const EventDetailData({
    required this.item,
    required this.members,
    this.feedback,
  });
  final Map<String, dynamic> item;
  final List<Map<String, dynamic>> members;
  final FeedbackEligibilityData? feedback;
}

class EventService {
  static Future<void> cancelEvent(
    String token,
    String eventId,
    String reason,
  ) async {
    final response = await SessionTransport.client
        .post(
          Uri.parse('$_apiBase/events/$eventId/cancel'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'reason': reason}),
        )
        .timeout(const Duration(seconds: 10));
    _decodeResponse(response, '取消活动没有成功，请稍后再试');
  }

  static Future<({String id, String url})> uploadCover(
    String token,
    Uint8List bytes,
  ) async {
    final request =
        http.MultipartRequest('POST', Uri.parse('$_apiBase/events/covers'))
          ..headers['Authorization'] = 'Bearer $token'
          ..files.add(
            http.MultipartFile.fromBytes(
              'cover',
              bytes,
              filename: 'cover.jpg',
              contentType: parser.MediaType('image', 'jpeg'),
            ),
          );
    final streamed = await SessionTransport.client
        .send(request)
        .timeout(const Duration(seconds: 20));
    final response = await http.Response.fromStream(streamed);
    final data = _decodeResponse(response, '图片上传失败，请稍后再试')['data'] as Map;
    return (
      id: data['coverMediaId'] as String,
      url: data['coverUrl'] as String,
    );
  }

  static Future<void> deleteCover(String token, String id) async {
    await SessionTransport.client
        .delete(
          Uri.parse('$_apiBase/events/covers/$id'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
  }

  static Future<Map<String, dynamic>> replaceCover(
    String token,
    String eventId,
    String coverMediaId,
  ) async {
    final response = await SessionTransport.client
        .put(
          Uri.parse('$_apiBase/events/$eventId/cover'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'coverMediaId': coverMediaId}),
        )
        .timeout(const Duration(seconds: 10));
    final data = _decodeResponse(response, '图片提交失败，请稍后再试')['data'];
    return (data as Map).cast<String, dynamic>();
  }

  static Future<Map<String, dynamic>> detail(
    String token,
    String eventId,
  ) async => (await detailData(token, eventId)).item;

  static Future<EventDetailData> detailData(
    String token,
    String eventId,
  ) async {
    final response = await SessionTransport.client
        .get(
          Uri.parse('$_apiBase/events/$eventId'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    final data = _decodeResponse(response, '活动暂时无法加载，请稍后再试')['data'];
    final members = data['members'];
    return EventDetailData(
      item: (data['item'] as Map).cast<String, dynamic>(),
      members: (members is List ? members : const <dynamic>[])
          .map((item) => (item as Map).cast<String, dynamic>())
          .toList(),
      feedback: data['feedback'] is Map
          ? FeedbackEligibilityData.fromJson(
              (data['feedback'] as Map).cast<String, dynamic>(),
            )
          : null,
    );
  }

  static Future<Map<String, dynamic>> publicProfile(
    String userId, {
    String? token,
    String? eventId,
  }) async {
    final response = await SessionTransport.client
        .get(
          Uri.parse('$_apiBase/users/$userId/public-profile').replace(
            queryParameters: eventId == null ? null : {'eventId': eventId},
          ),
          headers: token == null ? null : {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    return (_decodeResponse(response, '用户信息暂时无法加载')['data'] as Map)
        .cast<String, dynamic>();
  }

  static Future<FeedbackEligibilityData> feedbackEligibility(
    String token,
    String eventId,
    String targetType, {
    String? targetUserId,
  }) async {
    final query = <String, String>{
      'eventId': eventId,
      'targetType': targetType,
    };
    if (targetUserId != null) query['targetUserId'] = targetUserId;
    final response = await SessionTransport.client
        .get(
          Uri.parse(
            '$_apiBase/feedback/eligibility',
          ).replace(queryParameters: query),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    final data = (_decodeResponse(response, '评价状态加载失败')['data'] as Map)
        .cast<String, dynamic>();
    return FeedbackEligibilityData.fromJson(data);
  }

  static Future<void> submitFeedback(
    String token, {
    required String eventId,
    required String targetType,
    String? targetUserId,
    required String feedbackType,
    required String tagCode,
    String? description,
  }) async {
    final response = await SessionTransport.client
        .post(
          Uri.parse('$_apiBase/feedback'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'eventId': eventId,
            'targetType': targetType,
            'targetUserId': targetUserId,
            'feedbackType': feedbackType,
            'tagCode': tagCode,
            'description': description,
          }),
        )
        .timeout(const Duration(seconds: 10));
    _decodeResponse(response, '评价提交失败，请稍后再试');
  }

  static Future<Map<String, dynamic>> join(
    String token,
    String eventId, {
    int partySize = 1,
    String? note,
  }) async {
    final response = await SessionTransport.client
        .post(
          Uri.parse('$_apiBase/events/$eventId/join'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'partySize': partySize,
            'note': note?.trim().isEmpty == true ? null : note?.trim(),
            'shareContact': false,
          }),
        )
        .timeout(const Duration(seconds: 10));
    return (_decodeResponse(response, '报名没有成功，请稍后再试')['data'] as Map)
        .cast<String, dynamic>();
  }

  static Future<void> leave(String token, String eventId) async {
    final response = await SessionTransport.client
        .post(
          Uri.parse('$_apiBase/events/$eventId/leave'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    _decodeResponse(response, '退出活动没有成功，请稍后再试');
  }

  static Future<ActivityPage> recommendations({
    double? latitude,
    double? longitude,
    String? city,
    String? district,
    required int limit,
    String? cursor,
  }) => list(
    latitude: latitude,
    longitude: longitude,
    city: city,
    district: district,
    limit: limit,
    cursor: cursor,
    recommended: true,
  );

  static Future<ActivityPage> list({
    double? latitude,
    double? longitude,
    String? city,
    String? district,
    String? categoryId,
    DateTime? from,
    DateTime? to,
    int radiusMeters = 10000,
    int limit = 20,
    String? cursor,
    bool recommended = false,
    bool startingSoon = false,
    String? followingToken,
  }) async {
    final query = <String, String>{
      'limit': limit.toString(),
      'cursor': ?cursor,
      'categoryId': ?categoryId,
      'from': ?from?.toUtc().toIso8601String(),
      'to': ?to?.toUtc().toIso8601String(),
      if (startingSoon)
        'sort': 'soonest'
      else if (recommended)
        'sort': 'recommended',
      if (followingToken != null) 'following': 'true',
    };
    if (latitude != null && longitude != null) {
      query.addAll({
        'latitude': latitude.toString(),
        'longitude': longitude.toString(),
        'radiusMeters': radiusMeters.toString(),
      });
    }
    if (city != null && city.isNotEmpty) query['city'] = city;
    if (district != null && district.isNotEmpty) query['district'] = district;
    final response = await SessionTransport.client
        .get(
          Uri.parse('$_apiBase/activities').replace(queryParameters: query),
          headers: followingToken == null
              ? null
              : {'Authorization': 'Bearer $followingToken'},
        )
        .timeout(const Duration(seconds: 10));
    final decoded = _decodeResponse(response, '活动暂时无法加载，请稍后再试');
    final data = decoded['data'];
    if (data is! Map ||
        data['items'] is! List ||
        data['hasMore'] is! bool ||
        (data['nextCursor'] != null && data['nextCursor'] is! String) ||
        (data['hasMore'] == true &&
            (data['nextCursor'] == null ||
                (data['nextCursor'] as String).isEmpty ||
                data['nextCursor'] == cursor ||
                (data['items'] as List).isEmpty))) {
      throw const EventServiceException('活动暂时无法加载，请稍后再试');
    }
    return ActivityPage(
      totalCount: (data['totalCount'] as num?)?.toInt(),
      items: (data['items'] as List)
          .map((item) => (item as Map).cast<String, dynamic>())
          .toList(),
      nextCursor: data['nextCursor'] as String?,
      hasMore: data['hasMore'] as bool,
    );
  }

  static Future<ActivityPage> myActivityPage(
    String token, {
    String? cursor,
    String query = '',
    String state = 'all',
    bool? owned,
    bool confirmedOnly = false,
  }) async {
    final uri = Uri.parse('$_apiBase/me/activities').replace(
      queryParameters: {
        'limit': '20',
        'eventState': state,
        if (cursor != null) 'cursor': cursor,
        if (query.trim().isNotEmpty) 'q': query.trim(),
        if (owned != null) 'owned': '$owned',
        if (confirmedOnly) 'confirmedOnly': 'true',
      },
    );
    final response = await SessionTransport.client
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 10));
    final data =
        _decodeResponse(response, '我的活动暂时无法加载，请稍后再试')['data']
            as Map<String, dynamic>;
    return ActivityPage(
      items: (data['items'] as List)
          .map((item) => (item as Map).cast<String, dynamic>())
          .toList(),
      nextCursor: data['nextCursor'] as String?,
      hasMore: data['hasMore'] == true,
    );
  }

  static Future<List<Map<String, dynamic>>> myActivities(String token) async {
    final response = await SessionTransport.client
        .get(
          Uri.parse('$_apiBase/me/activities'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    final decoded = _decodeResponse(response, '我的活动暂时无法加载，请稍后再试');
    return (decoded['data'] as List)
        .map((item) => (item as Map).cast<String, dynamic>())
        .toList();
  }

  static Future<List<Map<String, dynamic>>> applications(
    String token,
    String eventId,
  ) async {
    final response = await SessionTransport.client
        .get(
          Uri.parse('$_apiBase/events/$eventId/members?status=applied'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    return _listResponse(response, '申请列表加载失败');
  }

  static Future<void> approveApplication(
    String token,
    String eventId,
    String userId,
  ) async {
    await _memberDecision(token, eventId, userId, 'approve');
  }

  static Future<void> rejectApplication(
    String token,
    String eventId,
    String userId,
    String reason,
  ) async {
    await _memberDecision(
      token,
      eventId,
      userId,
      'reject',
      body: {'reason': reason},
    );
  }

  static Future<void> _memberDecision(
    String token,
    String eventId,
    String userId,
    String action, {
    Map<String, dynamic>? body,
  }) async {
    final response = await SessionTransport.client
        .post(
          Uri.parse('$_apiBase/events/$eventId/members/$userId/$action'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body ?? const <String, dynamic>{}),
        )
        .timeout(const Duration(seconds: 10));
    _decodeResponse(response, '操作没有成功，请稍后再试');
  }

  static List<Map<String, dynamic>> _listResponse(
    http.Response response,
    String fallbackMessage,
  ) {
    final decoded = _decodeResponse(response, fallbackMessage);
    return (decoded['data'] as List)
        .map((item) => (item as Map).cast<String, dynamic>())
        .toList();
  }

  static Future<
    ({String id, bool beginnerFriendly, bool beginnerFriendlyVerified})
  >
  create({
    required String token,
    required String categoryId,
    required String title,
    required String description,
    required String cityCode,
    required String districtCode,
    required DateTime startsAt,
    required DateTime endsAt,
    required int capacity,
    required int priceMin,
    required int? priceMax,
    int? minAge,
    int? maxAge,
    required bool approvalRequired,
    required bool beginnerFriendly,
    String? meetingPoint,
    String? customSubcategory,
    String? coverMediaId,
    String? repeatFrequency,
    int? repeatCount,
    DateTime? repeatUntil,
    List<String>? repeatDates,
    bool appRecurrence = false,
  }) async {
    final response = await SessionTransport.client
        .post(
          Uri.parse(
            appRecurrence
                ? '$_apiBase/app/events/recurring'
                : '$_apiBase/events',
          ),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'categoryId': categoryId,
            if (customSubcategory != null)
              'customSubcategory': customSubcategory.trim(),
            'coverMediaId': ?coverMediaId,
            'title': title,
            'description': description,
            'cityCode': cityCode,
            'districtCode': districtCode,
            'startsAt': startsAt.toUtc().toIso8601String(),
            'endsAt': endsAt.toUtc().toIso8601String(),
            'minParticipants': 2,
            'capacity': capacity,
            'approvalMode': approvalRequired ? 'manual' : 'automatic',
            'repeatFrequency': repeatFrequency,
            'repeatCount': repeatCount,
            'repeatUntil': repeatUntil?.toUtc().toIso8601String(),
            'repeatDates': ?repeatDates,
            'beginnerFriendly': beginnerFriendly,
            'visibility': 'public',
            'minAge': minAge,
            'maxAge': maxAge,
            'priceMin': priceMin,
            'priceMax': priceMax,
            'priceCurrency': 'KRW',
            'languageCodes': ['zh-CN'],
            if (meetingPoint != null && meetingPoint.trim().isNotEmpty)
              'place': {
                'name': meetingPoint.trim(),
                'addressPublic': meetingPoint.trim(),
                'latitude': null,
                'longitude': null,
              },
          }),
        )
        .timeout(const Duration(seconds: 12));
    final decoded = _decodeResponse(response, '活动发布没有成功，请稍后再试');
    final data = decoded['data'] as Map<String, dynamic>;
    return (
      id: data['id'] as String,
      beginnerFriendly: data['beginnerFriendly'] == true,
      beginnerFriendlyVerified: data['beginnerFriendlyVerified'] == true,
    );
  }

  static Future<Map<String, dynamic>> updateParticipationSettings({
    required String token,
    required String eventId,
    required int rowVersion,
    required int priceMin,
    required int? priceMax,
    required int? minAge,
    required int? maxAge,
  }) async {
    final response = await SessionTransport.client
        .patch(
          Uri.parse('$_apiBase/events/$eventId'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'rowVersion': rowVersion,
            'updateAgeRange': true,
            'minAge': minAge,
            'maxAge': maxAge,
            'updatePriceRange': true,
            'priceMin': priceMin,
            'priceMax': priceMax,
          }),
        )
        .timeout(const Duration(seconds: 10));
    return (_decodeResponse(response, '活动设置没有保存，请稍后再试')['data'] as Map)
        .cast<String, dynamic>();
  }
}
