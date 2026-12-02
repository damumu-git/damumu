using Muda.Api.Infrastructure;
using System.Text.RegularExpressions;

namespace Muda.Api.Endpoints;

public static class AdminEndpoints
{
    internal static (DateTime? From, DateTime? To) KoreaDateRange(DateOnly? dateFrom, DateOnly? dateTo)
    {
        if (dateFrom > dateTo || dateFrom is { Year: < 1900 } || dateTo is { Year: >= 9999 })
            throw new ApiException(400, "invalid_date_range", "请输入有效的日期区间");
        static DateTime KoreaMidnight(DateOnly day) =>
            new DateTimeOffset(day.ToDateTime(TimeOnly.MinValue), TimeSpan.FromHours(9)).UtcDateTime;
        return (dateFrom is { } first ? KoreaMidnight(first) : null,
            dateTo is { } last ? KoreaMidnight(last.AddDays(1)) : null);
    }

    internal static string SortDirection(string? direction) => direction == "asc" ? "ASC" : "DESC";

    public static RouteGroupBuilder MapAdminEndpoints(this RouteGroupBuilder api)
    {
        var admin = api.MapGroup("/admin").RequireAdmin();

        admin.MapGet("/event-log", async (HttpContext context, Db db, string? level, string? traceId,
            bool? authOnly, int? days, DateTimeOffset? before, long? beforeId, string? sort, string? direction,
            int? offset, DateOnly? dateFrom, DateOnly? dateTo, string? q, CancellationToken ct) =>
        {
            if (level is not (null or "warning" or "error") || traceId?.Length > 80 || q?.Length > 100 ||
                before.HasValue != beforeId.HasValue || beforeId is <= 0)
                throw new ApiException(400, "event_log_filter_invalid", "日志筛选条件无效");
            context.Response.Headers.CacheControl = "no-store";
            const int pageSize = 50;
            var since = DateTime.UtcNow.Date.AddDays(1 - (dateFrom.HasValue || dateTo.HasValue
                ? 93 : Math.Clamp(days ?? 7, 1, 93)));
            var (from, to) = KoreaDateRange(dateFrom, dateTo);
            var skip = Math.Max(offset ?? 0, 0);
            var order = sort switch
            {
                "level" => "level",
                "route" => "source",
                "code" => "code",
                "trace" => "trace_id",
                _ => "occurred_at"
            };
            var directionSql = SortDirection(direction);
            var rows = await db.QueryAsync(
                $"""
                SELECT occurred_at, id::text AS id, level, source, code, trace_id,
                       http_method, route, status_code, exception_type, fault_site, sql_state
                FROM public.event_log
                WHERE occurred_at >= @since
                  AND (@from IS NULL OR occurred_at>=@from)
                  AND (@to IS NULL OR occurred_at<@to)
                  AND (@level IS NULL OR level = @level)
                  AND (@traceId IS NULL OR trace_id = @traceId)
                  AND (@q IS NULL OR concat_ws(' ', source, route, code, trace_id, http_method)
                       ILIKE '%'||@q||'%')
                  AND (NOT @authOnly OR route LIKE '/api/v1/auth/%')
                  AND (@before IS NULL OR (occurred_at, id) < (@before, @beforeId))
                ORDER BY {order} {directionSql} NULLS LAST, event_log.id DESC
                LIMIT @take OFFSET @skip
                """, new { since, level, traceId, q, authOnly = authOnly == true,
                    before = before?.UtcDateTime, beforeId, from, to, skip, take = pageSize + 1 }, ct);
            if (rows.Count <= pageSize) return ApiSupport.Ok(rows, new { next = (object?)null });
            rows.RemoveAt(pageSize);
            var last = rows[^1];
            return ApiSupport.Ok(rows, new { next = sort is null ? (object)new { before = last["occurred_at"], beforeId = last["id"] } : new { offset = skip + pageSize } });
        });

        admin.MapGet("/dashboard", async (Db db, CancellationToken ct) =>
        {
            var metrics = await db.QueryOneAsync(
                """
                SELECT
                    (SELECT count(*) FROM app_user WHERE deleted_at IS NULL) AS total_users,
                    (SELECT count(*) FROM app_user WHERE created_at >= now()-interval '7 days') AS new_users_7d,
                    (SELECT count(*) FROM event WHERE deleted_at IS NULL) AS total_events,
                    (SELECT count(*) FROM event WHERE status IN ('published','full')) AS active_events,
                    (SELECT count(*) FROM report WHERE status IN ('submitted','triaged','investigating','appealed')) AS open_reports,
                    (SELECT count(*) FROM event_member WHERE status='attended') AS total_checkins,
                    (SELECT count(*) FROM message WHERE created_at >= now()-interval '24 hours') AS messages_24h
                """, cancellationToken: ct);
            var trend = await db.QueryAsync(
                """
                WITH days AS (
                    SELECT generate_series(
                        current_date - interval '6 days',
                        current_date,
                        interval '1 day'
                    )::date AS day
                )
                SELECT d.day,
                       (SELECT count(*) FROM app_user u WHERE u.created_at::date=d.day) AS users,
                       (SELECT count(*) FROM event e WHERE e.created_at::date=d.day) AS events,
                       (SELECT count(*) FROM event_member em WHERE em.created_at::date=d.day) AS applications
                FROM days d ORDER BY d.day
                """, cancellationToken: ct);
            var recentEvents = await db.QueryAsync(
                """
                SELECT e.id, e.title, e.status, e.city_code, e.district_code,
                       e.approved_count, e.capacity, e.created_at,
                       up.nickname AS organizer_name, s.starts_at
                FROM event e
                LEFT JOIN user_profile up ON up.user_id=e.organizer_user_id
                LEFT JOIN LATERAL (
                    SELECT starts_at FROM event_schedule
                    WHERE event_id=e.id ORDER BY starts_at LIMIT 1
                ) s ON true
                WHERE e.deleted_at IS NULL
                ORDER BY e.created_at DESC LIMIT 6
                """, cancellationToken: ct);
            var priorityReports = await db.QueryAsync(
                """
                SELECT r.id, r.target_type, r.category_code, r.priority, r.status,
                       r.created_at, up.nickname AS reporter_name
                FROM report r
                LEFT JOIN user_profile up ON up.user_id=r.reporter_user_id
                WHERE r.status IN ('submitted','triaged','investigating','appealed')
                ORDER BY r.priority, r.created_at LIMIT 6
                """, cancellationToken: ct);
            return ApiSupport.Ok(new { metrics, trend, recentEvents, priorityReports });
        });

        admin.MapGet("/users", async (
            Db db, string? q, string? status, string? role, int? limit, int? offset, string? sort, string? direction,
            DateOnly? dateFrom, DateOnly? dateTo, CancellationToken ct) =>
        {
            var take = Math.Clamp(limit ?? 30, 1, 100);
            var skip = Math.Max(offset ?? 0, 0);
            var (from, to) = KoreaDateRange(dateFrom, dateTo);
            var order = sort switch
            {
                "name" => "p.nickname",
                "region" => "COALESCE(p.home_region_code,p.district_code,p.city_code)",
                "trust" => "trust_score",
                "attendance" => "attended_count",
                "reports" => "report_count",
                "status" => "u.status",
                _ => "u.created_at"
            };
            var directionSql = SortDirection(direction);
            var rows = await db.QueryAsync(
                $"""
                SELECT u.id, u.status, u.role, u.locale, u.last_login_at, u.created_at,
                       p.nickname, p.avatar_url, p.city_code, p.district_code,
                       d.level AS member_level,d.name_zh_cn AS member_level_name,
                       COALESCE(sa.image_url, CASE
                           WHEN p.avatar_url LIKE '/uploads/%' THEN p.avatar_url
                           ELSE NULL
                       END) AS "avatarImageUrl",
                       COALESCE(ts.score, 0) AS trust_score,
                       COALESCE(ts.attended_count, 0) AS attended_count,
                       COALESCE(ts.no_show_count, 0) AS no_show_count,
                       (SELECT count(*) FROM report r WHERE r.reported_user_id=u.id) AS report_count
                FROM app_user u
                LEFT JOIN user_profile p ON p.user_id=u.id
                LEFT JOIN member_level_definition d ON d.level=member_level(u.id)
                LEFT JOIN system_avatar sa ON p.avatar_url='system:'||sa.id::text
                LEFT JOIN trust_snapshot ts ON ts.user_id=u.id
                WHERE u.deleted_at IS NULL
                  AND (@q IS NULL OR p.nickname ILIKE '%'||@q||'%' OR u.id::text ILIKE '%'||@q||'%' OR EXISTS (
                       SELECT 1 FROM administrative_region qr
                       LEFT JOIN administrative_region region_parent ON region_parent.code=qr.parent_code
                       LEFT JOIN administrative_region region_province ON region_province.code=region_parent.parent_code
                       WHERE qr.code IN (p.city_code,p.district_code,p.home_region_code)
                         AND concat_ws(' ', qr.code, qr.name_zh_cn, qr.name_ko_kr, qr.name_en_us,
                             region_parent.code, region_parent.name_zh_cn, region_parent.name_ko_kr, region_parent.name_en_us,
                             region_province.code, region_province.name_zh_cn, region_province.name_ko_kr, region_province.name_en_us)
                             ILIKE '%'||@q||'%'
                   ))
                  AND (@from IS NULL OR u.created_at>=@from)
                  AND (@to IS NULL OR u.created_at<@to)
                  AND (@status IS NULL OR u.status=@status)
                  AND (@role IS NULL OR u.role=@role)
                ORDER BY {order} {directionSql} NULLS LAST, u.id DESC
                LIMIT @limit OFFSET @offset
                """, new { q, from, to, status, role, limit = take, offset = skip }, ct);
            var total = await db.ScalarAsync<long>(
                """
                SELECT count(*)
                FROM app_user u LEFT JOIN user_profile p ON p.user_id=u.id
                WHERE u.deleted_at IS NULL
                  AND (@q IS NULL OR p.nickname ILIKE '%'||@q||'%' OR u.id::text ILIKE '%'||@q||'%' OR EXISTS (
                       SELECT 1 FROM administrative_region qr
                       LEFT JOIN administrative_region region_parent ON region_parent.code=qr.parent_code
                       LEFT JOIN administrative_region region_province ON region_province.code=region_parent.parent_code
                       WHERE qr.code IN (p.city_code,p.district_code,p.home_region_code)
                         AND concat_ws(' ', qr.code, qr.name_zh_cn, qr.name_ko_kr, qr.name_en_us,
                             region_parent.code, region_parent.name_zh_cn, region_parent.name_ko_kr, region_parent.name_en_us,
                             region_province.code, region_province.name_zh_cn, region_province.name_ko_kr, region_province.name_en_us)
                             ILIKE '%'||@q||'%'
                   ))
                  AND (@from IS NULL OR u.created_at>=@from)
                  AND (@to IS NULL OR u.created_at<@to)
                  AND (@status IS NULL OR u.status=@status)
                  AND (@role IS NULL OR u.role=@role)
                """, new { q, from, to, status, role }, ct);
            return ApiSupport.Ok(rows, new { total, limit = take, offset = skip });
        });

        admin.MapGet("/users/{id:guid}", async (Guid id, Db db, CancellationToken ct) =>
        {
            var user = await db.QueryOneAsync(
                """
                SELECT u.*, p.nickname, p.avatar_url, p.bio, p.city_code, p.district_code,
                       d.level AS member_level,d.name_zh_cn AS member_level_name,
                       member_automatic_level(u.id) AS automatic_level,g.level AS granted_level,
                       COALESCE(sa.image_url, CASE
                           WHEN p.avatar_url LIKE '/uploads/%' THEN p.avatar_url
                           ELSE NULL
                       END) AS "avatarImageUrl",
                       p.languages, p.gender, p.occupation, p.arrival_year,
                       ts.score AS trust_score, ts.review_count, ts.attended_count,
                       ts.no_show_count, ts.organized_count, ts.tag_counts,
                       (SELECT count(*) FROM endorsement en WHERE en.target_user_id=u.id) AS like_count
                FROM app_user u
                LEFT JOIN user_profile p ON p.user_id=u.id
                LEFT JOIN member_level_definition d ON d.level=member_level(u.id)
                LEFT JOIN member_level_grant g ON g.user_id=u.id
                LEFT JOIN system_avatar sa ON p.avatar_url='system:'||sa.id::text
                LEFT JOIN trust_snapshot ts ON ts.user_id=u.id
                WHERE u.id=@id
                """, new { id }, ct);
            if (user is null) throw new ApiException(404, "user_not_found", "用户不存在");
            var events = await db.QueryAsync(
                """
                SELECT e.id, e.title, e.status AS event_status, em.status AS member_status,
                       em.member_role, em.checked_in_at, em.created_at
                FROM event_member em JOIN event e ON e.id=em.event_id
                WHERE em.user_id=@id ORDER BY em.created_at DESC LIMIT 20
                """, new { id }, ct);
            var reports = await db.QueryAsync(
                """
                SELECT id, target_type, category_code, description, priority, status,
                       resolution_code, created_at, resolved_at
                FROM report WHERE reported_user_id=@id ORDER BY created_at DESC LIMIT 20
                """, new { id }, ct);
            var positiveTags = await db.QueryAsync(
                """
                SELECT tag_code, count(*) AS count
                FROM endorsement WHERE target_user_id=@id
                GROUP BY tag_code ORDER BY count(*) DESC, tag_code LIMIT 8
                """, new { id }, ct);
            return ApiSupport.Ok(new { user, events, reports, positiveTags });
        });

        admin.MapPatch("/users/{id:guid}/status", async (
            Guid id, AdminUserStatusRequest request, Db db, CancellationToken ct) =>
        {
            if (request.Status is not ("active" or "suspended" or "banned"))
                throw new ApiException(400, "invalid_status", "不支持的用户状态");
            var user = await db.QueryOneAsync(
                """
                UPDATE app_user SET status=@status
                WHERE id=@id AND deleted_at IS NULL
                RETURNING id, status, role, row_version, updated_at
                """, new { id, request.Status }, ct);
            if (user is null) throw new ApiException(404, "user_not_found", "用户不存在");
            await WriteAudit(db, request.ActorUserId, "admin.user.status_changed", "user", id,
                new { request.Status, request.Reason }, ct);
            return ApiSupport.Ok(user);
        });

        admin.MapGet("/events", async (
            Db db, string? q, string? status, string? city, string? coverReview, int? limit, int? offset, string? sort, string? direction,
            DateOnly? dateFrom, DateOnly? dateTo, CancellationToken ct) =>
        {
            var take = Math.Clamp(limit ?? 30, 1, 100);
            var skip = Math.Max(offset ?? 0, 0);
            var (from, to) = KoreaDateRange(dateFrom, dateTo);
            var order = sort switch
            {
                "title" => "e.title",
                "organizer" => "up.nickname",
                "starts" => "s.starts_at",
                "attendance" => "e.approved_count",
                "reports" => "report_count",
                "status" => "e.status",
                _ => "e.created_at"
            };
            var directionSql = SortDirection(direction);
            var rows = await db.QueryAsync(
                $"""
                SELECT e.id, e.title, e.status, e.visibility, e.city_code, e.district_code,
                       e.capacity, e.approved_count, e.waitlist_count,
                       e.min_age, e.max_age, e.price_min, e.price_max, e.price_amount,
                       e.created_at, e.published_at, e.row_version, e.cover_media_id, e.cover_review_status,
                       COALESCE(e.custom_subcategory, c.name_zh_cn) AS category_name,
                       c.icon AS category_icon, (SELECT ea.image_url FROM emoji_asset ea WHERE ea.is_active AND (ea.key=c.icon_key OR ea.emoji=replace(replace(c.icon,'️',''),'︎','')) ORDER BY (ea.key=c.icon_key) DESC NULLS LAST LIMIT 1) AS category_icon_url,
                       p.name AS place_name, up.nickname AS organizer_name,
                       s.starts_at, s.ends_at,
                       (SELECT count(*) FROM report r WHERE r.target_type IN ('event','activity') AND r.target_id=e.id) AS report_count
                FROM event e
                JOIN category c ON c.id=e.category_id
                LEFT JOIN place p ON p.id=e.place_id
                LEFT JOIN user_profile up ON up.user_id=e.organizer_user_id
                LEFT JOIN LATERAL (
                    SELECT starts_at, ends_at FROM event_schedule
                    WHERE event_id=e.id ORDER BY starts_at LIMIT 1
                ) s ON true
                WHERE e.deleted_at IS NULL
                  AND (@q IS NULL OR e.title ILIKE '%'||@q||'%' OR e.id::text ILIKE '%'||@q||'%'
                       OR up.nickname ILIKE '%'||@q||'%' OR e.organizer_user_id::text ILIKE '%'||@q||'%'
                       OR p.name ILIKE '%'||@q||'%' OR EXISTS (
                       SELECT 1 FROM administrative_region qr
                       LEFT JOIN administrative_region region_parent ON region_parent.code=qr.parent_code
                       LEFT JOIN administrative_region region_province ON region_province.code=region_parent.parent_code
                       WHERE qr.code IN (e.city_code,e.district_code)
                         AND concat_ws(' ', qr.code, qr.name_zh_cn, qr.name_ko_kr, qr.name_en_us,
                             region_parent.code, region_parent.name_zh_cn, region_parent.name_ko_kr, region_parent.name_en_us,
                             region_province.code, region_province.name_zh_cn, region_province.name_ko_kr, region_province.name_en_us)
                             ILIKE '%'||@q||'%'
                   ))
                  AND ((@from IS NULL AND @to IS NULL) OR EXISTS (
                      SELECT 1 FROM event_schedule schedule
                      WHERE schedule.event_id=e.id
                        AND (@from IS NULL OR schedule.starts_at>=@from)
                        AND (@to IS NULL OR schedule.starts_at<@to)
                  ))
                  AND (@status IS NULL OR e.status=@status)
                  AND (@city IS NULL OR e.city_code=@city)
                  AND (@coverReview IS NULL OR (e.cover_media_id IS NOT NULL AND e.cover_review_status=@coverReview))
                ORDER BY {order} {directionSql} NULLS LAST, e.id DESC
                LIMIT @limit OFFSET @offset
                """, new { q, from, to, status, city, coverReview, limit = take, offset = skip }, ct);
            var total = await db.ScalarAsync<long>(
                """
                SELECT count(*) FROM event e
                LEFT JOIN place p ON p.id=e.place_id
                LEFT JOIN user_profile up ON up.user_id=e.organizer_user_id
                WHERE e.deleted_at IS NULL
                  AND (@q IS NULL OR e.title ILIKE '%'||@q||'%' OR e.id::text ILIKE '%'||@q||'%'
                       OR up.nickname ILIKE '%'||@q||'%' OR e.organizer_user_id::text ILIKE '%'||@q||'%'
                       OR p.name ILIKE '%'||@q||'%' OR EXISTS (
                       SELECT 1 FROM administrative_region qr
                       LEFT JOIN administrative_region region_parent ON region_parent.code=qr.parent_code
                       LEFT JOIN administrative_region region_province ON region_province.code=region_parent.parent_code
                       WHERE qr.code IN (e.city_code,e.district_code)
                         AND concat_ws(' ', qr.code, qr.name_zh_cn, qr.name_ko_kr, qr.name_en_us,
                             region_parent.code, region_parent.name_zh_cn, region_parent.name_ko_kr, region_parent.name_en_us,
                             region_province.code, region_province.name_zh_cn, region_province.name_ko_kr, region_province.name_en_us)
                             ILIKE '%'||@q||'%'
                   ))
                  AND ((@from IS NULL AND @to IS NULL) OR EXISTS (
                      SELECT 1 FROM event_schedule schedule
                      WHERE schedule.event_id=e.id
                        AND (@from IS NULL OR schedule.starts_at>=@from)
                        AND (@to IS NULL OR schedule.starts_at<@to)
                  ))
                  AND (@status IS NULL OR e.status=@status)
                  AND (@city IS NULL OR e.city_code=@city)
                  AND (@coverReview IS NULL OR (e.cover_media_id IS NOT NULL AND e.cover_review_status=@coverReview))
                """, new { q, from, to, status, city, coverReview }, ct);
            return ApiSupport.Ok(rows, new { total, limit = take, offset = skip });
        });

        admin.MapGet("/events/{id:guid}", async (Guid id, Db db, CancellationToken ct) =>
        {
            var item = await db.QueryOneAsync(
                """
                SELECT e.*, COALESCE(e.custom_subcategory, c.name_zh_cn) AS category_name,
                       c.icon AS category_icon, (SELECT ea.image_url FROM emoji_asset ea WHERE ea.is_active AND (ea.key=c.icon_key OR ea.emoji=replace(replace(c.icon,'️',''),'︎','')) ORDER BY (ea.key=c.icon_key) DESC NULLS LAST LIMIT 1) AS category_icon_url, p.name AS place_name,
                       p.address_public, up.nickname AS organizer_name,
                       up.avatar_url AS organizer_avatar,
                       COALESCE(ts.score, 0) AS organizer_trust_score,
                       (SELECT count(*) FROM report r
                        WHERE r.target_type IN ('event','activity') AND r.target_id=e.id) AS report_count
                FROM event e
                JOIN category c ON c.id=e.category_id
                LEFT JOIN place p ON p.id=e.place_id
                LEFT JOIN user_profile up ON up.user_id=e.organizer_user_id
                LEFT JOIN trust_snapshot ts ON ts.user_id=e.organizer_user_id
                WHERE e.id=@id AND e.deleted_at IS NULL
                """, new { id }, ct);
            if (item is null) throw new ApiException(404, "event_not_found", "活动不存在");
            var schedules = await db.QueryAsync(
                """
                SELECT id, starts_at, ends_at, timezone, status,
                       check_in_opens_at, check_in_closes_at
                FROM event_schedule WHERE event_id=@id ORDER BY starts_at
                """, new { id }, ct);
            var members = await db.QueryAsync(
                """
                SELECT em.user_id, em.member_role, em.status, em.party_size,
                       em.application_note, em.rejection_reason, em.joined_at,
                       em.checked_in_at, em.created_at, up.nickname, up.avatar_url,
                       COALESCE(ts.score, 0) AS trust_score
                FROM event_member em
                LEFT JOIN user_profile up ON up.user_id=em.user_id
                LEFT JOIN trust_snapshot ts ON ts.user_id=em.user_id
                WHERE em.event_id=@id ORDER BY em.created_at
                """, new { id }, ct);
            var reports = await db.QueryAsync(
                """
                SELECT r.id, r.reporter_user_id, r.category_code, r.description,
                       r.priority, r.status, r.resolution_code, r.created_at,
                       reporter.nickname AS reporter_name
                FROM report r
                LEFT JOIN user_profile reporter ON reporter.user_id=r.reporter_user_id
                WHERE r.target_type IN ('event','activity') AND r.target_id=@id
                ORDER BY r.created_at DESC LIMIT 50
                """, new { id }, ct);
            var actions = await db.QueryAsync(
                """
                SELECT id, action_type, reason_code, reason_note, created_at
                FROM moderation_action
                WHERE target_type IN ('event','activity') AND target_id=@id
                ORDER BY created_at DESC LIMIT 30
                """, new { id }, ct);
            var coverReviews = await db.QueryAsync(
                """
                SELECT media_asset_id, status, reason, submitted_at, reviewed_at
                FROM event_cover_review
                WHERE event_id=@id
                ORDER BY submitted_at DESC
                """, new { id }, ct);
            return ApiSupport.Ok(new { item, schedules, members, reports, actions, coverReviews });
        });

        admin.MapGet("/event-cover-review/count", async (Db db, CancellationToken ct) =>
            ApiSupport.Ok(await db.ScalarAsync<long>(
                """
                SELECT count(*) FROM event
                WHERE cover_media_id IS NOT NULL AND deleted_at IS NULL AND cover_review_status='pending'
                """, cancellationToken: ct)));

        admin.MapGet("/events/{id:guid}/cover", async (
            Guid id, HttpContext context, Db db, MediaStorage media, CancellationToken ct) =>
        {
            var key = await db.ScalarAsync<string>(
                """
                SELECT ma.storage_key FROM event e JOIN media_asset ma ON ma.id=e.cover_media_id
                WHERE e.id=@id AND e.deleted_at IS NULL AND ma.status='ready' AND ma.deleted_at IS NULL
                """, new { id }, ct);
            var path = key is null ? null : media.GetPath(key);
            if (path is null || !File.Exists(path))
                throw new ApiException(404, "media_not_found", "活动图片不存在");
            context.Response.Headers.CacheControl = "private,no-store";
            context.Response.Headers["X-Content-Type-Options"] = "nosniff";
            return Results.File(path, "image/jpeg");
        });

        admin.MapPatch("/events/{id:guid}/cover-review", async (
            Guid id, AdminCoverReviewRequest request, Db db,
            RealtimeConnectionManager realtime, PushNotificationService push,
            CancellationToken ct) =>
        {
            var reason = request.Reason?.Trim();
            if (request.Status is not ("approved" or "rejected") ||
                reason?.Length > 500 || (request.Status == "rejected" && string.IsNullOrEmpty(reason)))
                throw new ApiException(400, "invalid_cover_review", "审核状态无效或缺少驳回原因");
            if (request.ExpectedStatus != "pending")
                throw new ApiException(409, "cover_already_reviewed", "该图片已完成审核，不能重复修改结果");
            var item = await db.QueryOneAsync(
                """
                WITH changed AS (
                    UPDATE event SET cover_review_status=@status,
                        cover_review_reason=@reason
                    WHERE id=@id AND cover_media_id=@coverMediaId AND deleted_at IS NULL
                      AND cover_review_status='pending'
                    RETURNING id, organizer_user_id, title, cover_media_id,
                              cover_review_status, cover_review_reason
                ), reviewed AS (
                    UPDATE event_cover_review review
                    SET status=changed.cover_review_status,
                        reason=changed.cover_review_reason,
                        reviewed_at=now()
                    FROM changed
                    WHERE review.media_asset_id=changed.cover_media_id
                      AND review.status='pending'
                    RETURNING review.media_asset_id
                ), logged AS (
                    INSERT INTO audit_log(actor_role, action, target_type, target_id, metadata)
                    SELECT 'admin', 'admin.event.cover_reviewed', 'event', id,
                           jsonb_build_object('status', @status, 'reason', @reason,
                                              'coverMediaId', cover_media_id)
                    FROM changed
                    RETURNING id
                ), notified AS (
                    INSERT INTO notification (user_id, notification_type, title, body, data)
                    SELECT organizer_user_id, 'event_cover_reviewed',
                           CASE WHEN @status='approved' THEN '活动图片已通过审核'
                                ELSE '活动图片需要更换' END,
                           CASE WHEN @status='approved'
                                THEN '你发布的「' || title || '」图片已通过审核'
                                ELSE '你发布的「' || title || '」图片未通过审核：' || @reason END,
                           jsonb_build_object('eventId', id, 'status', @status)
                    FROM changed
                )
                SELECT id, organizer_user_id, title, cover_review_status,
                       cover_review_reason FROM changed
                """, new { id, request.CoverMediaId, request.Status, reason }, ct);
            if (item is null)
                throw new ApiException(409, "cover_already_reviewed", "活动图片已变更或已完成审核，请刷新");
            var organizerId = (Guid)item["organizer_user_id"]!;
            var approved = request.Status == "approved";
            await realtime.PublishAsync([organizerId], "notification.created", new
            {
                notificationType = "event_cover_reviewed",
                eventId = id,
                status = request.Status
            }, ct);
            await push.SendToUsersAsync(db, [organizerId],
                approved ? "活动图片已通过审核" : "活动图片需要更换",
                approved
                    ? $"你发布的「{item["title"]}」图片已通过审核"
                    : $"你发布的「{item["title"]}」图片未通过审核：{reason}",
                new Dictionary<string, string>
                {
                    ["type"] = "notification.created",
                    ["notificationType"] = "event_cover_reviewed",
                    ["eventId"] = id.ToString()
                }, ct);
            return ApiSupport.Ok(new
            {
                status = item["cover_review_status"],
                reason = item["cover_review_reason"]
            });
        });

        admin.MapPost("/events/bulk-moderation", async (
            AdminBulkEventRequest request, Db db, CancellationToken ct) =>
        {
            var reason = request.Reason?.Trim();
            if (request.Ids is not { Length: > 0 and <= 100 } ||
                request.Action is not ("hide" or "delete") || string.IsNullOrEmpty(reason) || reason.Length > 500)
                throw new ApiException(400, "invalid_bulk_moderation", "请选择 1–100 场活动并填写处置原因");
            var ids = request.Ids.Distinct().ToArray();
            var updated = await db.ExecuteAsync(
                """
                WITH changed AS (
                    UPDATE event SET status='hidden',
                        deleted_at=CASE WHEN @action='delete' THEN now() ELSE deleted_at END
                    WHERE id=ANY(@ids) AND deleted_at IS NULL
                      AND (@action='delete' OR status<>'hidden')
                    RETURNING id
                )
                INSERT INTO audit_log(actor_role, action, target_type, target_id, metadata)
                SELECT 'admin', 'admin.event.' || @action, 'event', id,
                       jsonb_build_object('reason', @reason)
                FROM changed
                """, new { ids, request.Action, reason }, ct);
            return ApiSupport.Ok(new { updated, skipped = ids.Length - updated });
        });

        admin.MapPost("/events/{id:guid}/members/{memberUserId:guid}/approve", async (
            Guid id,
            Guid memberUserId,
            AdminApplicationApprovalRequest request,
            Db db,
            RealtimeConnectionManager realtime,
            PushNotificationService push,
            CancellationToken ct) =>
        {
            var member = await db.ReviewMemberAsAdminAsync(
                id, memberUserId, request.ActorUserId, ct);
            await EventEndpoints.PublishReviewAsync(
                db, realtime, push, id, memberUserId, true, null, ct);
            await WriteAudit(db, request.ActorUserId, "admin.event.application_approved",
                "event", id, new { memberUserId }, ct);
            return ApiSupport.Ok(member);
        });

        admin.MapPatch("/events/{id:guid}/moderation", async (
            Guid id, AdminEventModerationRequest request, Db db, CancellationToken ct) =>
        {
            if (request.Status is not ("published" or "hidden" or "cancelled"))
                throw new ApiException(400, "invalid_status", "不支持的活动处置状态");
            var item = await db.QueryOneAsync(
                """
                UPDATE event
                SET status=@status,
                    cancellation_reason=CASE WHEN @status='cancelled' THEN @reason ELSE cancellation_reason END,
                    cancelled_at=CASE WHEN @status='cancelled' THEN now() ELSE cancelled_at END
                WHERE id=@id AND deleted_at IS NULL
                RETURNING id, title, status, visibility, row_version, updated_at
                """, new { id, request.Status, request.Reason }, ct);
            if (item is null) throw new ApiException(404, "event_not_found", "活动不存在");
            if (request.ActorUserId.HasValue)
            {
                await db.ExecuteAsync(
                    """
                    INSERT INTO moderation_action (
                        moderator_user_id, target_type, target_id, action_type, reason_code, reason_note
                    )
                    VALUES (@actorUserId, 'event', @id, @actionType, @reasonCode, @reason)
                    """, new
                    {
                        request.ActorUserId,
                        id,
                        actionType = request.Status == "published" ? "restore" : request.Status == "hidden" ? "hide" : "remove",
                        reasonCode = request.ReasonCode ?? "admin_decision",
                        request.Reason
                    }, ct);
            }
            await WriteAudit(db, request.ActorUserId, "admin.event.moderated", "event", id,
                new { request.Status, request.Reason }, ct);
            return ApiSupport.Ok(item);
        });

        admin.MapGet("/reports", async (
            Db db, string? status, short? priority, string? targetType,
            int? limit, int? offset, string? q, string? sort, string? direction,
            DateOnly? dateFrom, DateOnly? dateTo, CancellationToken ct) =>
        {
            var take = Math.Clamp(limit ?? 30, 1, 100);
            var skip = Math.Max(offset ?? 0, 0);
            var (from, to) = KoreaDateRange(dateFrom, dateTo);
            var sortColumn = sort switch
            {
                "priority" => "r.priority",
                "date" => "r.created_at",
                "reporter" => "reporter.nickname",
                "target" => "target_summary",
                _ => null
            };
            var order = sortColumn is null ? "r.priority, r.created_at, r.id"
                : $"{sortColumn} {SortDirection(direction)} NULLS LAST, r.id DESC";
            var rows = await db.QueryAsync(
                $"""
                SELECT r.id, r.target_type, r.target_id, r.category_code, r.description,
                       r.priority, r.status, r.assigned_to_user_id, r.resolution_code,
                       r.resolved_at, r.created_at, r.row_version,
                       reporter.nickname AS reporter_name,
                       reported.nickname AS reported_user_name,
                       CASE WHEN r.target_type IN ('event','activity') THEN e.title
                            WHEN r.target_type='message' THEN left(m.body, 100)
                            ELSE NULL END AS target_summary,
                       (SELECT count(*) FROM report_evidence re WHERE re.report_id=r.id) AS evidence_count
                FROM report r
                LEFT JOIN user_profile reporter ON reporter.user_id=r.reporter_user_id
                LEFT JOIN user_profile reported ON reported.user_id=r.reported_user_id
                LEFT JOIN event e ON r.target_type IN ('event','activity') AND e.id=r.target_id
                LEFT JOIN message m ON r.target_type='message' AND m.id=r.target_id
                WHERE (@status IS NULL OR r.status=@status)
                  AND (@q IS NULL OR concat_ws(' ', r.category_code, r.description, reporter.nickname, reported.nickname,
                       e.title, r.target_id::text) ILIKE '%'||@q||'%')
                  AND (@from IS NULL OR r.created_at>=@from)
                  AND (@to IS NULL OR r.created_at<@to)
                  AND (@priority IS NULL OR r.priority=@priority)
                  AND (@targetType IS NULL OR r.target_type=@targetType)
                ORDER BY {order}
                LIMIT @limit OFFSET @offset
                """, new { q, from, to, status, priority, targetType, limit = take, offset = skip }, ct);
            var total = await db.ScalarAsync<long>(
                """
                SELECT count(*) FROM report r
                LEFT JOIN user_profile reporter ON reporter.user_id=r.reporter_user_id
                LEFT JOIN user_profile reported ON reported.user_id=r.reported_user_id
                LEFT JOIN event e ON r.target_type IN ('event','activity') AND e.id=r.target_id
                WHERE (@status IS NULL OR r.status=@status)
                  AND (@q IS NULL OR concat_ws(' ', r.category_code, r.description, reporter.nickname, reported.nickname,
                       e.title, r.target_id::text) ILIKE '%'||@q||'%')
                  AND (@from IS NULL OR r.created_at>=@from)
                  AND (@to IS NULL OR r.created_at<@to)
                  AND (@priority IS NULL OR priority=@priority)
                  AND (@targetType IS NULL OR target_type=@targetType)
                """, new { q, from, to, status, priority, targetType }, ct);
            return ApiSupport.Ok(rows, new { total, limit = take, offset = skip });
        });

        admin.MapGet("/reports/{id:guid}", async (Guid id, Db db, CancellationToken ct) =>
        {
            var report = await db.QueryOneAsync("SELECT * FROM report WHERE id=@id", new { id }, ct);
            if (report is null) throw new ApiException(404, "report_not_found", "举报不存在");
            var evidence = await db.QueryAsync(
                """
                SELECT re.id, re.evidence_type, re.snapshot, re.retention_until, re.created_at,
                       ma.storage_key, ma.mime_type, ma.status AS media_status
                FROM report_evidence re
                LEFT JOIN media_asset ma ON ma.id=re.media_asset_id
                WHERE re.report_id=@id ORDER BY re.created_at
                """, new { id }, ct);
            var actions = await db.QueryAsync(
                """
                SELECT ma.*, up.nickname AS moderator_name
                FROM moderation_action ma
                LEFT JOIN user_profile up ON up.user_id=ma.moderator_user_id
                WHERE ma.report_id=@id ORDER BY ma.created_at
                """, new { id }, ct);
            return ApiSupport.Ok(new { report, evidence, actions });
        });

        admin.MapPatch("/reports/{id:guid}", async (
            Guid id, AdminReportActionRequest request, Db db, CancellationToken ct) =>
        {
            if (request.Status is not ("triaged" or "investigating" or "resolved" or "dismissed"))
                throw new ApiException(400, "invalid_status", "不支持的举报状态");
            var report = await db.QueryOneAsync(
                """
                UPDATE report
                SET status=@status,
                    assigned_to_user_id=COALESCE(@actorUserId, assigned_to_user_id),
                    resolution_code=CASE WHEN @status IN ('resolved','dismissed') THEN @resolutionCode ELSE resolution_code END,
                    resolved_at=CASE WHEN @status IN ('resolved','dismissed') THEN now() ELSE NULL END
                WHERE id=@id AND row_version=@rowVersion
                RETURNING id, status, priority, assigned_to_user_id, resolution_code,
                          resolved_at, row_version, updated_at
                """, new
                {
                    id,
                    request.Status,
                    request.ActorUserId,
                    request.ResolutionCode,
                    request.RowVersion
                }, ct);
            if (report is null)
                throw new ApiException(409, "version_conflict", "举报不存在或已被其他管理员更新");
            await WriteAudit(db, request.ActorUserId, "admin.report.updated", "report", id,
                new { request.Status, request.ResolutionCode, request.Note }, ct);
            return ApiSupport.Ok(report);
        });

        admin.MapGet("/system-avatars", async (Db db, CancellationToken ct) =>
            ApiSupport.Ok(await db.QueryAsync(
                """
                SELECT id, code, name_zh_cn, name_en_us, name_ko_kr,
                       image_url, mime_type, byte_size, width, height,
                       sort_order, is_active, created_at, updated_at
                FROM system_avatar ORDER BY sort_order, created_at
                """, cancellationToken: ct)));

        admin.MapPost("/system-avatars", async (
            HttpContext context, Db db, MediaStorage media, CancellationToken ct) =>
        {
            var form = await context.Request.ReadFormAsync(ct);
            var image = form.Files.GetFile("image")
                ?? throw new ApiException(400, "image_required", "请上传头像图片");
            AvatarImageValidator.Validate(image);
            var code = Required(form["code"].FirstOrDefault(), "请输入头像代码");
            var nameZhCn = Required(form["nameZhCn"].FirstOrDefault(), "请输入中文名称");
            var nameEnUs = Required(form["nameEnUs"].FirstOrDefault(), "请输入英文名称");
            var nameKoKr = Required(form["nameKoKr"].FirstOrDefault(), "请输入韩文名称");
            _ = int.TryParse(form["sortOrder"].FirstOrDefault(), out var sortOrder);

            var id = Guid.NewGuid();
            var directory = media.GetPath("system-avatars");
            Directory.CreateDirectory(directory);
            var fileName = $"{id:N}.jpg";
            var fullPath = Path.Combine(directory, fileName);
            await using (var output = File.Create(fullPath))
                await image.CopyToAsync(output, ct);
            var imageUrl = $"/uploads/system-avatars/{fileName}";

            var item = await db.QueryOneAsync(
                """
                INSERT INTO system_avatar (
                    id, code, name_zh_cn, name_en_us, name_ko_kr,
                    image_url, mime_type, byte_size, width, height, sort_order
                )
                VALUES (
                    @id, @code, @nameZhCn, @nameEnUs, @nameKoKr,
                    @imageUrl, 'image/jpeg', @byteSize, 512, 512, @sortOrder
                )
                RETURNING *
                """, new
                {
                    id, code, nameZhCn, nameEnUs, nameKoKr, imageUrl,
                    byteSize = checked((int)image.Length), sortOrder
                }, ct);
            return ApiSupport.Created($"/api/v1/admin/system-avatars/{id}", item);
        }).DisableAntiforgery();

        admin.MapPatch("/system-avatars/{id:guid}", async (
            Guid id, AdminSystemAvatarRequest request, Db db, CancellationToken ct) =>
        {
            var item = await db.QueryOneAsync(
                """
                UPDATE system_avatar
                SET code=@code,
                    name_zh_cn=@nameZhCn,
                    name_en_us=@nameEnUs,
                    name_ko_kr=@nameKoKr,
                    sort_order=@sortOrder,
                    is_active=@isActive,
                    updated_at=now()
                WHERE id=@id
                RETURNING *
                """, new
                {
                    id, request.Code, request.NameZhCn, request.NameEnUs,
                    request.NameKoKr, request.SortOrder, request.IsActive
                }, ct);
            if (item is null) throw new ApiException(404, "avatar_not_found", "系统头像不存在");
            return ApiSupport.Ok(item);
        });

        admin.MapGet("/categories", async (Db db, CancellationToken ct) =>
            ApiSupport.Ok(await db.QueryAsync(
                """
                WITH RECURSIVE category_tree AS (
                    SELECT c.id, c.name_zh_cn::text AS full_path
                    FROM category c WHERE c.parent_id IS NULL
                    UNION ALL
                    SELECT child.id, tree.full_path || ' / ' || child.name_zh_cn
                    FROM category child JOIN category_tree tree ON tree.id=child.parent_id
                )
                SELECT c.*, (SELECT ea.image_url FROM emoji_asset ea WHERE ea.is_active AND (ea.key=c.icon_key OR ea.emoji=replace(replace(c.icon,'️',''),'︎','')) ORDER BY (ea.key=c.icon_key) DESC NULLS LAST LIMIT 1) AS icon_url, parent.name_zh_cn AS parent_name, tree.full_path,
                       (SELECT count(*) FROM category child WHERE child.parent_id=c.id) AS child_count,
                       (SELECT count(*) FROM event e WHERE e.category_id=c.id AND e.deleted_at IS NULL) AS event_count
                FROM category c
                LEFT JOIN category parent ON parent.id=c.parent_id
                LEFT JOIN category_tree tree ON tree.id=c.id
                ORDER BY c.level, c.parent_id NULLS FIRST, c.sort_order, c.name_zh_cn
                """, cancellationToken: ct)));

        admin.MapPut("/categories/{id:guid}/cover", async (
            Guid id, HttpContext context, Db db, MediaStorage media, CancellationToken ct) =>
        {
            if (!context.Request.HasFormContentType)
                throw new ApiException(400, "image_required", "请上传封面图片");
            var image = (await context.Request.ReadFormAsync(ct)).Files.GetFile("image")
                ?? throw new ApiException(400, "image_required", "请上传封面图片");
            if (image.Length is <= 0 or > 2_000_000 ||
                image.ContentType is not ("image/jpeg" or "image/png" or "image/webp"))
                throw new ApiException(400, "invalid_category_cover", "请选择 2 MB 以内的 JPEG、PNG 或 WebP 图片");
            var storageKey = $"category-covers/{Guid.NewGuid():N}.webp";
            var path = media.GetPath(storageKey);
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            var source = Path.GetTempFileName();
            var imageUrl = "/uploads/" + storageKey;
            Dictionary<string, object?> previous;
            try
            {
                await using (var output = File.Create(source))
                    await image.CopyToAsync(output, ct);
                await ImageThumbnailService.CreateWebpAsync(source, path, 1280, 720, ct);
                previous = await ReplaceCategoryCover(db, id, imageUrl, ct);
            }
            catch
            {
                File.Delete(path);
                throw;
            }
            finally
            {
                File.Delete(source);
            }
            RemoveCategoryCoverFile(media, previous["cover_image_url"] as string);
            return ApiSupport.Ok(new { cover_image_url = imageUrl });
        }).DisableAntiforgery();

        admin.MapDelete("/categories/{id:guid}/cover", async (Guid id, Db db, MediaStorage media, CancellationToken ct) =>
        {
            var previous = await ReplaceCategoryCover(db, id, null, ct);
            RemoveCategoryCoverFile(media, previous["cover_image_url"] as string);
            return ApiSupport.Ok(new { cover_image_url = (string?)null });
        });

        admin.MapPost("/categories", async (
            AdminCategoryRequest request, Db db, CancellationToken ct) =>
        {
            var item = await db.QueryOneAsync(
                """
                INSERT INTO category (
                    code, name_zh_cn, name_en_us, name_ko_kr,
                    description_zh_cn, description_en_us, description_ko_kr,
                    icon, icon_key, color, parent_id, sort_order, is_active, is_featured
                )
                VALUES (
                    @code, @nameZhCn, @nameEnUs, @nameKoKr,
                    @descriptionZhCn, @descriptionEnUs, @descriptionKoKr,
                    @icon, @iconKey, @color, @parentId, @sortOrder, @isActive, @isFeatured
                )
                RETURNING *
                """, new
                {
                    request.Code,
                    request.NameZhCn,
                    request.NameEnUs,
                    request.NameKoKr,
                    request.DescriptionZhCn,
                    request.DescriptionEnUs,
                    request.DescriptionKoKr,
                    request.Icon,
                    request.IconKey,
                    request.Color,
                    request.ParentId,
                    request.SortOrder,
                    request.IsActive,
                    request.IsFeatured
                }, ct);
            return ApiSupport.Created($"/api/v1/admin/categories/{item!["id"]}", item);
        });

        admin.MapPatch("/categories/{id:guid}", async (
            Guid id, AdminCategoryRequest request, Db db, CancellationToken ct) =>
        {
            var item = await db.QueryOneAsync(
                """
                UPDATE category
                SET code=@code, name_zh_cn=@nameZhCn, name_en_us=@nameEnUs,
                    name_ko_kr=@nameKoKr, description_zh_cn=@descriptionZhCn,
                    description_en_us=@descriptionEnUs, description_ko_kr=@descriptionKoKr,
                    icon=@icon, icon_key=@iconKey, color=@color, parent_id=@parentId,
                    sort_order=@sortOrder, is_active=@isActive, is_featured=@isFeatured
                WHERE id=@id RETURNING *
                """, new
                {
                    id,
                    request.Code,
                    request.NameZhCn,
                    request.NameEnUs,
                    request.NameKoKr,
                    request.DescriptionZhCn,
                    request.DescriptionEnUs,
                    request.DescriptionKoKr,
                    request.Icon,
                    request.IconKey,
                    request.Color,
                    request.ParentId,
                    request.SortOrder,
                    request.IsActive,
                    request.IsFeatured
                }, ct);
            if (item is null) throw new ApiException(404, "category_not_found", "分类不存在");
            return ApiSupport.Ok(item);
        });

        admin.MapDelete("/categories/{id:guid}", async (
            Guid id, Db db, MediaStorage media, CancellationToken ct) =>
        {
            var references = await db.ScalarAsync<long>(
                "SELECT count(*) FROM event WHERE category_id=@id AND deleted_at IS NULL",
                new { id }, ct);
            var children = await db.ScalarAsync<long>(
                "SELECT count(*) FROM category WHERE parent_id=@id",
                new { id }, ct);
            if (references > 0 || children > 0)
                throw new ApiException(409, "category_in_use", "分类已被活动或子分类使用，只能停用");
            var deleted = await db.QueryOneAsync("DELETE FROM category WHERE id=@id RETURNING cover_image_url", new { id }, ct)
                ?? throw new ApiException(404, "category_not_found", "分类不存在");
            RemoveCategoryCoverFile(media, deleted["cover_image_url"] as string);
            return Results.NoContent();
        });

        admin.MapGet("/regions", async (Db db, CancellationToken ct) =>
            ApiSupport.Ok(await db.QueryAsync(
                """
                SELECT r.code, r.parent_code, r.level, r.name_zh_cn, r.name_ko_kr,
                       r.name_en_us, r.sort_order, r.is_active, r.created_at, r.updated_at,
                       parent.name_zh_cn AS parent_name,
                       (SELECT count(*) FROM administrative_region child WHERE child.parent_code=r.code) AS child_count,
                       (SELECT count(*) FROM event e
                        WHERE (e.city_code=r.code OR e.district_code=r.code) AND e.deleted_at IS NULL) AS event_count
                FROM administrative_region r
                LEFT JOIN administrative_region parent ON parent.code=r.parent_code
                ORDER BY r.level, r.parent_code NULLS FIRST, r.sort_order, r.code
                """, cancellationToken: ct)));

        admin.MapPost("/regions", async (
            AdminRegionRequest request, Db db, CancellationToken ct) =>
        {
            await ValidateRegion(request, db, ct);
            var item = await db.QueryOneAsync(
                """
                INSERT INTO administrative_region
                    (code, parent_code, level, name_zh_cn, name_ko_kr, name_en_us, sort_order, is_active)
                VALUES (@code, @parentCode, @level, @nameZhCn, @nameKoKr, @nameEnUs, @sortOrder, @isActive)
                RETURNING code, parent_code, level, name_zh_cn, name_ko_kr, name_en_us,
                          sort_order, is_active, created_at, updated_at
                """, new {
                    code = request.Code.Trim(), request.ParentCode, request.Level,
                    nameZhCn = Required(request.NameZhCn, "请输入中文名称"),
                    nameKoKr = Required(request.NameKoKr, "请输入韩文名称"),
                    nameEnUs = Required(request.NameEnUs, "请输入英文名称"),
                    request.SortOrder, request.IsActive
                }, ct);
            return ApiSupport.Created($"/api/v1/admin/regions/{request.Code}", item);
        });

        admin.MapPatch("/regions/{code}", async (
            string code, AdminRegionRequest request, Db db, CancellationToken ct) =>
        {
            if (!string.Equals(code, request.Code, StringComparison.Ordinal))
                throw new ApiException(400, "region_code_immutable", "地区代码创建后不可修改");
            await ValidateRegion(request, db, ct);
            var item = await db.QueryOneAsync(
                """
                UPDATE administrative_region
                SET parent_code=@parentCode, level=@level, name_zh_cn=@nameZhCn,
                    name_ko_kr=@nameKoKr, name_en_us=@nameEnUs,
                    sort_order=@sortOrder, is_active=@isActive, updated_at=now()
                WHERE code=@code
                RETURNING code, parent_code, level, name_zh_cn, name_ko_kr, name_en_us,
                          sort_order, is_active, created_at, updated_at
                """, new {
                    code, request.ParentCode, request.Level,
                    nameZhCn = Required(request.NameZhCn, "请输入中文名称"),
                    nameKoKr = Required(request.NameKoKr, "请输入韩文名称"),
                    nameEnUs = Required(request.NameEnUs, "请输入英文名称"),
                    request.SortOrder, request.IsActive
                }, ct);
            if (item is null) throw new ApiException(404, "region_not_found", "地区不存在");
            return ApiSupport.Ok(item);
        });

        admin.MapDelete("/regions/{code}", async (
            string code, Db db, CancellationToken ct) =>
        {
            var references = await db.ScalarAsync<long>(
                "SELECT count(*) FROM event WHERE (city_code=@code OR district_code=@code) AND deleted_at IS NULL",
                new { code }, ct);
            var children = await db.ScalarAsync<long>(
                "SELECT count(*) FROM administrative_region WHERE parent_code=@code",
                new { code }, ct);
            if (references > 0 || children > 0)
                throw new ApiException(409, "region_in_use", "地区已被活动或下级地区使用，只能停用");
            var deleted = await db.ExecuteAsync(
                "DELETE FROM administrative_region WHERE code=@code", new { code }, ct);
            if (deleted == 0) throw new ApiException(404, "region_not_found", "地区不存在");
            return Results.NoContent();
        });

        admin.MapPost("/events/{id:guid}/review", async (
            Guid id, AdminEventReviewRequest request, Db db,
            RealtimeConnectionManager realtime, PushNotificationService push,
            CancellationToken ct) =>
        {
            if (request.Status is not ("approved" or "rejected"))
                throw new ApiException(400, "review_status_invalid", "审核状态无效");
            if (request.Status == "rejected" && string.IsNullOrWhiteSpace(request.Reason))
                throw new ApiException(400, "review_reason_required", "拒绝活动时必须填写理由");
            var item = await db.QueryOneAsync(
                """
                WITH reviewed AS (
                    UPDATE event SET review_status=@status, review_reason=@reason,
                        reviewed_at=now(), reviewed_by_user_id=@actorUserId
                    WHERE id=@id AND deleted_at IS NULL
                    RETURNING id, organizer_user_id, title, status, review_status,
                              review_reason, reviewed_at
                ), notified AS (
                    INSERT INTO notification (user_id, notification_type, title, body, data)
                    SELECT organizer_user_id,
                           CASE WHEN review_status='approved'
                                THEN 'event_review_approved' ELSE 'event_review_rejected' END,
                           CASE WHEN review_status='approved'
                                THEN '活动审核已通过' ELSE '活动审核未通过' END,
                           CASE WHEN review_status='approved'
                                THEN '你发布的「' || title || '」已通过管理员审核'
                                ELSE '你发布的「' || title || '」未通过审核：' || COALESCE(review_reason, '') END,
                           jsonb_build_object('eventId', id, 'status', review_status)
                    FROM reviewed
                )
                SELECT id, organizer_user_id, title, status, review_status, review_reason, reviewed_at FROM reviewed
                """, new { id, request.Status, request.Reason, request.ActorUserId }, ct);
            if (item is null) throw new ApiException(404, "event_not_found", "活动不存在");
            var organizerId = (Guid)item["organizer_user_id"]!;
            var approved = request.Status == "approved";
            var notificationType = approved ? "event_review_approved" : "event_review_rejected";
            await realtime.PublishAsync([organizerId], "notification.created", new
            {
                notificationType,
                eventId = id,
                status = request.Status
            }, ct);
            await push.SendToUsersAsync(db, [organizerId],
                approved ? "活动审核已通过" : "活动审核未通过",
                approved
                    ? $"你发布的「{item["title"]}」已通过管理员审核"
                    : $"你发布的「{item["title"]}」未通过审核：{request.Reason}",
                new Dictionary<string, string>
                {
                    ["type"] = "notification.created",
                    ["notificationType"] = notificationType,
                    ["eventId"] = id.ToString()
                }, ct);
            return ApiSupport.Ok(item);
        });

        admin.MapGet("/feature-flags", async (Db db, CancellationToken ct) =>
            ApiSupport.Ok(await db.QueryAsync(
                "SELECT key, description, enabled, rules, version, updated_at FROM feature_flag ORDER BY key",
                cancellationToken: ct)));

        admin.MapPatch("/feature-flags/{key}", async (
            string key, AdminFeatureFlagRequest request, Db db, CancellationToken ct) =>
        {
            var flag = await db.QueryOneAsync(
                """
                UPDATE feature_flag
                SET enabled=@enabled, version=version+1, updated_by_user_id=@actorUserId
                WHERE key=@key
                RETURNING key, description, enabled, rules, version, updated_at
                """, new { key, request.Enabled, request.ActorUserId }, ct);
            if (flag is null) throw new ApiException(404, "feature_flag_not_found", "功能开关不存在");
            return ApiSupport.Ok(flag);
        });

        admin.MapGet("/messages", async (
            HttpContext context, Db db, string? q, string? conversationType,
            string? messageType, string? status, bool? reportedOnly, Guid? eventId,
            Guid? conversationId, int? days,
            DateTimeOffset? before, Guid? beforeId, string? sort, string? direction,
            int? offset, DateOnly? dateFrom, DateOnly? dateTo, CancellationToken ct) =>
        {
            q = string.IsNullOrWhiteSpace(q) ? null : q.Trim();
            if (q?.Length > 100 || conversationType is not (null or "event" or "direct") ||
                messageType is not (null or "text" or "image" or "file" or "system") ||
                status is not (null or "visible" or "hidden" or "recalled") ||
                before.HasValue != beforeId.HasValue)
                throw new ApiException(400, "message_filter_invalid", "消息筛选条件无效");
            context.Response.Headers.CacheControl = "no-store";
            const int pageSize = 50;
            var since = DateTime.UtcNow.AddDays(-(dateFrom.HasValue || dateTo.HasValue
                ? 93 : Math.Clamp(days ?? 30, 1, 93)));
            var (from, to) = KoreaDateRange(dateFrom, dateTo);
            var skip = Math.Max(offset ?? 0, 0);
            var order = sort switch
            {
                "sender" => "sender.nickname",
                "conversation" => "COALESCE(e.title,c.title)",
                "body" => "body_preview",
                "reports" => "report_count",
                "status" => "CASE WHEN m.deleted_at IS NOT NULL THEN 2 WHEN m.recalled_at IS NOT NULL THEN 1 ELSE 0 END",
                _ => "m.created_at"
            };
            var directionSql = SortDirection(direction);
            var rows = await db.QueryAsync(
                $"""
                SELECT m.id, m.conversation_id, m.sender_user_id, m.message_type,
                       left(COALESCE(m.body,''), 240) AS body_preview,
                       m.edited_at, m.recalled_at, m.deleted_at, m.created_at,
                       c.conversation_type, c.title AS conversation_title, c.event_id,
                       e.title AS event_title, sender.nickname AS sender_name,
                       m.media_asset_id IS NOT NULL AS has_media,
                       (SELECT count(*) FROM report r
                        WHERE r.target_type='message' AND r.target_id=m.id) AS report_count
                FROM message m
                JOIN conversation c ON c.id=m.conversation_id
                LEFT JOIN event e ON e.id=c.event_id
                LEFT JOIN user_profile sender ON sender.user_id=m.sender_user_id
                WHERE m.created_at>=@since
                  AND (@from IS NULL OR m.created_at>=@from)
                  AND (@to IS NULL OR m.created_at<@to)
                  AND (@eventId IS NULL OR c.event_id=@eventId)
                  AND (@conversationId IS NULL OR m.conversation_id=@conversationId)
                  AND (@conversationType IS NULL OR c.conversation_type=@conversationType)
                  AND (@messageType IS NULL OR m.message_type=@messageType)
                  AND (@status IS NULL OR
                       (@status='visible' AND m.deleted_at IS NULL AND m.recalled_at IS NULL) OR
                       (@status='hidden' AND m.deleted_at IS NOT NULL) OR
                       (@status='recalled' AND m.recalled_at IS NOT NULL))
                  AND (NOT @reportedOnly OR EXISTS (
                       SELECT 1 FROM report r WHERE r.target_type='message' AND r.target_id=m.id))
                  AND (@q IS NULL OR m.body ILIKE '%'||@q||'%'
                       OR sender.nickname ILIKE '%'||@q||'%'
                       OR e.title ILIKE '%'||@q||'%'
                       OR c.title ILIKE '%'||@q||'%' OR m.sender_user_id::text ILIKE '%'||@q||'%'
                       OR m.id::text ILIKE '%'||@q||'%' OR m.conversation_id::text ILIKE '%'||@q||'%'
                       OR EXISTS (SELECT 1 FROM administrative_region r
                           WHERE r.code IN (e.city_code,e.district_code,sender.city_code,sender.district_code,sender.home_region_code)
                             AND concat_ws(' ',r.name_zh_cn,r.name_ko_kr,r.name_en_us,r.code) ILIKE '%'||@q||'%'))
                  AND (@before IS NULL OR (m.created_at,m.id)<(@before,@beforeId))
                ORDER BY {order} {directionSql} NULLS LAST, m.id DESC
                LIMIT @take OFFSET @skip
                """, new
                {
                    since, q, eventId, conversationId, conversationType, messageType, status,
                    reportedOnly = reportedOnly == true,
                    before = before?.UtcDateTime, beforeId, from, to, skip, take = pageSize + 1
                }, ct);
            object? next = null;
            if (rows.Count > pageSize)
            {
                rows.RemoveAt(pageSize);
                var last = rows[^1];
                next = sort is null ? (object)new { before = last["created_at"], beforeId = last["id"] } : new { offset = skip + pageSize };
            }
            return ApiSupport.Ok(rows, new { next, pageSize });
        });

        admin.MapGet("/messages/{id:guid}", async (
            Guid id, HttpContext httpContext, Db db, CancellationToken ct) =>
        {
            httpContext.Response.Headers.CacheControl = "private,no-store";
            var item = await db.QueryOneAsync(
                """
                SELECT m.id, m.conversation_id, m.sender_user_id, m.message_type, m.body,
                       m.media_asset_id, m.reply_to_message_id, m.edited_at, m.recalled_at,
                       m.deleted_at, m.created_at, m.updated_at,
                       c.conversation_type, c.title AS conversation_title, c.event_id,
                       e.title AS event_title, sender.nickname AS sender_name,
                       ma.mime_type AS media_mime_type, ma.byte_size AS media_byte_size
                FROM message m JOIN conversation c ON c.id=m.conversation_id
                LEFT JOIN event e ON e.id=c.event_id
                LEFT JOIN user_profile sender ON sender.user_id=m.sender_user_id
                LEFT JOIN media_asset ma ON ma.id=m.media_asset_id
                WHERE m.id=@id
                """, new { id }, ct);
            if (item is null) throw new ApiException(404, "message_not_found", "消息不存在");
            var conversationId = (Guid)item["conversation_id"]!;
            var createdAt = item["created_at"]!;
            var context = await db.QueryAsync(
                """
                SELECT nearby.* FROM (
                    SELECT m.id, m.sender_user_id, sender.nickname AS sender_name,
                           m.message_type, m.body, m.recalled_at, m.deleted_at, m.created_at
                    FROM message m
                    LEFT JOIN user_profile sender ON sender.user_id=m.sender_user_id
                    WHERE m.conversation_id=@conversationId
                    ORDER BY abs(extract(epoch FROM (m.created_at-@createdAt))),m.created_at,m.id
                    LIMIT 11
                ) nearby ORDER BY nearby.created_at,nearby.id
                """, new { conversationId, createdAt }, ct);
            var reports = await db.QueryAsync(
                """
                SELECT id,reporter_user_id,category_code,description,priority,status,
                       resolution_code,created_at
                FROM report WHERE target_type='message' AND target_id=@id
                ORDER BY created_at DESC
                """, new { id }, ct);
            var actions = await db.QueryAsync(
                """
                SELECT id,action_type,reason_code,reason_note,created_at
                FROM moderation_action WHERE target_type='message' AND target_id=@id
                ORDER BY created_at DESC
                """, new { id }, ct);
            await WriteAudit(db, null, "admin.message.viewed", "message", id,
                new { conversationId }, ct);
            return ApiSupport.Ok(new { item, context, reports, actions });
        });

        admin.MapGet("/messages/{id:guid}/media", async (
            Guid id, HttpContext context, Db db, MediaStorage media, CancellationToken ct) =>
        {
            var asset = await db.QueryOneAsync(
                """
                SELECT ma.storage_key,ma.thumbnail_storage_key,ma.mime_type
                FROM message m JOIN media_asset ma ON ma.id=m.media_asset_id
                WHERE m.id=@id AND ma.deleted_at IS NULL AND ma.status='ready'
                """, new { id }, ct);
            if (asset is null) throw new ApiException(404, "message_media_not_found", "消息附件不存在");
            context.Response.Headers.CacheControl = "private,no-store";
            var key = (string?)asset["thumbnail_storage_key"] ?? (string)asset["storage_key"]!;
            var path = media.GetPath(key);
            if (!File.Exists(path)) throw new ApiException(404, "message_media_not_found", "消息附件不存在");
            await WriteAudit(db, null, "admin.message.media_viewed", "message", id,
                new { media = true }, ct);
            return Results.File(path, (string?)asset["mime_type"] ?? "application/octet-stream");
        });

        admin.MapPatch("/messages/{id:guid}/moderation", async (
            Guid id, AdminMessageModerationRequest request, Db db,
            RealtimeConnectionManager realtime, CancellationToken ct) =>
        {
            var reason = request.Reason?.Trim();
            if (request.Action is not ("hide" or "restore") || reason is null || reason.Length is < 3 or > 500)
                throw new ApiException(400, "message_moderation_invalid", "请选择隐藏或恢复，并填写 3–500 字原因");
            var result = await db.QueryOneAsync(
                """
                WITH updated AS (
                    UPDATE message SET
                        deleted_at=CASE WHEN @action='hide' THEN now() ELSE NULL END,
                        updated_at=now()
                    WHERE id=@id
                      AND ((@action='hide' AND deleted_at IS NULL)
                           OR (@action='restore' AND deleted_at IS NOT NULL))
                    RETURNING id,conversation_id,deleted_at,updated_at
                ), recorded AS (
                    INSERT INTO moderation_action(target_type,target_id,action_type,reason_note)
                    SELECT 'message',id,'message_'||@action,@reason FROM updated
                    RETURNING id
                )
                SELECT updated.* FROM updated,recorded
                """, new { id, action = request.Action, reason }, ct);
            if (result is null)
                throw new ApiException(409, "message_moderation_conflict", "消息状态已经发生变化，请刷新后重试");
            var conversationId = (Guid)result["conversation_id"]!;
            var auditAction = request.Action == "hide" ? "admin.message.hidden" : "admin.message.restored";
            await WriteAudit(db, request.ActorUserId, auditAction,
                "message", id, new { conversationId, reason }, ct);
            var recipients = await db.QueryAsync(
                "SELECT user_id FROM conversation_member WHERE conversation_id=@conversationId AND left_at IS NULL",
                new { conversationId }, ct);
            await realtime.PublishAsync(recipients.Select(row => (Guid)row["user_id"]!),
                "message.updated", new { conversationId, messageId = id }, ct);
            return ApiSupport.Ok(result);
        });

        admin.MapGet("/audit", async (
            Db db, string? action, string? targetType, int? limit, int? offset, string? q, string? sort, string? direction,
            DateOnly? dateFrom, DateOnly? dateTo, CancellationToken ct) =>
        {
            var take = Math.Clamp(limit ?? 50, 1, 200);
            var skip = Math.Max(offset ?? 0, 0);
            var (from, to) = KoreaDateRange(dateFrom, dateTo);
            var sortColumn = sort switch
            {
                "date" => "al.created_at",
                "action" => "al.action",
                "actor" => "actor_name",
                "target" => "al.target_type",
                _ => null
            };
            var order = sortColumn is null ? "al.created_at DESC, al.id DESC"
                : $"{sortColumn} {SortDirection(direction)} NULLS LAST, al.id DESC";
            var rows = await db.QueryAsync(
                $"""
                SELECT al.id, al.actor_user_id, al.actor_role, al.action, al.target_type,
                       al.target_id, al.trace_id, al.metadata, al.created_at,
                       COALESCE(aa.username,up.nickname) AS actor_name
                FROM audit_log al
                LEFT JOIN user_profile up ON up.user_id=al.actor_user_id
                LEFT JOIN admin_account aa ON aa.id=al.admin_account_id
                WHERE (@action IS NULL OR al.action=@action)
                  AND (@q IS NULL OR concat_ws(' ', al.action, al.target_type, al.target_id::text, al.trace_id, aa.username, up.nickname)
                      ILIKE '%'||@q||'%')
                  AND (@from IS NULL OR al.created_at>=@from)
                  AND (@to IS NULL OR al.created_at<@to)
                  AND (@targetType IS NULL OR al.target_type=@targetType)
                ORDER BY {order}
                LIMIT @limit OFFSET @offset
                """, new { q, from, to, action, targetType, limit = take, offset = skip }, ct);
            var total = await db.ScalarAsync<long>(
                """
                SELECT count(*) FROM audit_log al
                LEFT JOIN user_profile up ON up.user_id=al.actor_user_id
                LEFT JOIN admin_account aa ON aa.id=al.admin_account_id
                WHERE (@action IS NULL OR al.action=@action)
                  AND (@q IS NULL OR concat_ws(' ', al.action, al.target_type, al.target_id::text, al.trace_id, aa.username, up.nickname)
                      ILIKE '%'||@q||'%')
                  AND (@from IS NULL OR al.created_at>=@from)
                  AND (@to IS NULL OR al.created_at<@to)
                  AND (@targetType IS NULL OR target_type=@targetType)
                """, new { q, from, to, action, targetType }, ct);
            return ApiSupport.Ok(rows, new { total, limit = take, offset = skip });
        });

        admin.MapPost("/announcements", async (
            AdminAnnouncementRequest request, Db db,
            RealtimeConnectionManager realtime, PushNotificationService push,
            CancellationToken ct) =>
        {
            var recipientRows = await db.QueryAsync(
                "SELECT id FROM app_user WHERE status='active' AND deleted_at IS NULL",
                cancellationToken: ct);
            var recipientIds = recipientRows.Select(row => (Guid)row["id"]!).ToArray();
            var created = await db.ExecuteAsync(
                """
                INSERT INTO notification (user_id, notification_type, title, body, data)
                SELECT id, 'announcement', @title, @body, '{}'::jsonb
                FROM app_user
                WHERE status='active' AND deleted_at IS NULL
                """, new { request.Title, request.Body }, ct);
            await WriteAudit(db, request.ActorUserId, "admin.announcement.published",
                "notification", null, new { request.Title, recipients = created }, ct);
            await realtime.PublishAsync(recipientIds, "notification.created", new
            {
                notificationType = "announcement"
            }, ct);
            await push.SendToUsersAsync(db, recipientIds, request.Title, request.Body,
                new Dictionary<string, string>
                {
                    ["type"] = "notification.created",
                    ["notificationType"] = "announcement"
                }, ct);
            return ApiSupport.Ok(new { recipients = created });
        });

        return api;
    }

