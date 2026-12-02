import 'dart:convert';
import 'privacy_retention.dart';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'session_transport.dart';
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _apiBase = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://api.damumu.com/api/v1',
);

class SocialServiceException implements Exception {
  const SocialServiceException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ConversationItem {
  const ConversationItem({
    required this.id,
    required this.type,
    required this.title,
    required this.unreadCount,
    required this.memberCount,
    this.status = 'active',
    this.lastMessageId,
    this.lastMessageBody,
    this.lastMessageSender,
    this.lastMessageAt,
    this.lastMessageType,
    this.avatarUrl,
    this.eventStartsAt,
    this.eventCategories = const {},
    this.isFriend = false,
    this.pinnedAnnouncement,
  });

  final String id;
  final String type;
  final String title;
  final int unreadCount;
  final int memberCount;
  final String status;
  final String? lastMessageId;
  final String? lastMessageBody;
  final String? lastMessageSender;
  final DateTime? lastMessageAt;
  final String? lastMessageType;
  final String? avatarUrl;
  final DateTime? eventStartsAt;
  final Map<String, List<String>> eventCategories;
  final bool isFriend;
  final String? pinnedAnnouncement;

  factory ConversationItem.fromJson(
    Map<String, dynamic> json,
  ) => ConversationItem(
    id: '${json['id']}',
    type: '${json['conversation_type']}',
    title: '${json['display_title'] ?? json['event_title'] ?? '会话'}',
    unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
    memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
    status: '${json['status'] ?? 'active'}',
    isFriend: json['is_friend'] == true,
    pinnedAnnouncement: json['pinned_announcement'] as String?,
    avatarUrl: json['peer_avatar'] as String?,
    eventStartsAt: DateTime.tryParse('${json['event_starts_at'] ?? ''}'),
    eventCategories: {
      for (final locale in ['zh', 'en', 'ko'])
        locale: [
          for (final level in ['major', 'minor'])
            (json['event_${level}_category${locale == 'zh' ? '' : '_$locale'}'] ??
                    json['event_${level}_category'])
                as String?,
        ].whereType<String>().toList(),
    },
    lastMessageId: json['last_message_id']?.toString(),
    lastMessageBody: json['last_message_body'] as String?,
    lastMessageType: json['last_message_type'] as String?,
    lastMessageSender: json['last_message_sender'] as String?,
    lastMessageAt: DateTime.tryParse(
      '${json['last_message_at'] ?? ''}',
    )?.toLocal(),
  );
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderUserId,
    required this.body,
    required this.createdAt,
    this.senderName,
    this.senderLevel,
    this.senderAvatar,
    this.messageType = 'text',
    this.replyToMessageId,
    this.replyToBody,
    this.clientMessageId,
    this.editedAt,
    this.recalledAt,
    this.mediaAssetId,
    this.mediaUrl,
    this.mediaThumbnailUrl,
    this.activityTitle,
    this.activityId,
    this.activityStartsAt,
    this.activityCategory,
    this.activityOrganizer,
    this.activityCoverUrl,
    this.pending = false,
    this.failed = false,
  });
  final String id;
  final String? senderUserId;
  final String body;
  final String? senderName;
  final int? senderLevel;
  final String? senderAvatar;
  final String messageType;
  final DateTime createdAt;
  final String? replyToMessageId;
  final String? replyToBody;
  final String? clientMessageId;
  final DateTime? editedAt;
  final DateTime? recalledAt;
  final String? mediaAssetId;
  final String? mediaUrl;
  final String? mediaThumbnailUrl;
  final String? activityTitle;
  final String? activityId;
  final DateTime? activityStartsAt;
  final String? activityCategory;
  final String? activityOrganizer;
  final String? activityCoverUrl;
  final bool pending;
  final bool failed;

  ChatMessage copyWith({bool? pending, bool? failed}) => ChatMessage(
    id: id,
    senderUserId: senderUserId,
    body: body,
    createdAt: createdAt,
    senderName: senderName,
    senderLevel: senderLevel,
    senderAvatar: senderAvatar,
    messageType: messageType,
    replyToMessageId: replyToMessageId,
    replyToBody: replyToBody,
    clientMessageId: clientMessageId,
    editedAt: editedAt,
    recalledAt: recalledAt,
    mediaAssetId: mediaAssetId,
    mediaUrl: mediaUrl,
    mediaThumbnailUrl: mediaThumbnailUrl,
    activityTitle: activityTitle,
    activityId: activityId,
    activityStartsAt: activityStartsAt,
    activityCategory: activityCategory,
    activityOrganizer: activityOrganizer,
    activityCoverUrl: activityCoverUrl,
    pending: pending ?? this.pending,
    failed: failed ?? this.failed,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'sender_user_id': senderUserId,
    'body': body,
    'sender_name': senderName,
    'sender_level': senderLevel,
    'sender_avatar': senderAvatar,
    'message_type': messageType,
    'created_at': createdAt.toUtc().toIso8601String(),
    'reply_to_message_id': replyToMessageId,
    'reply_to_body': replyToBody,
    'client_message_id': clientMessageId,
    'edited_at': editedAt?.toUtc().toIso8601String(),
    'recalled_at': recalledAt?.toUtc().toIso8601String(),
    'media_asset_id': mediaAssetId,
    'media_url': mediaUrl,
    'media_thumbnail_url': mediaThumbnailUrl,
    'activity_title': activityTitle,
    'activity_id': activityId,
    'activity_starts_at': activityStartsAt?.toUtc().toIso8601String(),
    'activity_category': activityCategory,
    'activity_organizer': activityOrganizer,
    'activity_cover_url': activityCoverUrl,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: '${json['id']}',
    senderUserId: json['sender_user_id']?.toString(),
    body: '${json['body'] ?? ''}',
    senderName: json['sender_name'] as String?,
    senderLevel: (json['sender_level'] as num?)?.toInt(),
    senderAvatar: json['sender_avatar'] as String?,
    messageType: '${json['message_type'] ?? 'text'}',
    createdAt: DateTime.parse('${json['created_at']}').toLocal(),
    replyToMessageId: json['reply_to_message_id']?.toString(),
    replyToBody: json['reply_to_body'] as String?,
    clientMessageId: json['client_message_id']?.toString(),
    editedAt: DateTime.tryParse('${json['edited_at'] ?? ''}')?.toLocal(),
    recalledAt: DateTime.tryParse('${json['recalled_at'] ?? ''}')?.toLocal(),
    mediaAssetId: json['media_asset_id']?.toString(),
    activityTitle: json['activity_title'] as String?,
    activityId: json['activity_id'] as String?,
    activityStartsAt: DateTime.tryParse(
      '${json['activity_starts_at'] ?? ''}',
    )?.toLocal(),
    activityCategory: json['activity_category'] as String?,
    activityOrganizer: json['activity_organizer'] as String?,
    activityCoverUrl: _absoluteMediaUrl(json['activity_cover_url']?.toString()),
    mediaUrl: _absoluteMediaUrl(json['media_url']?.toString()),
    mediaThumbnailUrl: _absoluteMediaUrl(
      json['media_thumbnail_url']?.toString(),
    ),
  );
}

