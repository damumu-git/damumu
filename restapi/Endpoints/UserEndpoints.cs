using Muda.Api.Infrastructure;

namespace Muda.Api.Endpoints;

public static class UserEndpoints
{
    public static RouteGroupBuilder MapUserEndpoints(this RouteGroupBuilder api)
    {
        api.MapGet("/system-avatars", async (
            Db db, string? locale, CancellationToken ct) =>
        {
            var language = NormalizeLocale(locale);
            return ApiSupport.Ok(await db.QueryAsync(
                """
                SELECT id, code,
                       CASE @locale
                           WHEN 'en' THEN name_en_us
                           WHEN 'ko' THEN name_ko_kr
                           ELSE name_zh_cn
                       END AS name,
                       image_url AS "imageUrl", width, height
                FROM system_avatar
                WHERE is_active=true
                ORDER BY sort_order, created_at
                """, new { locale = language }, ct));
        });

        api.MapPost("/auth/register", async (
            RegisterRequest request, HttpContext context, Db db, AuthService auth, SessionSecurity sessions, CancellationToken ct) =>
        {
            PrivacyRules.ValidateRegistration(request.AgeConfirmed, request.PrivacyAcknowledged, request.PrivacyVersion);
            var nickname = request.Nickname?.Trim();
            var email = request.Email?.Trim().ToLowerInvariant();
            ValidateCredentials(nickname, email, request.Password);
            var avatarId = await ResolveAvatarId(db, request.AvatarId, ct);
            var avatarImageUrl = avatarId.HasValue
                ? await db.ScalarAsync<string>(
                    "SELECT image_url FROM system_avatar WHERE id=@avatarId",
                    new { avatarId }, ct)
                : null;
            var existing = await db.ScalarAsync<int>(
                "SELECT count(*) FROM user_credential WHERE lower(email)=@email",
                new { email }, ct);
            if (existing > 0)
                throw new ApiException(409, "email_exists", "该邮箱已注册");

            var userId = Guid.NewGuid();
            var passwordHash = auth.HashPassword(request.Password!);
            await db.ExecuteAsync(
                """
                WITH new_user AS (
                    INSERT INTO app_user (id, status, role, minimum_age_confirmed_at,
                                          privacy_notice_version, privacy_notice_acknowledged_at)
                    VALUES (@userId, 'active', 'user', now(), @privacyVersion, now())
                    RETURNING id
                ), new_profile AS (
                    INSERT INTO user_profile (
                        user_id, nickname, avatar_url, city_code, languages, profile_completed_at
                    )
                    SELECT id, @nickname, @avatarUrl, 'SEOUL', ARRAY['zh-CN']::varchar[], now()
                    FROM new_user
                    RETURNING user_id
                )
                INSERT INTO user_credential (user_id, email, password_hash)
                SELECT user_id, @email, @passwordHash FROM new_profile
                """,
                new
                {
                    userId,
                    nickname,
                    avatarUrl = avatarId.HasValue ? $"system:{avatarId}" : null,
                    email,
                    passwordHash,
                    privacyVersion = PrivacyRules.NoticeVersion
                }, ct);

            return ApiSupport.Created($"/api/v1/users/{userId}", await sessions.SignInAsync(context, userId, new
                {
                    id = userId,
                    nickname,
                    email,
                    memberLevel = 1,
                    avatarUrl = avatarId.HasValue ? $"system:{avatarId}" : null,
                    avatarImageUrl
                }, request.RememberMe, ct));
        });

        api.MapPost("/auth/login", async (
            LoginRequest request, HttpContext context, Db db, AuthService auth, SessionSecurity sessions, CancellationToken ct) =>
        {
            var email = request.Email?.Trim().ToLowerInvariant();
            if (string.IsNullOrWhiteSpace(email) || email.Length > 254 || string.IsNullOrEmpty(request.Password) || request.Password.Length > 256)
                throw new ApiException(400, "credentials_required", "请输入邮箱和密码");
            await sessions.CheckAttemptAsync("login:" + email, ct);
            var user = await db.QueryOneAsync(
                """
                SELECT u.id, u.status, c.email, c.password_hash,
                       p.nickname, member_level(u.id) AS "memberLevel", p.avatar_url AS "avatarUrl",
                       sa.image_url AS "avatarImageUrl"
                FROM user_credential c
                JOIN app_user u ON u.id=c.user_id
                JOIN user_profile p ON p.user_id=u.id
                LEFT JOIN system_avatar sa ON p.avatar_url='system:'||sa.id::text
                WHERE lower(c.email)=@email AND u.deleted_at IS NULL
                """, new { email }, ct);
            var passwordValid = user is null ? auth.VerifyPassword(request.Password, auth.DummyPasswordHash) :
                auth.VerifyPassword(request.Password, (string)user["password_hash"]!);
            if (!passwordValid || user is null)
            {
                await sessions.FailedAttemptAsync("login:" + email, ct);
                throw new ApiException(401, "invalid_credentials", "邮箱或密码不正确");
            }
            if (!string.Equals(user["status"]?.ToString(), "active", StringComparison.Ordinal))
                throw new ApiException(403, "account_unavailable", "账号当前不可用");

            var userId = (Guid)user["id"]!;
            if (!((string)user["password_hash"]!).StartsWith("pbkdf2-sha256$600000$", StringComparison.Ordinal))
                await db.ExecuteAsync("UPDATE user_credential SET password_hash=@hash WHERE user_id=@userId",
                    new { userId, hash = auth.HashPassword(request.Password) }, ct);
            await db.ExecuteAsync(
                "UPDATE user_credential SET last_login_at=now() WHERE user_id=@userId",
                new { userId }, ct);
            return ApiSupport.Ok(await sessions.SignInAsync(context, userId, new
                {
                    id = userId,
                    nickname = user["nickname"],
                    memberLevel = user["memberLevel"],
                    email = user["email"],
                    avatarUrl = user["avatarUrl"],
                    avatarImageUrl = user["avatarImageUrl"]
                }, request.RememberMe, ct));
        });

        api.MapPost("/auth/dev-login", async (
            DevLoginRequest request, Db db, IWebHostEnvironment environment, CancellationToken ct) =>
        {
            if (!environment.IsDevelopment())
                throw new ApiException(404, "not_found", "接口不存在");
            if (string.IsNullOrWhiteSpace(request.Nickname))
                throw new ApiException(400, "nickname_required", "请输入昵称");

            var userId = Guid.NewGuid();
            await db.ExecuteAsync(
                """
                WITH new_user AS (
                    INSERT INTO app_user (id, status, role, adult_confirmed_at)
                    VALUES (@userId, 'active', 'user', now())
                    RETURNING id
                )
                INSERT INTO user_profile (user_id, nickname, city_code, languages, profile_completed_at)
                SELECT id, @nickname, @cityCode, ARRAY['zh-CN']::varchar[], now()
                FROM new_user
                """,
                new
                {
                    userId,
                    nickname = request.Nickname.Trim(),
                    cityCode = request.CityCode ?? "SEOUL"
                }, ct);
            return ApiSupport.Created($"/api/v1/users/{userId}", new
            {
                userId,
                accessToken = $"dev:{userId}",
                usage = "开发环境请求请发送 X-User-Id"
            });
        });

        api.MapGet("/me/identity-verification", async (HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            context.Response.Headers.CacheControl = "private, no-store";
            var verified = await db.ScalarAsync<bool>("""
                SELECT EXISTS (SELECT 1 FROM member_identity_verification
                               WHERE user_id=@userId AND revoked_at IS NULL)
                """, new { userId }, ct);
            return ApiSupport.Ok(new { available = false, verified });
        });

        api.MapGet("/me", async (HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var user = await db.QueryOneAsync(
                """
                SELECT u.id, u.status, u.role, u.locale, u.timezone, u.adult_confirmed_at,
                       u.created_at, p.nickname, member_level(u.id) AS "memberLevel", p.avatar_url AS "avatarUrl",
                       COALESCE(sa.image_url, CASE
                           WHEN p.avatar_url LIKE '/uploads/%' THEN p.avatar_url
                           ELSE NULL
                       END) AS "avatarImageUrl",
                       c.email,
                       p.bio, p.city_code, p.contact_type AS "contactType",
                       p.contact_value AS "contactValue",
                       p.district_code, p.languages, p.gender, p.occupation, p.arrival_year,
                       COALESCE(t.score, 0) AS trust_score,
                       COALESCE(t.review_count, 0) AS review_count,
                       COALESCE(t.attended_count, 0) AS attended_count,
                       COALESCE(t.no_show_count, 0) AS no_show_count,
                       (SELECT count(*) FROM event_member em
                        JOIN event e ON e.id=em.event_id
                        WHERE em.user_id=u.id AND e.organizer_user_id<>u.id
                          AND em.status IN ('approved','attended')
                          AND e.deleted_at IS NULL AND e.status IN ('published','full','completed')
                       ) AS joined_count,
                       (SELECT count(*) FROM event e
                        WHERE e.organizer_user_id=u.id AND e.deleted_at IS NULL
                          AND e.status IN ('published','full','completed')
                       ) AS organized_count
                FROM app_user u
                LEFT JOIN user_profile p ON p.user_id=u.id
                LEFT JOIN user_credential c ON c.user_id=u.id
                LEFT JOIN system_avatar sa ON p.avatar_url='system:'||sa.id::text
                LEFT JOIN trust_snapshot t ON t.user_id=u.id
                WHERE u.id=@userId AND u.deleted_at IS NULL
                """, new { userId }, ct);
            if (user is null) throw new ApiException(404, "user_not_found", "用户不存在");
            return ApiSupport.Ok(user);
        });

        api.MapPatch("/me", async (HttpContext context, UpdateProfileRequest request, Db db, MediaStorage media, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var nickname = EmptyToNull(request.Nickname);
            if (nickname is not null && nickname.Length is < 2 or > 30)
                throw new ApiException(400, "nickname_invalid", "昵称长度需要为 2–30 个字符");
            if (request.Bio?.Length > 1000 || request.Occupation?.Length > 120 ||
                request.ContactValue?.Length > 200 || request.ContactType?.Length > 32 ||
                request.Languages?.Length > 10 || request.Languages?.Any(value => string.IsNullOrWhiteSpace(value) || value.Length > 16) == true)
                throw new ApiException(400, "profile_invalid", "个人资料内容过长");
            var avatarReference = media.ToStoredReference(EmptyToNull(request.AvatarUrl));
            if (avatarReference is not null)
            {
                var validSystem = avatarReference.StartsWith("system:", StringComparison.Ordinal)
                    && Guid.TryParse(avatarReference[7..], out var systemId)
                    && await db.ScalarAsync<bool>("SELECT EXISTS(SELECT 1 FROM system_avatar WHERE id=@systemId AND is_active)",
                        new { systemId }, ct);
                var validUpload = System.Text.RegularExpressions.Regex.IsMatch(avatarReference,
                    "^/uploads/avatars/" + userId.ToString("N") + "/[a-f0-9]{32}\\.jpg$");
                if (!validSystem && !validUpload)
                    throw new ApiException(400, "avatar_invalid", "请选择自己的已上传头像或系统头像");
            }
            var profile = await db.QueryOneAsync(
                """
                UPDATE user_profile
                SET nickname=COALESCE(@nickname, nickname),
                    avatar_url=COALESCE(@avatarUrl, avatar_url),
                    bio=COALESCE(@bio, bio),
                    city_code=COALESCE(@cityCode, city_code),
                    district_code=COALESCE(@districtCode, district_code),
                    languages=COALESCE(@languages, languages),
                    occupation=COALESCE(@occupation, occupation),
                    arrival_year=COALESCE(@arrivalYear, arrival_year),
                    contact_type=COALESCE(@contactType, contact_type),
                    contact_value=COALESCE(@contactValue, contact_value)
                WHERE user_id=@userId
                RETURNING user_id, nickname, avatar_url, bio, city_code, district_code,
                          languages, occupation, arrival_year, contact_type, contact_value,
                          row_version, updated_at
                """, new
                {
                    userId,
                    nickname,
                    avatarUrl = avatarReference,
                    bio = EmptyToNull(request.Bio),
                    cityCode = EmptyToNull(request.CityCode),
                    districtCode = EmptyToNull(request.DistrictCode),
                    languages = request.Languages,
                    occupation = EmptyToNull(request.Occupation),
                    arrivalYear = request.ArrivalYear,
                    contactType = EmptyToNull(request.ContactType),
                    contactValue = EmptyToNull(request.ContactValue)
                }, ct);
            if (profile is null) throw new ApiException(404, "profile_not_found", "用户资料不存在");
            return ApiSupport.Ok(profile);
        });

        api.MapPut("/me/avatar/system", async (
            HttpContext context, SystemAvatarRequest request, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var avatarId = await ResolveAvatarId(db, request.AvatarId, ct);
            if (!avatarId.HasValue)
                throw new ApiException(400, "avatar_required", "请选择系统头像");
            var avatarUrl = $"system:{avatarId}";
            var count = await db.ExecuteAsync(
                "UPDATE user_profile SET avatar_url=@avatarUrl WHERE user_id=@userId",
                new { userId, avatarUrl }, ct);
            if (count == 0) throw new ApiException(404, "profile_not_found", "用户资料不存在");
            var avatarImageUrl = await db.ScalarAsync<string>(
                "SELECT image_url FROM system_avatar WHERE id=@avatarId",
                new { avatarId }, ct);
            return ApiSupport.Ok(new { avatarUrl, avatarImageUrl });
        });

        api.MapPost("/me/avatar", async (
            HttpContext context, IFormFile avatar, Db db, MediaStorage media,
            CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            AvatarImageValidator.Validate(avatar);
            await using var input = avatar.OpenReadStream();
            var directory = media.GetPath($"avatars/{userId:N}");
            Directory.CreateDirectory(directory);
            var fileName = $"{Guid.NewGuid():N}.jpg";
            var fullPath = Path.Combine(directory, fileName);
            await using (var output = File.Create(fullPath))
                await input.CopyToAsync(output, ct);

            var avatarUrl = $"/uploads/avatars/{userId:N}/{fileName}";
            var count = await db.ExecuteAsync(
                "UPDATE user_profile SET avatar_url=@avatarUrl WHERE user_id=@userId",
                new { userId, avatarUrl }, ct);
            if (count == 0) throw new ApiException(404, "profile_not_found", "用户资料不存在");
            return ApiSupport.Ok(new
            {
                avatarUrl,
                width = 512,
                height = 512,
                format = "jpeg",
                bytes = avatar.Length
            });
        }).DisableAntiforgery();

        api.MapPut("/me/interests", async (HttpContext context, SetInterestsRequest request, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            await db.ExecuteAsync("DELETE FROM user_interest WHERE user_id=@userId", new { userId }, ct);
            foreach (var interestId in request.InterestIds.Distinct().Take(20))
            {
                await db.ExecuteAsync(
                    """
                    INSERT INTO user_interest (user_id, interest_id)
                    VALUES (@userId, @interestId)
                    ON CONFLICT DO NOTHING
                    """, new { userId, interestId }, ct);
            }
            return ApiSupport.Ok(await db.QueryAsync(
                """
                SELECT i.id, i.code, i.name_zh_cn, i.icon
                FROM user_interest ui
                JOIN interest i ON i.id=ui.interest_id
                WHERE ui.user_id=@userId
                ORDER BY i.sort_order
                """, new { userId }, ct));
        });

        api.MapGet("/me/activities", async (HttpContext context, Db db, string? status, int? limit, string? cursor, string? q, string? eventState, bool? owned, bool? confirmedOnly, CancellationToken ct) =>
        {
            context.Response.Headers.CacheControl = "private, no-store";
            var userId = ApiSupport.RequireUserId(context);
            var take = Math.Clamp(limit ?? 20, 1, 100);
            var position = ActivityCursor.Decode(cursor);
            q = string.IsNullOrWhiteSpace(q) ? null : q.Trim();
            if (q?.Length > 100) throw new ApiException(400, "query_invalid", "搜索内容请限制在100字以内");
            if (eventState is not (null or "all" or "upcoming" or "ended" or "cancelled" or "history" or "feedback" or "recurring"))
                throw new ApiException(400, "event_state_invalid", "请选择有效活动状态");
            var rows = await db.QueryAsync(
                $"""
                WITH records AS (
                SELECT e.id, e.organizer_user_id, e.title, e.description, e.created_at,
                       e.status AS event_status, e.visibility, e.cancellation_reason,
                       e.cover_media_id, e.cover_review_status, e.cover_review_reason,
                       {ActivityQueries.CoverThumbnail},
                       (e.recurrence_id IS NOT NULL) AS is_recurring,
                       {ActivityQueries.SeriesActivity},
                       {ActivityQueries.CoverCategoryCodes},
                       e.city_code, e.district_code, e.approval_mode,
                       e.capacity, e.approved_count, e.min_age, e.max_age,
                       e.price_min, e.price_max, e.price_amount, e.price_currency,
                       CASE WHEN e.organizer_user_id=@userId THEN (
                           SELECT count(*) FROM event_member applicant
                           WHERE applicant.event_id=e.id AND applicant.status='applied' AND applicant.left_at IS NULL
                       ) END AS pending_count,
                       em.status AS membership_status, em.withdrawal_reason, em.member_role, em.checked_in_at,
                       s.starts_at, s.ends_at,
                       COALESCE(s.ends_at <= now(), false)
                           AND e.status <> 'cancelled'
                           AND em.status IN ('approved', 'attended') AND em.left_at IS NULL
                           AND e.organizer_user_id <> @userId
                           AND NOT EXISTS (
                               SELECT 1 FROM endorsement en
                               WHERE en.context_event_id=e.id AND en.from_user_id=@userId
                                 AND en.target_type='activity' AND en.target_id=e.id
                           ) AS feedback_pending,
                       COALESCE(e.custom_subcategory, c.name_zh_cn) AS category_name, c.icon AS category_icon, (SELECT ea.image_url FROM emoji_asset ea WHERE ea.is_active AND (ea.key=c.icon_key OR ea.emoji=replace(replace(c.icon,'️',''),'︎','')) ORDER BY (ea.key=c.icon_key) DESC NULLS LAST LIMIT 1) AS category_icon_url,
                       city.name_zh_cn AS city_name,
                       city.name_ko_kr AS city_name_ko_kr,
                       city.name_en_us AS city_name_en_us,
                       district.name_zh_cn AS district_name,
                       district.name_ko_kr AS district_name_ko_kr,
                       district.name_en_us AS district_name_en_us,
                       municipality.code AS municipality_code,
                       municipality.name_zh_cn AS municipality_name,
                       municipality.name_ko_kr AS municipality_name_ko_kr,
                       municipality.name_en_us AS municipality_name_en_us
                FROM event_member em
                JOIN event e ON e.id=em.event_id
                JOIN category c ON c.id=e.category_id
                {ActivityQueries.CoverCategoryJoins}
                {ActivityQueries.CoverMediaJoin}
                LEFT JOIN administrative_region city ON city.code=e.city_code
                LEFT JOIN administrative_region district ON district.code=e.district_code
                LEFT JOIN administrative_region municipality ON district.level=3 AND municipality.code=district.parent_code
                LEFT JOIN LATERAL (
                    SELECT min(starts_at) AS starts_at, max(ends_at) AS ends_at
                    FROM event_schedule WHERE event_id=e.id
                ) s ON true
                WHERE em.user_id=@userId
                  AND (@status IS NULL OR em.status=@status)
                  AND (NOT @confirmedOnly OR e.organizer_user_id=@userId
                       OR (em.status IN ('approved','attended') AND em.left_at IS NULL))
                  AND e.deleted_at IS NULL
                )
                SELECT * FROM records
                WHERE (@q IS NULL OR title ILIKE '%'||@q||'%' OR description ILIKE '%'||@q||'%')
                  AND (@owned::boolean IS NULL OR (organizer_user_id=@userId)=@owned)
                  AND (@eventState IS NULL OR @eventState='all'
                    OR (@eventState='cancelled' AND event_status='cancelled')
                    OR (@eventState='recurring' AND is_recurring)
                    OR (@eventState='feedback' AND feedback_pending)
                    OR (@eventState='upcoming' AND event_status NOT IN ('cancelled','completed') AND (ends_at IS NULL OR ends_at>now()))
                    OR (@eventState='ended' AND event_status<>'cancelled' AND (event_status='completed' OR ends_at<=now()))
                    OR (@eventState='history' AND (event_status IN ('cancelled','completed') OR ends_at<=now())))
                  AND (NOT @hasCursor OR (COALESCE(starts_at,@epoch),id) < (@cursorStart,@cursorId))
                ORDER BY COALESCE(starts_at,@epoch) DESC,id DESC
                LIMIT @take
                """, new { userId, status, q, owned, eventState, confirmedOnly = confirmedOnly == true, epoch = DateTime.UnixEpoch,
                    hasCursor = position is not null, cursorStart = position?.CreatedAt ?? DateTime.UnixEpoch,
                    cursorId = position?.ActivityId ?? Guid.Empty, take = limit.HasValue ? take+1 : int.MaxValue }, ct);
            await ActivityLocalization.AttachAsync(db, rows, ct);
            if (!limit.HasValue) return ApiSupport.Ok(rows);
            var hasMore = rows.Count>take;
            if (hasMore) rows.RemoveAt(rows.Count-1);
            var nextCursor = hasMore ? ActivityCursor.Encode(
                rows[^1]["starts_at"] is DateTime startsAt ? startsAt : DateTime.UnixEpoch,
                (Guid)rows[^1]["id"]!) : null;
            return ApiSupport.Ok(new { items = rows, hasMore, nextCursor });
        });

        api.MapGet("/me/notifications", async (
            HttpContext context, Db db, bool? unreadOnly, bool? announcementsOnly, int? limit, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var take = Math.Clamp(limit ?? 30, 1, 100);
            return ApiSupport.Ok(await db.QueryAsync(
                """
                SELECT id, notification_type, title, body, data, read_at, created_at
                FROM notification
                WHERE user_id=@userId AND deleted_at IS NULL
                  AND (NOT @unreadOnly OR read_at IS NULL)
                  AND (NOT @announcementsOnly OR notification_type='announcement')
                ORDER BY created_at DESC
                LIMIT @limit
                """, new { userId, unreadOnly = unreadOnly ?? false, announcementsOnly = announcementsOnly ?? false, limit = take }, ct));
        });

        api.MapPost("/me/notifications/{id:guid}/read", async (
            Guid id, HttpContext context, Db db,
            RealtimeConnectionManager realtime, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var count = await db.ExecuteAsync(
                "UPDATE notification SET read_at=COALESCE(read_at, now()) WHERE id=@id AND user_id=@userId",
                new { id, userId }, ct);
            if (count == 0) throw new ApiException(404, "notification_not_found", "通知不存在");
            await realtime.PublishAsync([userId], "unread.changed", new { }, ct);
            return ApiSupport.Ok(new { id, read = true });
        });

        api.MapDelete("/me/notifications/{id:guid}", async (
            Guid id, HttpContext context, Db db,
            RealtimeConnectionManager realtime, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var updated = await db.ExecuteAsync(
                """
                UPDATE notification SET deleted_at=now(), read_at=COALESCE(read_at, now())
                WHERE id=@id AND user_id=@userId AND deleted_at IS NULL
                """, new { id, userId }, ct);
            if (updated == 0)
                throw new ApiException(404, "notification_not_found", "通知不存在");
            await realtime.PublishAsync([userId], "notification.removed", new
            {
                notificationId = id
            }, ct);
            return Results.NoContent();
        });

        api.MapPost("/me/notifications/read-all", async (
            HttpContext context, Db db,
            RealtimeConnectionManager realtime, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var count = await db.ExecuteAsync(
                "UPDATE notification SET read_at=now() WHERE user_id=@userId AND read_at IS NULL",
                new { userId }, ct);
            await realtime.PublishAsync([userId], "unread.changed", new { }, ct);
            return ApiSupport.Ok(new { updated = count, readAt = DateTime.UtcNow });
        });

        api.MapPost("/me/push-devices", async (
            HttpContext context, PushDeviceRequest request, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var token = request.RegistrationToken?.Trim();
            var platform = request.Platform?.Trim().ToLowerInvariant();
            if (token is null || token.Length is < 16 or > 4096)
                throw new ApiException(400, "push_token_invalid", "推送设备令牌无效");
            if (platform is not ("android" or "ios" or "web" or "macos"))
                throw new ApiException(400, "push_platform_invalid", "推送设备平台无效");
            var device = await db.QueryOneAsync(
                """
                INSERT INTO push_device (user_id, platform, registration_token)
                VALUES (@userId, @platform, @token)
                ON CONFLICT (registration_token) DO UPDATE SET
                    user_id=EXCLUDED.user_id,
                    platform=EXCLUDED.platform,
                    enabled=true,
                    last_seen_at=now(),
                    updated_at=now()
                RETURNING id, platform, enabled, last_seen_at
                """, new { userId, platform, token }, ct);
            return ApiSupport.Ok(device);
        });

        api.MapPost("/me/push-devices/unregister", async (
            HttpContext context, PushDeviceRequest request, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var token = request.RegistrationToken?.Trim();
            if (string.IsNullOrWhiteSpace(token))
                throw new ApiException(400, "push_token_invalid", "推送设备令牌无效");
            var updated = await db.ExecuteAsync(
                """
                UPDATE push_device SET enabled=false, updated_at=now()
                WHERE user_id=@userId AND registration_token=@token
                """, new { userId, token }, ct);
            return ApiSupport.Ok(new { updated });
        });

        api.MapPost("/blocks/{blockedUserId:guid}", async (
            Guid blockedUserId, HttpContext context, BlockRequest request, Db db,
            RealtimeConnectionManager realtime, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            await db.ExecuteAsync(
                """
                INSERT INTO user_block (blocker_user_id, blocked_user_id, reason_code)
                VALUES (@userId, @blockedUserId, @reasonCode)
                ON CONFLICT (blocker_user_id, blocked_user_id)
                DO UPDATE SET reason_code=EXCLUDED.reason_code
                """, new { userId, blockedUserId, reasonCode = request.ReasonCode }, ct);
            await realtime.PublishAsync([userId, blockedUserId], "conversation.changed", new { }, ct);
            return ApiSupport.Ok(new { blockedUserId, blocked = true });
        });

        api.MapDelete("/blocks/{blockedUserId:guid}", async (
            Guid blockedUserId, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            await db.ExecuteAsync(
                "DELETE FROM user_block WHERE blocker_user_id=@userId AND blocked_user_id=@blockedUserId",
                new { userId, blockedUserId }, ct);
            return Results.NoContent();
        });

        api.MapDelete("/me", async (
            HttpContext context,
            AccountDeletionService deletion,
            CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var result = await deletion.DeleteAsync(userId, ct)
                ?? throw new ApiException(404, "user_not_found", "用户不存在或已经注销");

            return ApiSupport.Ok(new
            {
                status = "deleted",
                deletedAt = result.DeletedAt,
                avatarCleanupPending = !result.AvatarFilesDeleted,
                retained = "仅保留已匿名化的活动历史与安全审计记录"
            });
        });

        return api;
    }