    private static async Task<Dictionary<string, object?>> ReplaceCategoryCover(Db db, Guid id, string? imageUrl, CancellationToken ct) =>
        await db.QueryOneAsync("""
            WITH previous AS MATERIALIZED (
                SELECT id,cover_image_url FROM category WHERE id=@id FOR UPDATE
            )
            UPDATE category SET cover_image_url=@imageUrl, updated_at=now()
            FROM previous WHERE category.id=previous.id
            RETURNING previous.cover_image_url
            """, new { id, imageUrl }, ct)
        ?? throw new ApiException(404, "category_not_found", "分类不存在");

    private static void RemoveCategoryCoverFile(MediaStorage media, string? url)
    {
        const string prefix = "/uploads/category-covers/";
        if (url is null || !url.StartsWith(prefix, StringComparison.Ordinal)) return;
        var name = url[prefix.Length..];
        if (name.Length != 37 || !name.EndsWith(".webp", StringComparison.Ordinal)
            || !Guid.TryParseExact(name[..32], "N", out _)) return;
        try { File.Delete(media.GetPath("category-covers/" + name)); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private static Task<int> WriteAudit(
        Db db,
        Guid? actorUserId,
        string action,
        string targetType,
        Guid? targetId,
        object metadata,
        CancellationToken ct) =>
        db.ExecuteAsync(
            """
            INSERT INTO audit_log (
                actor_user_id, actor_role, action, target_type, target_id, metadata
            )
            VALUES (@actorUserId, 'admin', @action, @targetType, @targetId, @metadata::jsonb)
            """, new
            {
                actorUserId,
                action,
                targetType,
                targetId,
                metadata = System.Text.Json.JsonSerializer.Serialize(metadata)
            }, ct);

    private static string Required(string? value, string message) =>
        string.IsNullOrWhiteSpace(value)
            ? throw new ApiException(400, "field_required", message)
            : value.Trim();

    private static async Task ValidateRegion(
        AdminRegionRequest request, Db db, CancellationToken ct)
    {
        var nameZhCn = Required(request.NameZhCn, "请输入中文名称");
        var nameKoKr = Required(request.NameKoKr, "请输入韩文名称");
        if (Regex.IsMatch(nameZhCn, "[가-힣]") || !Regex.IsMatch(nameZhCn, "[一-龥]"))
            throw new ApiException(400, "region_name_language_invalid", "中文名称必须填写中文，不能填写韩文名称");
        if (!Regex.IsMatch(nameKoKr, "[가-힣]"))
            throw new ApiException(400, "region_name_language_invalid", "韩文名称必须填写韩文");
        if (request.Level is < 1 or > 3)
            throw new ApiException(400, "region_level_invalid", "地区层级只能是一级、二级或三级");
        if ((request.Level == 1) != string.IsNullOrWhiteSpace(request.ParentCode))
            throw new ApiException(400, "region_parent_invalid", "一级地区没有上级，其它地区必须选择上级");
        if (request.Level > 1)
        {
            var parentLevel = await db.ScalarAsync<short>(
                "SELECT level FROM administrative_region WHERE code=@parentCode",
                new { request.ParentCode }, ct);
            if (parentLevel != request.Level - 1)
                throw new ApiException(400, "region_parent_invalid", "请选择相邻层级的上级地区");
        }
    }

}

public sealed record AdminUserStatusRequest(
    string Status, string? Reason, Guid? ActorUserId);
public sealed record AdminEventModerationRequest(
    string Status, string? ReasonCode, string? Reason, Guid? ActorUserId);
public sealed record AdminBulkEventRequest(Guid[]? Ids, string Action, string? Reason);
public sealed record AdminCoverReviewRequest(Guid CoverMediaId, string Status, string ExpectedStatus, string? Reason);
public sealed record AdminReportActionRequest(
    string Status, string? ResolutionCode, string? Note, long RowVersion, Guid? ActorUserId);
public sealed record AdminCategoryRequest(
    string Code,
    string NameZhCn,
    string? NameEnUs,
    string? NameKoKr,
    string? DescriptionZhCn,
    string? DescriptionEnUs,
    string? DescriptionKoKr,
    string? Icon,
    string? IconKey,
    string? Color,
    Guid? ParentId,
    int SortOrder,
    bool IsActive,
    bool IsFeatured);
public sealed record AdminRegionRequest(
    string Code,
    string? ParentCode,
    short Level,
    string NameZhCn,
    string NameKoKr,
    string NameEnUs,
    int SortOrder,
    bool IsActive);
public sealed record AdminFeatureFlagRequest(bool Enabled, Guid? ActorUserId);
public sealed record AdminEventReviewRequest(string Status, string? Reason, Guid? ActorUserId);
public sealed record AdminAnnouncementRequest(string Title, string Body, Guid? ActorUserId);
public sealed record AdminApplicationApprovalRequest(Guid? ActorUserId);
public sealed record AdminMessageModerationRequest(string Action, string? Reason, Guid? ActorUserId);
public sealed record AdminSystemAvatarRequest(
    string Code,
    string NameZhCn,
    string NameEnUs,
    string NameKoKr,
    int SortOrder,
    bool IsActive);