String? _absoluteMediaUrl(String? value) {
  if (value == null || value.isEmpty) return null;
  final uri = Uri.parse(value);
  if (uri.hasScheme) return value;
  final api = Uri.parse(_apiBase);
  return api.replace(path: value, query: null, fragment: null).toString();
}

class ChatMessagePage {
  const ChatMessagePage({
    required this.items,
    this.nextCursor,
    required this.hasMore,
    this.status,
    this.isFriend,
    this.pinnedAnnouncement,
  });
  final List<ChatMessage> items;
  final String? nextCursor;
  final bool hasMore;
  final String? status;
  final bool? isFriend;
  final String? pinnedAnnouncement;
}

class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.read,
    this.eventId,
    this.conversationId,
  });
  final String id;
  final String type;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;
  final String? eventId;
  final String? conversationId;

  factory NotificationItem.fromJson(Map<String, dynamic> json) {
    var data = json['data'];
    if (data is String) {
      try {
        data = jsonDecode(data);
      } on FormatException {
        data = null;
      }
    }
    return NotificationItem(
      id: '${json['id']}',
      type: '${json['notification_type']}',
      title: '${json['title']}',
      body: '${json['body']}',
      createdAt: DateTime.parse('${json['created_at']}').toLocal(),
      read: json['read_at'] != null,
      eventId: data is Map && data['eventId'] is String
          ? data['eventId'] as String
          : null,
      conversationId: data is Map && data['conversationId'] is String
          ? data['conversationId'] as String
          : null,
    );
  }
}

