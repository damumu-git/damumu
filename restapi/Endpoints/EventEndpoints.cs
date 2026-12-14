using Muda.Api.Infrastructure;
using System.Text;

namespace Muda.Api.Endpoints;

public static class EventEndpoints
{
    private const string ActivityChatAccess = """
        c.event_id=e.id AND c.conversation_type='event' AND c.status<>'archived'
        AND cm.user_id=@viewerId AND cm.left_at IS NULL
        AND (e.organizer_user_id=@viewerId OR EXISTS (
            SELECT 1 FROM event_member m WHERE m.event_id=e.id AND m.user_id=@viewerId
              AND m.status IN ('approved','attended') AND m.left_at IS NULL))
        """;

    public static RouteGroupBuilder MapEventEndpoints(this RouteGroupBuilder api)
    {
        api.MapGet("/events", async (
            Db db,
            string? city,
            string? district,
            Guid? categoryId,
            string? q,
            DateTime? from,
            DateTime? to,
            double? latitude,
            double? longitude,
            int? radiusMeters,
            int? limit,
            int? offset,
            CancellationToken ct) =>
        {
            var take = Math.Clamp(limit ?? 20, 1, 100);
            var skip = Math.Max(offset ?? 0, 0);
            var hasGeo = latitude.HasValue && longitude.HasValue;
            var radius = Math.Clamp(radiusMeters ?? 20000, 500, 100000);
            var rows = await db.QueryAsync(
                $"""
                SELECT e.id, e.title, e.description, e.status, e.visibility, e.approval_mode,
                       e.min_participants, e.capacity, e.approved_count, e.waitlist_count,
                       e.min_age, e.max_age,
                       e.price_min, e.price_max, e.price_amount,
                       e.price_currency, e.city_code, e.district_code, e.language_codes,
                       e.cover_media_id,
                       {ActivityQueries.CoverThumbnail},
                       {ActivityQueries.SeriesActivity},
                       (e.recurrence_id IS NOT NULL) AS is_recurring,
                       {ActivityQueries.CoverCategoryCodes},
                       e.published_at, e.confirmed_at,
                       c.id AS category_id,
                       COALESCE(e.custom_subcategory, c.name_zh_cn) AS category_name,
                       c.icon AS category_icon, (SELECT ea.image_url FROM emoji_asset ea WHERE ea.is_active AND (ea.key=c.icon_key OR ea.emoji=replace(replace(c.icon,'️',''),'︎','')) ORDER BY (ea.key=c.icon_key) DESC NULLS LAST LIMIT 1) AS category_icon_url,
                       city_region.name_zh_cn AS city_name,
                       city_region.name_ko_kr AS city_name_ko_kr,
                       city_region.name_en_us AS city_name_en_us,
                       district_region.name_zh_cn AS district_name,
                       district_region.name_ko_kr AS district_name_ko_kr,
                       district_region.name_en_us AS district_name_en_us,
                       municipality.code AS municipality_code,
                       municipality.name_zh_cn AS municipality_name,
                       municipality.name_ko_kr AS municipality_name_ko_kr,
                       municipality.name_en_us AS municipality_name_en_us,
                       NULL::text AS place_name, NULL::text AS address_public,
                       s.starts_at, s.ends_at,
                       u.id AS organizer_user_id, up.nickname AS organizer_name, member_level(u.id) AS organizer_level,
                       COALESCE(organizer_avatar.image_url, CASE
                           WHEN up.avatar_url LIKE '/uploads/%' THEN up.avatar_url
                           ELSE NULL
                       END) AS organizer_avatar,
                       COALESCE(ts.score, 0) AS organizer_score,
                       organizer_risk.category_code AS organizer_risk_tag,
                       e.beginner_friendly_claimed,
                       beginner_feedback.verified AS beginner_friendly_verified,
                       (e.beginner_friendly_claimed OR
                        beginner_feedback.verified) AS beginner_friendly,
                       CASE WHEN @hasGeo AND p.public_geo IS NOT NULL
                            THEN ST_Distance(p.public_geo, ST_Point(@longitude, @latitude, 4326)::geography)
                            ELSE NULL END AS distance_meters
                FROM event e
                JOIN category c ON c.id=e.category_id
                {ActivityQueries.CoverCategoryJoins}
                {ActivityQueries.CoverMediaJoin}
                JOIN app_user u ON u.id=e.organizer_user_id
                LEFT JOIN user_profile up ON up.user_id=u.id
                LEFT JOIN system_avatar organizer_avatar
                  ON up.avatar_url='system:'||organizer_avatar.id::text
                LEFT JOIN trust_snapshot ts ON ts.user_id=u.id
                LEFT JOIN LATERAL (
                    SELECT count(DISTINCT beginner_endorsement.from_user_id)
                               >= @beginnerFriendlyThreshold AS verified
                    FROM endorsement beginner_endorsement
                    WHERE beginner_endorsement.target_user_id=e.organizer_user_id
                      AND beginner_endorsement.target_type='activity'
                      AND beginner_endorsement.tag_code='newcomer_friendly'
                ) beginner_feedback ON true
                LEFT JOIN LATERAL (
                    SELECT r.category_code
                    FROM report r
                    WHERE r.reported_user_id=e.organizer_user_id
                      AND r.context_event_id IS NOT NULL
                      AND r.target_type='activity' AND r.status<>'dismissed'
                    GROUP BY r.category_code
                    HAVING count(DISTINCT r.reporter_user_id)>=3
                    ORDER BY count(DISTINCT r.reporter_user_id) DESC, r.category_code
                    LIMIT 1
                ) organizer_risk ON true
                LEFT JOIN place p ON p.id=e.place_id
                LEFT JOIN administrative_region city_region ON city_region.code=e.city_code
                LEFT JOIN administrative_region district_region ON district_region.code=e.district_code
                LEFT JOIN administrative_region municipality ON district_region.level=3 AND municipality.code=district_region.parent_code
                LEFT JOIN LATERAL (
                    SELECT starts_at, ends_at
                    FROM event_schedule
                    WHERE event_id=e.id AND status='scheduled'
                    ORDER BY starts_at LIMIT 1
                ) s ON true
                WHERE e.deleted_at IS NULL
                  AND e.visibility='public'
                  AND e.status IN ('published', 'full')
                  AND (@city IS NULL OR e.city_code=@city)
                  AND (@district IS NULL OR e.district_code=@district OR municipality.code=@district)
                  AND (@categoryId IS NULL OR e.category_id=@categoryId)
                  AND (@q IS NULL OR e.title ILIKE '%' || @q || '%' OR e.description ILIKE '%' || @q || '%')
                  AND (@from IS NULL OR s.starts_at >= @from)
                  AND (@to IS NULL OR s.starts_at <= @to)
                  AND (NOT @hasGeo OR p.public_geo IS NULL OR ST_DWithin(
                        p.public_geo, ST_Point(@longitude, @latitude, 4326)::geography, @radius))
                ORDER BY
                    CASE WHEN @hasGeo AND p.public_geo IS NOT NULL
                         THEN ST_Distance(p.public_geo, ST_Point(@longitude, @latitude, 4326)::geography)
                         ELSE NULL END NULLS LAST,
                    s.starts_at NULLS LAST
                LIMIT @limit OFFSET @offset
                """,
                new
                {
                    city,
                    district,
                    categoryId,
                    q,
                    from,
                    to,
                    hasGeo,
                    latitude = latitude ?? 0,
                    longitude = longitude ?? 0,
                    radius,
                    beginnerFriendlyThreshold = FeedbackPolicy.BeginnerFriendlyVerificationThreshold,
                    limit = take,
                    offset = skip
                }, ct);
            await ActivityLocalization.AttachAsync(db, rows, ct);
            return ApiSupport.Ok(rows, new { limit = take, offset = skip, count = rows.Count });
        });

        api.MapGet("/events/{id:guid}", async (
            Guid id, HttpContext context, Db db, CancellationToken ct) =>
        {
            var viewerId = ApiSupport.GetOptionalUserId(context);
            var item = await db.QueryOneAsync(
                $"""
                SELECT e.*,
                       city_region.name_zh_cn AS city_name,
                       city_region.name_ko_kr AS city_name_ko_kr,
                       city_region.name_en_us AS city_name_en_us,
                       district_region.name_zh_cn AS district_name,
                       district_region.name_ko_kr AS district_name_ko_kr,
                       district_region.name_en_us AS district_name_en_us,
                       municipality.code AS municipality_code,
                       municipality.name_zh_cn AS municipality_name,
                       municipality.name_ko_kr AS municipality_name_ko_kr,
                       municipality.name_en_us AS municipality_name_en_us,
                       {ActivityQueries.CoverThumbnail},
                       {ActivityQueries.CoverCategoryCodes},
                       CASE WHEN cover.id IS NOT NULL THEN '/uploads/' || cover.storage_key END AS cover_original_url,
                       COALESCE(e.custom_subcategory, c.name_zh_cn) AS category_name,
                       c.icon AS category_icon, (SELECT ea.image_url FROM emoji_asset ea WHERE ea.is_active AND (ea.key=c.icon_key OR ea.emoji=replace(replace(c.icon,'️',''),'︎','')) ORDER BY (ea.key=c.icon_key) DESC NULLS LAST LIMIT 1) AS category_icon_url,
                       CASE WHEN e.organizer_user_id=@viewerId OR EXISTS (
                           SELECT 1 FROM event_member viewer_member
                           WHERE viewer_member.event_id=e.id AND viewer_member.user_id=@viewerId
                             AND viewer_member.status IN ('approved','attended')
                       ) THEN p.name END AS place_name,
                       CASE WHEN e.organizer_user_id=@viewerId OR EXISTS (
                           SELECT 1 FROM event_member viewer_member
                           WHERE viewer_member.event_id=e.id AND viewer_member.user_id=@viewerId
                             AND viewer_member.status IN ('approved','attended')
                       ) THEN p.address_public END AS address_public,
                       CASE WHEN e.organizer_user_id=@viewerId OR EXISTS (
                           SELECT 1 FROM event_member viewer_member
                           WHERE viewer_member.event_id=e.id AND viewer_member.user_id=@viewerId
                             AND viewer_member.status IN ('approved','attended')
                       ) THEN ST_Y(p.public_geo::geometry) END AS public_latitude,
                       CASE WHEN e.organizer_user_id=@viewerId OR EXISTS (
                           SELECT 1 FROM event_member viewer_member
                           WHERE viewer_member.event_id=e.id AND viewer_member.user_id=@viewerId
                             AND viewer_member.status IN ('approved','attended')
                       ) THEN ST_X(p.public_geo::geometry) END AS public_longitude,
                       up.nickname AS organizer_name, member_level(e.organizer_user_id) AS organizer_level,
                       COALESCE(organizer_avatar.image_url, CASE
                           WHEN up.avatar_url LIKE '/uploads/%' THEN up.avatar_url
                           ELSE NULL
                       END) AS organizer_avatar,
                       COALESCE(ts.score, 0) AS organizer_score,
                       COALESCE(ts.review_count, 0) AS organizer_review_count,
                       beginner_feedback.verified AS beginner_friendly_verified,
                       (e.beginner_friendly_claimed OR
                        beginner_feedback.verified) AS beginner_friendly,
                       (
                           SELECT viewer_member.status
                           FROM event_member viewer_member
                           WHERE viewer_member.event_id=e.id AND viewer_member.user_id=@viewerId
                           LIMIT 1
                       ) AS viewer_membership_status,
                       EXISTS (
                           SELECT 1 FROM conversation c
                           JOIN conversation_member cm ON cm.conversation_id=c.id
                           WHERE {ActivityChatAccess}
                       ) AS viewer_can_open_chat
                FROM event e
                JOIN category c ON c.id=e.category_id
                {ActivityQueries.CoverCategoryJoins}
                {ActivityQueries.CoverMediaJoin}
                LEFT JOIN administrative_region city_region ON city_region.code=e.city_code
                LEFT JOIN administrative_region district_region ON district_region.code=e.district_code
                LEFT JOIN administrative_region municipality ON district_region.level=3 AND municipality.code=district_region.parent_code
                LEFT JOIN place p ON p.id=e.place_id
                LEFT JOIN user_profile up ON up.user_id=e.organizer_user_id
                LEFT JOIN system_avatar organizer_avatar
                  ON up.avatar_url='system:'||organizer_avatar.id::text
                LEFT JOIN trust_snapshot ts ON ts.user_id=e.organizer_user_id
                LEFT JOIN LATERAL (
                    SELECT count(DISTINCT beginner_endorsement.from_user_id)
                               >= @beginnerFriendlyThreshold AS verified
                    FROM endorsement beginner_endorsement
                    WHERE beginner_endorsement.target_user_id=e.organizer_user_id
                      AND beginner_endorsement.target_type='activity'
                      AND beginner_endorsement.tag_code='newcomer_friendly'
                ) beginner_feedback ON true
                WHERE e.id=@id AND e.deleted_at IS NULL
                  AND (e.status<>'hidden' OR e.organizer_user_id=@viewerId)
                """, new
                {
                    id,
                    viewerId,
                    beginnerFriendlyThreshold = FeedbackPolicy.BeginnerFriendlyVerificationThreshold
                }, ct);
            if (item is null) throw new ApiException(404, "event_not_found", "活动不存在");
            await ActivityLocalization.AttachAsync(db, [item], ct);

            var schedules = await db.QueryAsync(
                """
                SELECT id, starts_at, ends_at, check_in_opens_at, check_in_closes_at, timezone, status
                FROM event_schedule WHERE event_id=@id ORDER BY starts_at
                """, new { id }, ct);
            var tags = await db.QueryAsync(
                """
                SELECT i.id, i.code, i.name_zh_cn, i.icon
                FROM event_tag et JOIN interest i ON i.id=et.interest_id
                WHERE et.event_id=@id ORDER BY i.sort_order
                """, new { id }, ct);
            var members = await db.QueryAsync(
                """
                SELECT em.user_id, em.member_role, em.status, member_level(em.user_id) AS member_level, up.nickname, COALESCE(member_avatar.image_url, up.avatar_url) AS avatar_url
                FROM event_member em
                LEFT JOIN user_profile up ON up.user_id=em.user_id
                LEFT JOIN system_avatar member_avatar ON up.avatar_url='system:'||member_avatar.id::text
                WHERE em.event_id=@id AND em.status IN ('approved', 'attended')
                  AND EXISTS (
                      SELECT 1 FROM event visible WHERE visible.id=@id AND (
                          visible.organizer_user_id=@viewerId OR EXISTS (
                              SELECT 1 FROM event_member viewer WHERE viewer.event_id=visible.id
                              AND viewer.user_id=@viewerId AND viewer.status IN ('approved','attended')
                              AND viewer.left_at IS NULL
                          )
                      )
                  )
                ORDER BY em.joined_at
                """, new { id, viewerId }, ct);
            FeedbackEligibility? feedback = null;
            if (viewerId.HasValue)
                feedback = await FeedbackPolicy.ResolveAsync(
                    db, id, viewerId.Value, "activity", null, ct);
            var customFeedbackTags = viewerId == (Guid)item["organizer_user_id"]!
                ? await db.QueryAsync("""
                    SELECT label, count(*) AS count
                    FROM endorsement
                    CROSS JOIN LATERAL unnest(custom_tags) AS custom(label)
                    WHERE context_event_id=@id AND target_type='activity'
                    GROUP BY label ORDER BY count(*) DESC, label LIMIT 30
                    """, new { id }, ct)
                : null;
            return ApiSupport.Ok(new { item, schedules, tags, members, feedback, customFeedbackTags });
        });

        api.MapPut("/events/{id:guid}/confirmation", async (
            Guid id, EventConfirmationRequest input, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var item = await db.QueryOneAsync(
                """
                UPDATE event
                SET confirmed_at=CASE WHEN @confirmed THEN COALESCE(confirmed_at,now()) ELSE NULL END
                WHERE id=@id AND organizer_user_id=@userId AND deleted_at IS NULL
                  AND status IN ('published','full')
                RETURNING id,confirmed_at,row_version
                """, new { id, userId, input.Confirmed }, ct);
            if (item is null)
                throw new ApiException(404, "event_not_found", "活动不存在或当前不能修改确认状态");
            return ApiSupport.Ok(item);
        });

        api.MapGet("/users/{id:guid}/public-profile", async (
            Guid id, Guid? eventId, HttpContext context, Db db, CancellationToken ct) =>
        {
            context.Response.Headers.CacheControl = "private, no-store";
            var viewerId = ApiSupport.GetOptionalUserId(context);
            var profile = await db.QueryOneAsync(
                """
                SELECT u.id, member_level(u.id) AS member_level, COALESCE(up.nickname, '用户') AS nickname, COALESCE(member_avatar.image_url, up.avatar_url) AS avatar_url, up.web_public_bio AS bio,
                       (SELECT count(*) FROM endorsement en WHERE en.target_user_id=u.id) AS like_count,
                       home.name_zh_cn AS home_region_name, home.name_ko_kr AS home_region_name_ko_kr,
                       home.name_en_us AS home_region_name_en_us,
                       parent.name_zh_cn AS home_parent_name, parent.name_ko_kr AS home_parent_name_ko_kr,
                       parent.name_en_us AS home_parent_name_en_us
                FROM app_user u
                LEFT JOIN user_profile up ON up.user_id=u.id
                LEFT JOIN system_avatar member_avatar ON up.avatar_url='system:'||member_avatar.id::text
                LEFT JOIN administrative_region home ON up.show_home_region AND home.code=up.home_region_code AND home.is_active
                LEFT JOIN administrative_region parent ON parent.code=home.parent_code AND parent.is_active
                WHERE u.id=@id AND u.status='active' AND u.deleted_at IS NULL
                  AND (@viewerId::uuid IS NULL OR @viewerId=u.id OR direct_contact_visible(@viewerId,u.id))
                """, new { id, viewerId }, ct);
            if (profile is null)
                throw new ApiException(404, "user_not_found", "用户不存在");
            var positiveTags = await db.QueryAsync(
                """
                SELECT tag_code, count(*) AS count
                FROM endorsement
                WHERE target_user_id=@id AND tag_code IS NOT NULL
                GROUP BY tag_code
                ORDER BY count(*) DESC, tag_code
                LIMIT 3
                """, new { id }, ct);
            profile["activities"] = await db.QueryAsync($"""
                SELECT e.id,e.status AS event_status,e.title,e.description,
                       e.min_age,e.max_age,e.price_min,e.price_max,e.price_amount,
                       e.approved_count,e.capacity,
                       COALESCE(e.custom_subcategory, c.name_zh_cn) AS category_name,
                       {ActivityQueries.CoverCategoryCodes},
                       {ActivityQueries.CoverThumbnail},
                       (SELECT min(starts_at) FROM event_schedule s WHERE s.event_id=e.id AND s.status='scheduled') AS starts_at,
                       (SELECT max(ends_at) FROM event_schedule s WHERE s.event_id=e.id) AS ends_at
                FROM event e JOIN category c ON c.id=e.category_id
                {ActivityQueries.CoverCategoryJoins}
                {ActivityQueries.CoverMediaJoin}
                WHERE e.organizer_user_id=@id AND e.visibility='public' AND e.deleted_at IS NULL
                  AND (e.status IN ('published','full','completed') OR (e.status='cancelled' AND @viewerId::uuid=@id))
                ORDER BY CASE WHEN e.status IN ('published','full') AND
                    EXISTS (SELECT 1 FROM event_schedule s WHERE s.event_id=e.id AND s.status='scheduled' AND s.ends_at>now())
                    THEN 0 ELSE 1 END, starts_at DESC NULLS LAST, e.id LIMIT 100
                """, new { id, viewerId }, ct);
            profile["positive_tags"] = positiveTags;
            if (viewerId.HasValue && eventId.HasValue)
            {
                var feedback = await FeedbackPolicy.ResolveAsync(
                    db, eventId.Value, viewerId.Value, "user", id, ct);
                profile["feedback_eligible"] = feedback.Eligible;
                profile["viewer_like_tag"] = feedback.LikeTag;
                profile["viewer_report_tag"] = feedback.ReportTag;
            }
            else
            {
                profile["feedback_eligible"] = false;
                profile["viewer_like_tag"] = null;
                profile["viewer_report_tag"] = null;
            }
            return ApiSupport.Ok(profile);
        });

        api.MapPost("/events/covers", async (
            HttpContext context, IFormFile cover, Db db, MediaStorage media,
            CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            EventCoverImageValidator.Validate(cover);
            var mediaId = Guid.NewGuid();
            var storageKey = $"events/{userId:N}/{mediaId:N}.jpg";
            var thumbnailStorageKey = $"events/{userId:N}/{mediaId:N}.thumb.webp";
            var path = media.GetPath(storageKey);
            var thumbnailPath = media.GetPath(thumbnailStorageKey);
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            try
            {
                await using (var output = File.Create(path))
                    await cover.CopyToAsync(output, ct);
                var thumbnail = await ImageThumbnailService.CreateWebpAsync(
                    path, thumbnailPath, 640, 480, ct);
                await db.ExecuteAsync(
                    """
                    INSERT INTO media_asset (
                        id, owner_user_id, storage_key, mime_type, byte_size, width, height,
                        thumbnail_storage_key, thumbnail_mime_type, thumbnail_byte_size,
                        thumbnail_width, thumbnail_height, status)
                    VALUES (
                        @mediaId, @userId, @storageKey, 'image/jpeg', @byteSize, 1280, 960,
                        @thumbnailStorageKey, 'image/webp', @thumbnailByteSize,
                        @thumbnailWidth, @thumbnailHeight, 'ready')
                    """, new
                    {
                        mediaId, userId, storageKey, byteSize = cover.Length, thumbnailStorageKey,
                        thumbnailByteSize = thumbnail.ByteSize,
                        thumbnailWidth = thumbnail.Width,
                        thumbnailHeight = thumbnail.Height
                    }, ct);
            }
            catch
            {
                if (File.Exists(path)) File.Delete(path);
                if (File.Exists(thumbnailPath)) File.Delete(thumbnailPath);
                throw;
            }
            return ApiSupport.Ok(new
            {
                coverMediaId = mediaId,
                coverUrl = $"/uploads/{thumbnailStorageKey}",
                coverOriginalUrl = $"/uploads/{storageKey}"
            });
        }).DisableAntiforgery();

        api.MapDelete("/events/covers/{id:guid}", async (
            Guid id, HttpContext context, Db db, MediaStorage media,
            CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var deleted = await db.QueryOneAsync(
                """
                UPDATE media_asset SET deleted_at=now()
                WHERE id=@id AND owner_user_id=@userId AND deleted_at IS NULL
                  AND NOT EXISTS (SELECT 1 FROM event WHERE cover_media_id=@id AND deleted_at IS NULL)
                  AND NOT activity_recap_uses_media(@id)
                RETURNING storage_key, thumbnail_storage_key
                """, new { id, userId }, ct);
            if (deleted is null)
                throw new ApiException(404, "cover_not_found", "图片不存在或已被活动使用");
            media.DeleteFile((string?)deleted["storage_key"]);
            media.DeleteFile((string?)deleted["thumbnail_storage_key"]);
            return ApiSupport.Ok(new { id });
        });

        api.MapPost("/events", (HttpContext context, CreateEventRequest request, Db db, CancellationToken ct) =>
            db.InTransactionAsync(transaction => CreateEventAsync(
                ApiSupport.RequireUserId(context), request, transaction, ct), ct));

        api.MapPatch("/events/{id:guid}", async (
            Guid id, HttpContext context, UpdateEventRequest request, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            string? customSubcategory = null;
            if (request.CategoryId is not null)
            {
                var categorySelectable = await db.ScalarAsync<int>(
                    "SELECT count(*) FROM category WHERE id=@categoryId AND level=2 AND is_active",
                    new { request.CategoryId }, ct);
                if (categorySelectable == 0)
                    throw new ApiException(400, "category_not_selectable", "请选择有效的细分类");
                var requiresCustomLabel = await db.ScalarAsync<int>(
                    "SELECT count(*) FROM category WHERE id=@categoryId AND requires_custom_label",
                    new { request.CategoryId }, ct) > 0;
                customSubcategory = request.CustomSubcategory?.Trim();
                if (requiresCustomLabel && (string.IsNullOrWhiteSpace(customSubcategory) ||
                                customSubcategory.EnumerateRunes().Count() > 15))
                    throw new ApiException(400, "custom_subcategory_invalid", "请填写 1 至 15 字的小分类");
                if (!requiresCustomLabel && !string.IsNullOrEmpty(customSubcategory))
                    throw new ApiException(400, "custom_subcategory_unexpected", "该分类不支持自定义小分类");
            }
            else if (request.CustomSubcategory is not null)
                throw new ApiException(400, "category_required", "修改小分类时请同时选择分类");
            if (request.UpdateAgeRange)
            {
                if (request.MinAge is < PrivacyRules.MinimumAge || request.MaxAge is < PrivacyRules.MinimumAge ||
                    (request.MinAge.HasValue && request.MaxAge.HasValue && request.MinAge > request.MaxAge))
                    throw new ApiException(400, "age_range_invalid", "建议参加年龄范围无效");
            }
            if (request.UpdatePriceRange &&
                (request.PriceMin is null || request.PriceMin < 0 ||
                 (request.PriceMax.HasValue && request.PriceMax < request.PriceMin)))
                throw new ApiException(400, "price_range_invalid", "人均费用范围无效");
            var item = await db.QueryOneAsync(
                """
                UPDATE event
                SET title=COALESCE(@title, title),
                    description=COALESCE(@description, description),
                    category_id=COALESCE(@categoryId, category_id),
                    custom_subcategory=CASE WHEN @categoryId IS NULL THEN custom_subcategory
                                            ELSE @customSubcategory END,
                    capacity=COALESCE(@capacity, capacity),
                    approval_mode=COALESCE(@approvalMode, approval_mode),
                    beginner_friendly_claimed=COALESCE(@beginnerFriendly, beginner_friendly_claimed),
                    visibility=COALESCE(@visibility, visibility),
                    min_age=CASE WHEN @updateAgeRange THEN @minAge ELSE min_age END,
                    max_age=CASE WHEN @updateAgeRange THEN @maxAge ELSE max_age END,
                    price_min=CASE WHEN @updatePriceRange THEN @priceMin ELSE price_min END,
                    price_max=CASE WHEN @updatePriceRange THEN @priceMax ELSE price_max END,
                    price_amount=CASE WHEN @updatePriceRange THEN
                        CASE WHEN @priceMax IS NOT NULL AND @priceMin=@priceMax THEN @priceMin ELSE NULL END
                        ELSE price_amount END,
                    row_version=row_version
                WHERE id=@id AND organizer_user_id=@userId AND deleted_at IS NULL
                  AND row_version=@rowVersion
                RETURNING id, title, description, status, capacity, approval_mode,
                          min_age, max_age, price_min, price_max, price_amount, price_currency,
                          beginner_friendly_claimed, visibility, row_version, updated_at
                """, new
                {
                    id,
                    userId,
                    request.Title,
                    request.Description,
                    request.CategoryId,
                    customSubcategory,
                    request.Capacity,
                    request.ApprovalMode,
                    request.BeginnerFriendly,
                    request.Visibility,
                    request.UpdateAgeRange,
                    request.MinAge,
                    request.MaxAge,
                    request.UpdatePriceRange,
                    request.PriceMin,
                    request.PriceMax,
                    request.RowVersion
                }, ct);
            if (item is null)
                throw new ApiException(409, "version_conflict", "活动不存在、无权限或已被其他人更新");
            return ApiSupport.Ok(item);
        });

        api.MapPut("/events/{id:guid}/cover", async (
            Guid id, HttpContext context, ReplaceEventCoverRequest request, Db db,
            CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var item = await db.QueryOneAsync(
                """
                WITH replacement AS (
                    UPDATE event e
                    SET cover_media_id=@coverMediaId,
                        cover_review_status='pending',
                        cover_review_reason=NULL,
                        row_version=row_version+1
                    WHERE e.id=@id AND e.organizer_user_id=@userId AND e.deleted_at IS NULL
                      AND e.cover_media_id IS DISTINCT FROM @coverMediaId
                      AND (e.cover_media_id IS NULL OR e.cover_review_status='rejected')
                      AND EXISTS (
                          SELECT 1 FROM media_asset ma
                          WHERE ma.id=@coverMediaId AND ma.owner_user_id=@userId
                            AND ma.mime_type='image/jpeg' AND ma.status='ready'
                            AND ma.deleted_at IS NULL
                            AND NOT activity_recap_uses_media(ma.id)
                      )
                    RETURNING e.id, e.cover_media_id, e.cover_review_status,
                              e.cover_review_reason, e.row_version
                ), submitted AS (
                    INSERT INTO event_cover_review (event_id, media_asset_id)
                    SELECT id, cover_media_id FROM replacement
                    ON CONFLICT (media_asset_id) DO NOTHING
                )
                SELECT * FROM replacement
                """, new { id, userId, request.CoverMediaId }, ct);
            if (item is null)
                throw new ApiException(409, "cover_replace_failed",
                    "图片不存在、无权使用，或活动图片已经变更");
            return ApiSupport.Ok(item);
        });

        api.MapPost("/events/{id:guid}/publish", async (
            Guid id, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var item = await db.QueryOneAsync(
                """
                UPDATE event SET status='published', published_at=COALESCE(published_at, now())
                WHERE id=@id AND organizer_user_id=@userId AND status IN ('draft', 'pending_review')
                RETURNING id, status, published_at, row_version
                """, new { id, userId }, ct);
            if (item is null) throw new ApiException(409, "cannot_publish", "活动状态不允许发布");
            return ApiSupport.Ok(item);
        });

        api.MapPost("/events/{id:guid}/cancel", async (
            Guid id, HttpContext context, CancelEventRequest request, Db db,
            RealtimeConnectionManager realtime, PushNotificationService push,
            ILoggerFactory loggerFactory, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var reason = EventCancellation.ValidateReason(request.Reason);
            var item = await db.QueryOneAsync(EventCancellation.Sql, new { id, userId, reason }, ct);
            if (item is null) throw new ApiException(409, "cannot_cancel", "活动不可取消");
            // Delivery is best effort after persistence; a transport failure must
            // not report an already committed cancellation as a failed operation.
            try
            {
                var conversationId = (Guid)item["conversation_id"]!;
                var messageId = (Guid)item["message_id"]!;
                var recipients = await db.QueryAsync(
                    "SELECT user_id FROM conversation_member WHERE conversation_id=@conversationId AND left_at IS NULL",
                    new { conversationId }, ct);
                var recipientIds = recipients.Select(row => (Guid)row["user_id"]!).ToArray();
                await realtime.PublishAsync(recipientIds, "message.created", new { conversationId, messageId }, ct);
                await push.SendToUsersAsync(db, recipientIds.Where(recipient => recipient != userId),
                    "活动取消", $"取消原因：{reason}", new Dictionary<string, string>
                    {
                        ["type"] = "message.created",
                        ["conversationId"] = conversationId.ToString(),
                        ["messageId"] = messageId.ToString()
                    }, ct);
            }
            catch (Exception exception)
            {
                loggerFactory.CreateLogger("EventCancellation").LogWarning(exception,
                    "Cancellation persisted; clients will synchronize the group notice later");
            }
            return ApiSupport.Ok(item);
        });

        api.MapGet("/events/{id:guid}/conversation", async (
            Guid id, HttpContext context, Db db, CancellationToken ct) =>
        {
            var viewerId = ApiSupport.RequireUserId(context);
            var conversation = await db.QueryOneAsync($"""
                SELECT c.id,c.status,c.conversation_type,e.title AS display_title,
                    0 AS unread_count,
                    (SELECT count(*) FROM conversation_member peer WHERE peer.conversation_id=c.id AND peer.left_at IS NULL) AS member_count
                FROM event e JOIN conversation c ON c.event_id=e.id
                JOIN conversation_member cm ON cm.conversation_id=c.id
                WHERE e.id=@id AND e.deleted_at IS NULL AND {ActivityChatAccess}
                """, new { id, viewerId }, ct)
                ?? throw new ApiException(403, "event_chat_unavailable", "当前无法进入活动群聊，请确认参与状态或是否已退出群聊。");
            return ApiSupport.Ok(conversation);
        });

        api.MapPost("/events/{id:guid}/join", async (
            Guid id, HttpContext context, JoinEventRequest request, Db db,
            RealtimeConnectionManager realtime, PushNotificationService push,
            CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            if (request.PartySize is < 1 or > 20)
                throw new ApiException(400, "party_size_invalid", "报名人数需要为 1–20 人");
            var member = await db.JoinEventAsync(
                id, userId, request.PartySize, request.Note, request.ShareContact, ct);
            var activity = await db.QueryOneAsync(
                "SELECT organizer_user_id, title FROM event WHERE id=@id", new { id }, ct);
            if (activity is not null)
            {
                var organizerId = (Guid)activity["organizer_user_id"]!;
                await realtime.PublishAsync([organizerId], "notification.created", new
                {
                    notificationType = "event_application_received",
                    eventId = id
                }, ct);
                await push.SendToUsersAsync(db, [organizerId], "活动收到新报名",
                    $"有人报名了「{activity["title"]}」，请查看报名信息",
                    new Dictionary<string, string>
                    {
                        ["type"] = "notification.created",
                        ["notificationType"] = "event_application_received",
                        ["eventId"] = id.ToString()
                    }, ct);
            }
            return ApiSupport.Ok(member);
        });

        api.MapPost("/events/{id:guid}/leave", async (
            Guid id, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var member = await db.LeaveEventAsync(id, userId, ct);
            return ApiSupport.Ok(member);
        });

        api.MapGet("/events/{id:guid}/members", async (
            Guid id, HttpContext context, Db db, string? status, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var allowed = await db.ScalarAsync<long>(
                "SELECT count(*) FROM event WHERE id=@id AND organizer_user_id=@userId",
                new { id, userId }, ct);
            if (allowed == 0) throw new ApiException(403, "forbidden", "只有组织者可以查看成员管理");
            return ApiSupport.Ok(await db.QueryAsync(
                """
                SELECT em.id, em.user_id, em.member_role, em.status, em.waitlist_position,
                       em.party_size, em.application_note, em.share_contact,
                       em.rejection_reason, em.reviewed_at, em.joined_at, em.checked_in_at,
                       em.created_at,
                       member_level(em.user_id) AS member_level,
                       up.nickname, COALESCE(member_avatar.image_url, up.avatar_url) AS avatar_url, COALESCE(ts.score, 0) AS trust_score,
                       (SELECT count(*) FROM endorsement en WHERE en.target_user_id=em.user_id) AS like_count,
                       member_risk.category_code AS member_risk_tag
                FROM event_member em
                LEFT JOIN user_profile up ON up.user_id=em.user_id
                LEFT JOIN system_avatar member_avatar ON up.avatar_url='system:'||member_avatar.id::text
                LEFT JOIN trust_snapshot ts ON ts.user_id=em.user_id
                LEFT JOIN LATERAL (
                    SELECT r.category_code
                    FROM report r
                    WHERE r.reported_user_id=em.user_id
                      AND r.context_event_id IS NOT NULL
                      AND r.target_type='user' AND r.status<>'dismissed'
                    GROUP BY r.category_code
                    HAVING count(DISTINCT r.reporter_user_id)>=3
                    ORDER BY count(DISTINCT r.reporter_user_id) DESC, r.category_code
                    LIMIT 1
                ) member_risk ON true
                WHERE em.event_id=@id AND (@status IS NULL OR em.status=@status)
                ORDER BY em.created_at
                """, new { id, status }, ct));
        });

        api.MapPost("/events/{id:guid}/members/{memberUserId:guid}/approve", async (
            Guid id, Guid memberUserId, HttpContext context, Db db,
            RealtimeConnectionManager realtime, PushNotificationService push,
            CancellationToken ct) =>
        {
            var member = await db.ReviewMemberAsync(
                id, memberUserId, ApiSupport.RequireUserId(context), true, null, ct);
            await PublishReviewAsync(db, realtime, push, id, memberUserId, true, null, ct);
            return ApiSupport.Ok(member);
        });

        api.MapPost("/events/{id:guid}/members/{memberUserId:guid}/reject", async (
            Guid id, Guid memberUserId, HttpContext context, RejectApplicationRequest request,
            Db db, RealtimeConnectionManager realtime, PushNotificationService push,
            CancellationToken ct) =>
        {
            var reason = request.Reason?.Trim();
            if (reason is null || reason.Length is < 2 or > 300)
                throw new ApiException(400, "rejection_reason_required", "拒绝理由需要为 2–300 字");
            var member = await db.ReviewMemberAsync(
                id, memberUserId, ApiSupport.RequireUserId(context), false, reason, ct);
            await PublishReviewAsync(db, realtime, push, id, memberUserId, false, reason, ct);
            return ApiSupport.Ok(member);
        });

        api.MapPost("/events/{id:guid}/check-in", async (
            Guid id, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var member = await db.InEventAdmissionAsync(id, userId, async transaction =>
            {
                var checkedIn = await transaction.QueryOneAsync(
                    """
                    UPDATE event_member
                    SET status='attended', checked_in_at=now(), check_in_method='code'
                    WHERE event_id=@id AND user_id=@userId AND status='approved'
                    RETURNING id, event_id, user_id, status, checked_in_at
                    """, new { id, userId }, ct);
                return checkedIn ?? throw new ApiException(409, "cannot_check_in", "未获准参加或已签到");
            }, ct);
            return ApiSupport.Ok(member);
        });

        return api;
    }