    private static string? EmptyToNull(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();

    private static async Task<Guid?> ResolveAvatarId(
        Db db, Guid? avatarId, CancellationToken ct)
    {
        if (!avatarId.HasValue)
            return await db.ScalarAsync<Guid>(
                """
                SELECT id FROM system_avatar
                WHERE is_active=true ORDER BY sort_order, created_at LIMIT 1
                """, cancellationToken: ct);
        var exists = await db.ScalarAsync<int>(
            "SELECT count(*) FROM system_avatar WHERE id=@avatarId AND is_active=true",
            new { avatarId }, ct);
        if (exists == 0)
            throw new ApiException(400, "avatar_invalid", "所选系统头像不存在或已停用");
        return avatarId;
    }

    private static string NormalizeLocale(string? locale) =>
        locale?.ToLowerInvariant().StartsWith("en") == true ? "en"
        : locale?.ToLowerInvariant().StartsWith("ko") == true ? "ko"
        : "zh";

    private static void ValidateCredentials(string? nickname, string? email, string? password)
    {
        if (nickname is null || nickname.Length is < 2 or > 30)
            throw new ApiException(400, "nickname_invalid", "昵称长度需要为 2–30 个字符");
        if (email is null || email.Length > 254
            || !System.Net.Mail.MailAddress.TryCreate(email, out _))
            throw new ApiException(400, "email_invalid", "请输入有效邮箱");
        if (password is null || password.Length is < 8 or > 128
            || !password.Any(char.IsLetter) || !password.Any(char.IsDigit))
            throw new ApiException(400, "password_weak", "密码需为 8–128 位，并同时包含字母和数字");
    }
}

public sealed record RegisterRequest(string? Nickname, string? Email, string? Password, Guid? AvatarId,
    bool AgeConfirmed = false, bool PrivacyAcknowledged = false, string? PrivacyVersion = null, bool RememberMe = false);
public sealed record LoginRequest(string? Email, string? Password, bool RememberMe = false);
public sealed record SystemAvatarRequest(Guid? AvatarId);
public sealed record DevLoginRequest(string Nickname, string? CityCode);
public sealed record UpdateProfileRequest(
    string? Nickname,
    string? AvatarUrl,
    string? Bio,
    string? CityCode,
    string? DistrictCode,
    string[]? Languages,
    string? Occupation,
    short? ArrivalYear,
    string? ContactType,
    string? ContactValue);
public sealed record SetInterestsRequest(Guid[] InterestIds);
public sealed record BlockRequest(string? ReasonCode);
public sealed record PushDeviceRequest(string? RegistrationToken, string? Platform);