class UnreadSummary {
  const UnreadSummary(this.notifications, this.messages);
  final int notifications;
  final int messages;
  int get total => notifications + messages;
}

class SocialService {
  static Future<List<Map<String, dynamic>>> loginSessions(String token) async =>
      (await _request(token, '/me/sessions') as List)
          .map((item) => (item as Map).cast<String, dynamic>()).toList();

  static Future<void> endLoginSession(String token, String id) =>
      _request(token, '/me/sessions/$id', method: 'DELETE');

  static Future<void> purgeExpiredLocalMessages() async {
    final preferences = await SharedPreferences.getInstance();
    final cutoff = privacyRetentionCutoff(DateTime.now());
    for (final key
        in preferences
            .getKeys()
            .where(
              (key) =>
                  key.startsWith('chat_cache_') ||
                  key.startsWith('chat_pending_'),
            )
            .toList()) {
      try {
        final entries = (jsonDecode(preferences.getString(key) ?? '[]') as List)
            .where((item) {
              final date = DateTime.tryParse(
                '${(item as Map)['created_at'] ?? ''}',
              );
              return date != null && date.toUtc().isAfter(cutoff);
            })
            .toList();
        if (entries.isEmpty) {
          await preferences.remove(key);
        } else {
          await preferences.setString(key, jsonEncode(entries));
        }
      } catch (_) {
        await preferences.remove(key);
      }
    }
  }