    internal static async Task PublishReviewAsync(
        Db db,
        RealtimeConnectionManager realtime,
        PushNotificationService push,
        Guid eventId,
        Guid memberUserId,
        bool approved,
        string? rejectionReason,
        CancellationToken ct)
    {
        var activityTitle = await db.ScalarAsync<string>(
            "SELECT title FROM event WHERE id=@eventId", new { eventId }, ct) ?? "活动";
        var notificationType = approved
            ? "event_application_approved"
            : "event_application_rejected";
        await realtime.PublishAsync([memberUserId], "notification.created", new
        {
            notificationType,
            eventId,
            status = approved ? "approved" : "rejected"
        }, ct);
        var body = approved
            ? $"你申请的「{activityTitle}」已确认加入"
            : $"你申请的「{activityTitle}」本次未能加入：{rejectionReason}";
        await push.SendToUsersAsync(db, [memberUserId],
            approved ? "已确认加入活动" : "本次未能加入活动",
            body,
            new Dictionary<string, string>
            {
                ["type"] = "notification.created",
                ["notificationType"] = notificationType,
                ["eventId"] = eventId.ToString()
            }, ct);
    }

    internal static async Task<IResult> CreateEventAsync(
        Guid userId, CreateEventRequest request, Db db, CancellationToken ct,
        Guid? existingRecurrenceId = null, int occurrenceIndex = 0, bool appRecurrence = false)
    {
        await db.ExecuteAsync("SELECT lock_event_user(@userId)", new { userId }, ct);
        if (!appRecurrence && request.RepeatDates is not null)
            throw new ApiException(400, "recurrence_invalid", "自定义重复日期需通过 App 定期活动发布入口提交。");
        await MemberPrivileges.CheckPublicationAsync(db, userId, request.RepeatFrequency is not null || existingRecurrenceId.HasValue, ct);
        if (request.ApprovalMode is not (null or "manual" or "auto" or "automatic"))
            throw new ApiException(400, "approval_mode_invalid", "请选择有效的报名方式");
        if (request.EndsAt <= request.StartsAt)
            throw new ApiException(400, "invalid_schedule", "结束时间必须晚于开始时间");
        if (request.MinAge is < PrivacyRules.MinimumAge || request.MaxAge is < PrivacyRules.MinimumAge ||
            (request.MinAge.HasValue && request.MaxAge.HasValue && request.MinAge > request.MaxAge))
            throw new ApiException(400, "age_range_invalid", "建议参加年龄范围无效");
        if (request.MinParticipants < 2 || request.Capacity < request.MinParticipants)
            throw new ApiException(400, "capacity_invalid", "人数范围无效");
        if (request.PriceMin < 0 || (request.PriceMax.HasValue && request.PriceMax < request.PriceMin))
            throw new ApiException(400, "price_range_invalid", "人均费用范围无效");
        var categorySelectable = await db.ScalarAsync<int>(
            "SELECT count(*) FROM category WHERE id=@categoryId AND level=2 AND is_active",
            new { request.CategoryId }, ct);
        if (categorySelectable == 0)
            throw new ApiException(400, "category_not_selectable", "请选择有效的细分类");
        var requiresCustomLabel = await db.ScalarAsync<int>(
            "SELECT count(*) FROM category WHERE id=@categoryId AND requires_custom_label",
            new { request.CategoryId }, ct) > 0;
        var customSubcategory = request.CustomSubcategory?.Trim();
        if (requiresCustomLabel && (string.IsNullOrWhiteSpace(customSubcategory) ||
                        customSubcategory.EnumerateRunes().Count() > 15))
            throw new ApiException(400, "custom_subcategory_invalid", "请填写 1 至 15 字的小分类");
        if (!requiresCustomLabel && !string.IsNullOrEmpty(customSubcategory))
            throw new ApiException(400, "custom_subcategory_unexpected", "该分类不支持自定义小分类");
        if (request.CoverMediaId is Guid coverMediaId && await db.ScalarAsync<int>(
            "SELECT count(*) FROM media_asset WHERE id=@coverMediaId AND owner_user_id=@userId AND mime_type='image/jpeg' AND status='ready' AND deleted_at IS NULL AND NOT activity_recap_uses_media(id)",
            new { coverMediaId, userId }, ct) == 0)
            throw new ApiException(400, "cover_invalid", "活动图片不存在或无权使用");
        var regionValid = await db.ScalarAsync<int>(
            ActivityQueries.ValidRegion, new { request.CityCode, request.DistrictCode }, ct);
        if (regionValid == 0)
            throw new ApiException(400, "region_invalid", "请选择有效的城市和地区");

        var recurrenceId = existingRecurrenceId;
        if (request.RepeatFrequency is not null && existingRecurrenceId is null)
            recurrenceId = appRecurrence
                ? await RecurringEventEndpoints.CreateAppPlanAsync(db, userId, request, ct)
                : await RecurringEventEndpoints.CreatePlanAsync(db, userId, request, ct);
        var eventId = Guid.NewGuid();
        Guid? placeId = null;
        if (request.Place is not null)
        {
            placeId = Guid.NewGuid();
            await db.ExecuteAsync(
                """
                INSERT INTO place (
                    id, provider, provider_place_id, name, city_code, district_code,
                    address_public, public_geo,
                    created_by_user_id
                )
                VALUES (
                    @placeId, 'manual', @placeId::text, @name, @cityCode, @districtCode, @addressPublic,
                    CASE WHEN @longitude IS NULL OR @latitude IS NULL THEN NULL
                         ELSE ST_Point(@longitude, @latitude, 4326)::geography END, @userId
                )
                """, new
                {
                    placeId,
                    request.Place.Name,
                    request.CityCode,
                    request.DistrictCode,
                    request.Place.AddressPublic,
                    request.Place.Longitude,
                    request.Place.Latitude,
                    userId
                }, ct);
        }

        await db.ExecuteAsync(
            """
            WITH inserted_event AS (
                INSERT INTO event (
                    id, organizer_user_id, category_id, custom_subcategory, place_id, cover_media_id, title, description, recurrence_id, recurrence_index,
                    city_code, district_code, status, published_at, visibility, approval_mode,
                    beginner_friendly_claimed, min_participants, capacity, approved_count, min_age, max_age,
                    price_min, price_max, price_amount, price_currency, language_codes,
                    announcement, organizer_note, review_status
                )
                VALUES (
                    @eventId, @userId, @categoryId, @customSubcategory, @placeId, @coverMediaId, @title, @description, @recurrenceId, @recurrenceIndex,
                    @cityCode, @districtCode, 'published', now(), @visibility, @approvalMode,
                    @beginnerFriendly, @minParticipants, @capacity, 1, @minAge, @maxAge,
                    @priceMin, @priceMax,
                    CASE WHEN @priceMax IS NOT NULL AND @priceMin=@priceMax THEN @priceMin ELSE NULL END,
                    @priceCurrency, @languageCodes,
                    @announcement, @organizerNote, 'not_required'
                )
                RETURNING id
            ), inserted_schedule AS (
                INSERT INTO event_schedule (event_id, starts_at, ends_at)
                SELECT id, @startsAt, @endsAt FROM inserted_event
            ), inserted_cover_review AS (
                INSERT INTO event_cover_review (event_id, media_asset_id)
                SELECT id, @coverMediaId FROM inserted_event
                WHERE @coverMediaId IS NOT NULL
            )
            INSERT INTO event_member (event_id, user_id, member_role, status, joined_at)
            VALUES (@eventId, @userId, 'organizer', 'approved', now())
            """, new
            {
                eventId,
                userId,
                recurrenceId,
                recurrenceIndex = recurrenceId.HasValue ? (int?)occurrenceIndex : null,
                request.CategoryId,
                customSubcategory = requiresCustomLabel ? customSubcategory : null,
                request.CoverMediaId,
                placeId,
                title = request.Title.Trim(),
                description = request.Description.Trim(),
                request.CityCode,
                request.DistrictCode,
                visibility = request.Visibility ?? "public",
                approvalMode = request.ApprovalMode ?? "manual",
                beginnerFriendly = request.BeginnerFriendly,
                request.MinParticipants,
                request.Capacity,
                request.MinAge,
                request.MaxAge,
                request.PriceMin,
                request.PriceMax,
                priceCurrency = request.PriceCurrency ?? "KRW",
                languageCodes = request.LanguageCodes ?? ["zh-CN"],
                request.StartsAt,
                request.EndsAt,
                request.Announcement,
                request.OrganizerNote
            }, ct);

        await db.ExecuteAsync("SELECT enforce_event_user_schedule(@eventId,@userId,true)", new { eventId, userId }, ct);

        foreach (var interestId in request.InterestIds?.Distinct().Take(10) ?? [])
            await db.ExecuteAsync(
                "INSERT INTO event_tag (event_id, interest_id) VALUES (@eventId, @interestId) ON CONFLICT DO NOTHING",
                new { eventId, interestId }, ct);

        var beginnerFriendlyEndorsements = await db.ScalarAsync<long>(
            """
            SELECT count(DISTINCT from_user_id)
            FROM endorsement
            WHERE target_user_id=@userId AND target_type='activity'
              AND tag_code='newcomer_friendly'
            """, new { userId }, ct);
        var beginnerFriendlyVerified = beginnerFriendlyEndorsements >=
            FeedbackPolicy.BeginnerFriendlyVerificationThreshold;

        return ApiSupport.Created($"/api/v1/events/{eventId}", new
        {
            id = eventId,
            recurrenceId,
            status = "published",
            reviewStatus = "not_required",
            beginnerFriendly = request.BeginnerFriendly || beginnerFriendlyVerified,
            beginnerFriendlyClaimed = request.BeginnerFriendly,
            beginnerFriendlyVerified
        });
    }