  static Future<dynamic> _request(
    String token,
    String path, {
    String method = 'GET',
    Object? body,
  }) async {
    final request = http.Request(method, Uri.parse('$_apiBase$path'));
    request.headers['Authorization'] = 'Bearer $token';
    request.headers['Content-Type'] = 'application/json';
    if (body != null) request.body = jsonEncode(body);
    final response = await http.Response.fromStream(
      await SessionTransport.client
          .send(request)
          .timeout(const Duration(seconds: 10)),
    );
    if (response.statusCode == 204) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const SocialServiceException('消息服务暂时不可用，请稍后再试');
    }
    if (decoded is! Map) {
      throw const SocialServiceException('消息服务暂时不可用，请稍后再试');
    }
    final envelope = decoded.cast<String, dynamic>();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = envelope['error'];
      throw SocialServiceException(
        error is Map && error['message'] is String
            ? error['message'] as String
            : '操作没有成功，请稍后再试',
      );
    }
    return envelope['data'];
  }

  static Future<List<ConversationItem>> conversations(String token) async {
    final data = await _request(token, '/conversations') as List;
    return data
        .map(
          (item) =>
              ConversationItem.fromJson((item as Map).cast<String, dynamic>()),
        )
        .toList();
  }

  static Future<Map<String, dynamic>> contactOptions(
    String token,
    String userId,
  ) async =>
      (await _request(
                token,
                '/contact-requests/options?userId=${Uri.encodeQueryComponent(userId)}',
              )
              as Map)
          .cast<String, dynamic>();

  static Future<void> followContact(String token, String userId, bool follow) =>
      _request(
        token,
        '/web/follows/$userId',
        method: follow ? 'PUT' : 'DELETE',
      );

  static Future<Map<String, dynamic>> memberProfile(String token) async =>
      (await _request(token, '/me/member-profile') as Map)
          .cast<String, dynamic>();

  static Future<void> saveMemberProfile(
    String token,
    String bio,
    String? region,
    bool visible,
  ) => _request(
    token,
    '/me/member-profile',
    method: 'PUT',
    body: {'bio': bio, 'homeRegionCode': region, 'showHomeRegion': visible},
  );

  static Future<Map<String, dynamic>> following(
    String token,
    int offset,
  ) async => (await _request(token, '/me/following?offset=$offset') as Map)
      .cast<String, dynamic>();

  static Future<List<Map<String, dynamic>>> savedItems(String token) async =>
      (await _request(token, '/me/saved') as List).cast<Map<String, dynamic>>();

  static Future<bool> isSaved(String token, String kind, String id) async =>
      (await _request(token, '/me/saved/$kind/${Uri.encodeComponent(id)}')
          as Map)['saved'] ==
      true;

  static Future<void> setSaved(
    String token,
    String kind,
    String id,
    bool saved,
  ) => _request(
    token,
    '/me/saved/$kind/${Uri.encodeComponent(id)}',
    method: saved ? 'PUT' : 'DELETE',
  );

  static Future<String> openDirectContact(String token, String userId) async =>
      (await _request(
                token,
                '/conversations/direct',
                method: 'POST',
                body: {'otherUserId': userId},
              )
              as Map)['id']
          as String;

  static Future<void> sendContactRequest(
    String token,
    String kind,
    String eventId,
    String body, {
    String? userId,
  }) => _request(
    token,
    '/contact-requests',
    method: 'POST',
    body: {'kind': kind, 'eventId': eventId, 'userId': userId, 'body': body},
  );

  static Future<List<Map<String, dynamic>>> contactRequests(
    String token,
  ) async => (await _request(token, '/contact-requests') as List)
      .map((item) => (item as Map).cast<String, dynamic>())
      .toList();

  static Future<bool> contactPreference(String token) async =>
      (await _request(token, '/me/contact-preferences')
          as Map)['allowAttendedRequests'] ==
      true;

  static Future<List<Map<String, dynamic>>> friends(
    String token, {
    bool requests = false,
  }) async =>
      (await _request(token, requests ? '/friend-requests' : '/me/friends')
              as List)
          .map((item) => (item as Map).cast<String, dynamic>())
          .toList();

  static Future<void> requestFriend(String token, String userId, String body) =>
      _request(
        token,
        '/friend-requests',
        method: 'POST',
        body: {'userId': userId, 'body': body},
      );

  static Future<void> respondToFriend(
    String token,
    String id,
    String decision,
  ) => _request(
    token,
    '/friend-requests/$id/respond',
    method: 'POST',
    body: {'decision': decision},
  );

  static Future<void> removeFriend(String token, String id) =>
      _request(token, '/me/friends/$id', method: 'DELETE');

  static Future<bool> friendPreference(String token) async =>
      (await _request(token, '/me/friends/preferences') as Map)['allow'] ==
      true;

  static Future<void> setFriendPreference(String token, bool allow) => _request(
    token,
    '/me/friends/preferences',
    method: 'PUT',
    body: {'allow': allow},
  );

  static Future<int> pendingFriendRequests(String token) async =>
      ((await _request(token, '/unread-summary') as Map)['friend_request_count']
              as num?)
          ?.toInt() ??
      0;

  static Future<void> setContactPreference(String token, bool value) =>
      _request(
        token,
        '/me/contact-preferences',
        method: 'PUT',
        body: {'allowAttendedRequests': value},
      );

  static Future<String?> respondToContact(
    String token,
    String id,
    bool accept,
  ) async =>
      (await _request(
                token,
                '/contact-requests/$id/respond',
                method: 'POST',
                body: {'accept': accept},
              )
              as Map)['conversationId']
          as String?;

  static Future<void> reportContact(
    String token,
    String userId,
    String description,
  ) => _request(
    token,
    '/reports',
    method: 'POST',
    body: {
      'targetType': 'user',
      'targetId': userId,
      'reportedUserId': userId,
      'categoryCode': 'inappropriate_content',
      'description': description,
    },
  );

  static Future<void> blockContact(String token, String userId) => _request(
    token,
    '/blocks/$userId',
    method: 'POST',
    body: <String, dynamic>{},
  );

  static Future<List<NotificationItem>> notifications(String token) async {
    final data = await _request(token, '/me/notifications?limit=100') as List;
    return data
        .map(
          (item) =>
              NotificationItem.fromJson((item as Map).cast<String, dynamic>()),
        )
        .toList();
  }

  static Future<UnreadSummary> unreadSummary(String token) async {
    final data = (await _request(token, '/unread-summary') as Map)
        .cast<String, dynamic>();
    return UnreadSummary(
      (data['notification_count'] as num?)?.toInt() ?? 0,
      (data['message_count'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<ChatMessagePage> messages(
    String token,
    String conversationId, {
    String? cursor,
  }) async {
    final query = cursor == null
        ? ''
        : '?cursor=${Uri.encodeQueryComponent(cursor)}';
    final raw = await _request(
      token,
      '/conversations/$conversationId/messages$query',
    );
    final envelope = raw is Map
        ? raw.cast<String, dynamic>()
        : <String, dynamic>{'items': raw};
    final data = (envelope['items'] as List?) ?? const [];
    final items = data
        .map(
          (item) => ChatMessage.fromJson((item as Map).cast<String, dynamic>()),
        )
        .toList()
        .reversed
        .toList();
    return ChatMessagePage(
      items: items,
      nextCursor: envelope['nextCursor']?.toString(),
      hasMore: envelope['hasMore'] == true,
      status: envelope['status'] as String?,
      isFriend: envelope['isFriend'] as bool?,
      pinnedAnnouncement: envelope['pinnedAnnouncement'] as String?,
    );
  }

  static Future<ChatMessage> sendMessage(
    String token,
    String conversationId,
    String body,
    String clientMessageId, {
    String? replyToMessageId,
    String? mediaAssetId,
    bool activityShare = false,
  }) async {
    final data =
        (await _request(
                  token,
                  '/conversations/$conversationId/messages',
                  method: 'POST',
                  body: {
                    'messageType': activityShare
                        ? 'activity_share'
                        : mediaAssetId == null
                        ? 'text'
                        : 'image',
                    'body': body,
                    'clientMessageId': clientMessageId,
                    'replyToMessageId': replyToMessageId,
                    'mediaAssetId': mediaAssetId,
                  },
                )
                as Map)
            .cast<String, dynamic>();
    return ChatMessage.fromJson(data);
  }

  static Future<Map<String, String>> uploadChatImage(
    String token,
    String conversationId,
    Uint8List bytes,
    String filename,
    String mimeType,
  ) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$_apiBase/conversations/$conversationId/media'),
    )..headers['Authorization'] = 'Bearer $token';
    request.files.add(
      http.MultipartFile.fromBytes(
        'image',
        bytes,
        filename: filename,
        contentType: MediaType.parse(mimeType),
      ),
    );
    final response = await http.Response.fromStream(
      await SessionTransport.client
          .send(request)
          .timeout(const Duration(seconds: 20)),
    );
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map ||
        response.statusCode < 200 ||
        response.statusCode >= 300) {
      throw const SocialServiceException('图片上传失败，请稍后重试');
    }
    final data = (decoded['data'] as Map).cast<String, dynamic>();
    return {
      'mediaAssetId': '${data['mediaAssetId']}',
      'mediaUrl': '${data['mediaUrl']}',
      'mediaThumbnailUrl': '${data['mediaThumbnailUrl']}',
    };
  }

  static Future<void> deleteChatMedia(
    String token,
    String conversationId,
    String mediaAssetId,
  ) => _request(
    token,
    '/conversations/$conversationId/media/$mediaAssetId',
    method: 'DELETE',
  );

  static Future<ChatMessage> recallMessage(
    String token,
    String conversationId,
    String messageId,
  ) async => ChatMessage.fromJson(
    ((await _request(
              token,
              '/conversations/$conversationId/messages/$messageId/recall',
              method: 'POST',
            ))
            as Map)
        .cast<String, dynamic>(),
  );

  static Future<ChatMessage> editMessage(
    String token,
    String conversationId,
    String messageId,
    String body,
  ) async => ChatMessage.fromJson(
    ((await _request(
              token,
              '/conversations/$conversationId/messages/$messageId',
              method: 'PATCH',
              body: {'body': body},
            ))
            as Map)
        .cast<String, dynamic>(),
  );

  static Future<void> reportMessage(
    String token,
    String conversationId,
    String messageId,
    String categoryCode,
    String? description,
  ) => _request(
    token,
    '/conversations/$conversationId/messages/$messageId/report',
    method: 'POST',
    body: {'categoryCode': categoryCode, 'description': description},
  );

  static String newClientMessageId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static String _cacheKey(String userId, String conversationId) =>
      'chat_cache_${userId}_$conversationId';
  static String _pendingKey(String userId, String conversationId) =>
      'chat_pending_${userId}_$conversationId';

  static Future<List<ChatMessage>> cachedMessages(
    String userId,
    String conversationId,
  ) async {
    final raw = (await SharedPreferences.getInstance()).getString(
      _cacheKey(userId, conversationId),
    );
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List)
          .map(
            (item) =>
                ChatMessage.fromJson((item as Map).cast<String, dynamic>()),
          )
          .where(
            (item) => item.createdAt.toUtc().isAfter(
              privacyRetentionCutoff(DateTime.now()),
            ),
          )
          .toList();
    } on FormatException {
      return const [];
    }
  }

  static Future<void> cacheMessages(
    String userId,
    String conversationId,
    List<ChatMessage> messages,
  ) async {
    final retained = messages
        .where(
          (item) => item.createdAt.toUtc().isAfter(
            privacyRetentionCutoff(DateTime.now()),
          ),
        )
        .toList();
    final recent = retained.length > 100
        ? retained.sublist(retained.length - 100)
        : retained;
    await (await SharedPreferences.getInstance()).setString(
      _cacheKey(userId, conversationId),
      jsonEncode(recent.map((item) => item.toJson()).toList()),
    );
  }

  static Future<List<ChatMessage>> pendingMessages(
    String userId,
    String conversationId,
  ) async {
    final raw = (await SharedPreferences.getInstance()).getString(
      _pendingKey(userId, conversationId),
    );
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List)
          .map((item) {
            final message = ChatMessage.fromJson(
              (item as Map).cast<String, dynamic>(),
            );
            return message.copyWith(pending: true, failed: true);
          })
          .where(
            (item) => item.createdAt.toUtc().isAfter(
              privacyRetentionCutoff(DateTime.now()),
            ),
          )
          .toList();
    } on FormatException {
      return const [];
    }
  }

  static Future<void> savePending(
    String userId,
    String conversationId,
    ChatMessage message,
  ) async {
    final items = await pendingMessages(userId, conversationId);
    final updated = [
      ...items.where((item) => item.clientMessageId != message.clientMessageId),
      message,
    ];
    await (await SharedPreferences.getInstance()).setString(
      _pendingKey(userId, conversationId),
      jsonEncode(updated.map((item) => item.toJson()).toList()),
    );
  }

  static Future<void> removePending(
    String userId,
    String conversationId,
    String clientMessageId,
  ) async {
    final items = await pendingMessages(userId, conversationId);
    final updated = items
        .where((item) => item.clientMessageId != clientMessageId)
        .toList();
    await (await SharedPreferences.getInstance()).setString(
      _pendingKey(userId, conversationId),
      jsonEncode(updated.map((item) => item.toJson()).toList()),
    );
  }

  static Future<void> readConversation(
    String token,
    String conversationId,
    String messageId,
  ) => _request(
    token,
    '/conversations/$conversationId/read',
    method: 'POST',
    body: {'messageId': messageId},
  );

  static Future<void> readNotification(String token, String id) =>
      _request(token, '/me/notifications/$id/read', method: 'POST');

  static Future<void> deleteNotification(String token, String id) =>
      _request(token, '/me/notifications/$id', method: 'DELETE');

  static Future<void> readConversationLatest(
    String token,
    String conversationId,
  ) => _request(
    token,
    '/conversations/$conversationId/read-latest',
    method: 'POST',
  );

  static Future<void> removeConversation(String token, String conversationId) =>
      _request(token, '/conversations/$conversationId', method: 'DELETE');

  static Future<void> readAll(String token) async {
    await Future.wait([
      _request(token, '/conversations/read-all', method: 'POST'),
      _request(token, '/me/notifications/read-all', method: 'POST'),
    ]);
  }

  static Future<void> registerPushDevice(
    String token,
    String registrationToken,
    String platform,
  ) => _request(
    token,
    '/me/push-devices',
    method: 'POST',
    body: {'registrationToken': registrationToken, 'platform': platform},
  );

  static Future<void> unregisterPushDevice(
    String token,
    String registrationToken,
    String platform,
  ) => _request(
    token,
    '/me/push-devices/unregister',
    method: 'POST',
    body: {'registrationToken': registrationToken, 'platform': platform},
  );
}