    public sealed record EventConfirmationRequest(bool Confirmed);
}

public sealed record PlaceRequest(
    string Name, string? AddressPublic, double? Latitude, double? Longitude);
public sealed record CreateEventRequest(
    Guid CategoryId,
    string Title,
    string Description,
    string CityCode,
    string? DistrictCode,
    DateTime StartsAt,
    DateTime EndsAt,
    short MinParticipants,
    short Capacity,
    string? ApprovalMode,
    string? Visibility,
    short? MinAge,
    short? MaxAge,
    decimal PriceMin,
    decimal? PriceMax,
    string? PriceCurrency,
    bool BeginnerFriendly,
    string? Announcement,
    string? OrganizerNote,
    string[]? LanguageCodes,
    Guid[]? InterestIds,
    PlaceRequest? Place,
    string? CustomSubcategory,
    Guid? CoverMediaId,
    string? RepeatFrequency = null,
    short? RepeatCount = null,
    DateTime? RepeatUntil = null,
    DateOnly[]? RepeatDates = null);
public sealed record UpdateEventRequest(
    string? Title,
    string? Description,
    Guid? CategoryId,
    short? Capacity,
    string? ApprovalMode,
    bool? BeginnerFriendly,
    string? Visibility,
    long RowVersion,
    string? CustomSubcategory,
    bool UpdateAgeRange = false,
    short? MinAge = null,
    short? MaxAge = null,
    bool UpdatePriceRange = false,
    decimal? PriceMin = null,
    decimal? PriceMax = null);
public sealed record ReplaceEventCoverRequest(Guid CoverMediaId);
public sealed record CancelEventRequest(string Reason);
public sealed record JoinEventRequest(short PartySize, string? Note, bool ShareContact);
public sealed record RejectApplicationRequest(string? Reason);
