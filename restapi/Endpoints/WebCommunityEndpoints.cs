using Muda.Api.Infrastructure;

namespace Muda.Api.Endpoints;

public static class WebCommunityEndpoints
{
    private const int MaximumGroupCapacity = 50;
    private const string PublicEvent = """
        e.visibility='public' AND e.deleted_at IS NULL AND e.status IN ('published','full','completed')
        """;

    public static RouteGroupBuilder MapWebCommunityEndpoints(this RouteGroupBuilder api)
    {
        api.MapGet("/web/intents", async (Db db, CancellationToken ct) =>
            ApiSupport.Ok(await db.QueryAsync($"""
                SELECT i.id,i.title,i.description,r.name_zh_cn AS region_name,e.id AS event_id
                FROM web_intent i JOIN administrative_region r ON r.code=i.region_code
                JOIN app_user owner ON owner.id=i.owner_id AND owner.status='active' AND owner.deleted_at IS NULL
                LEFT JOIN event e ON e.id=i.event_id AND {PublicEvent}
                ORDER BY i.created_at DESC,i.id LIMIT 100
                """, cancellationToken: ct)));

        api.MapPost("/web/intents", async (IntentInput input, HttpContext context, Db db, CancellationToken ct) =>
        {
            var ownerId = ApiSupport.RequireUserId(context);
            var (title, description) = Validate(input.Title, input.Description);
            var id = Guid.NewGuid();
            var changed = await db.ExecuteAsync("""
                INSERT INTO web_intent(id,owner_id,title,description,region_code)
                SELECT @id,@ownerId,@title,@description,code FROM administrative_region
                WHERE code=@regionCode AND is_active
                """, new { id, ownerId, title, description, input.RegionCode }, ct);
            if (changed == 0) throw new ApiException(400, "region_invalid", "请选择地区");
            return ApiSupport.Ok(new { id });
        });

        api.MapGet("/web/intents/{id:guid}", async (Guid id, HttpContext context, Db db, CancellationToken ct) =>
        {
            var viewer = ApiSupport.GetOptionalUserId(context);
            var item = await db.QueryOneAsync($"""
                SELECT i.id,i.owner_id,i.title,i.description,r.name_zh_cn AS region_name,e.id AS event_id,
                       i.event_id IS NOT NULL AS converted,
                       (SELECT slot FROM web_intent_vote WHERE intent_id=i.id AND user_id=@viewer) AS viewer_slot
                FROM web_intent i JOIN administrative_region r ON r.code=i.region_code
                JOIN app_user owner ON owner.id=i.owner_id AND owner.status='active' AND owner.deleted_at IS NULL
                LEFT JOIN event e ON e.id=i.event_id AND {PublicEvent}
                WHERE i.id=@id
                """, new { id, viewer }, ct) ?? throw Missing();
            var votes = await db.QueryAsync("""
                SELECT slot,count(*) AS count FROM web_intent_vote WHERE intent_id=@id GROUP BY slot
                """, new { id }, ct);
            return ApiSupport.Ok(new { item, votes });
        });

        api.MapPut("/web/intents/{id:guid}/vote", async (Guid id, IntentVote input,
            HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            if (input.Slot is not ("saturday" or "sunday" or "either"))
                throw new ApiException(400, "slot_invalid", "请选择时段");
            var changed = await db.ExecuteAsync("""
                INSERT INTO web_intent_vote(intent_id,user_id,slot)
                SELECT i.id,@userId,@slot FROM web_intent i
                JOIN app_user owner ON owner.id=i.owner_id AND owner.status='active' AND owner.deleted_at IS NULL
                WHERE i.id=@id AND i.event_id IS NULL FOR UPDATE OF i
                ON CONFLICT (intent_id,user_id) DO UPDATE SET slot=EXCLUDED.slot
                """, new { id, userId, input.Slot }, ct);
            if (changed == 0) throw new ApiException(409, "intent_closed", "征集已结束或不存在");
            return ApiSupport.Ok(new { saved = true });
        });

        api.MapDelete("/web/intents/{id:guid}/vote", async (Guid id, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            await db.ExecuteAsync("""
                DELETE FROM web_intent_vote v USING web_intent i
                WHERE i.id=v.intent_id AND i.id=@id AND v.user_id=@userId AND i.event_id IS NULL
                """, new { id, userId }, ct);
            return ApiSupport.Ok(new { saved = false });
        });

        api.MapPut("/web/intents/{id:guid}/event", async (Guid id, EventReference input,
            HttpContext context, Db db, CancellationToken ct) =>
        {
            var ownerId = ApiSupport.RequireUserId(context);
            var changed = await db.ExecuteAsync($"""
                UPDATE web_intent i SET event_id=e.id FROM event e
                WHERE i.id=@id AND i.owner_id=@ownerId AND i.event_id IS NULL
                    AND e.id=@eventId AND e.organizer_user_id=@ownerId
                    AND {PublicEvent} AND e.status IN ('published','full')
                """, new { id, ownerId, input.EventId }, ct);
            if (changed == 0) throw new ApiException(409, "intent_event_invalid", "只能关联自己发起的公开活动");
            return ApiSupport.Ok(new { id });
        });

        api.MapGet("/web/groups", async (Db db, CancellationToken ct) =>
            ApiSupport.Ok(await db.QueryAsync("""
                SELECT g.id,g.owner_id,g.title,g.description,COALESCE(g.capacity,50) AS capacity,g.min_age,g.max_age,g.join_mode,
                    member_level(g.owner_id) AS owner_level,
                    (SELECT name_zh_cn FROM administrative_region WHERE code=g.region_code) AS region_name,
                    ARRAY(SELECT name_zh_cn::text FROM category WHERE id=ANY(g.category_ids) ORDER BY sort_order) AS categories,
                    COALESCE((SELECT code FROM category WHERE id=g.cover_category_id), 'other') AS cover_category_code,
                    (SELECT cover_image_url FROM category WHERE id=g.cover_category_id) AS category_cover_url,
                    CASE WHEN g.cover_storage_key IS NOT NULL THEN '/uploads/'||g.cover_storage_key END AS cover_url,(SELECT count(*) FROM web_group_member WHERE group_id=g.id) AS member_count
                FROM web_group g JOIN app_user owner ON owner.id=g.owner_id AND owner.status='active' AND owner.deleted_at IS NULL
                ORDER BY g.created_at DESC,g.id LIMIT 100
                """, cancellationToken: ct)));

        api.MapPost("/web/groups", async (GroupInput input, HttpContext context, Db db, CancellationToken ct) =>
        {
            var ownerId = ApiSupport.RequireUserId(context);
            await MemberPrivileges.RequireCommunityCreatorAsync(db, ownerId, ct);
            var (title, description) = Validate(input.Title, input.Description);
            var categoryIds = input.CategoryIds?.Distinct().ToArray() ?? [];
            if (input.Capacity is < 2 or > MaximumGroupCapacity)
                throw new ApiException(400, "group_capacity_invalid", "小组人数上限须为 2 至 50 人（含组主）。");
            if (input.MinAge is < 14 or > 120 ||
                input.MaxAge is < 14 or > 120 || input.MinAge > input.MaxAge ||
                input.JoinMode is not (null or "open" or "approval") || categoryIds.Length > 12)
                throw new ApiException(400, "group_settings_invalid", "请检查人数、年龄范围及加入方式。");
            if (await db.ScalarAsync<int>("SELECT count(*) FROM category WHERE id=ANY(@categoryIds) AND level=1 AND is_active",
                    new { categoryIds }, ct) != categoryIds.Length ||
                input.CoverCategoryId is Guid cover && !categoryIds.Contains(cover))
                throw new ApiException(400, "group_categories_invalid", "请选择有效的一级分类及其封面。");
            if (input.RegionCode is not null && await db.ScalarAsync<int>(
                "SELECT count(*) FROM administrative_region WHERE code=@regionCode AND is_active", new { input.RegionCode }, ct) == 0)
                throw new ApiException(400, "group_region_invalid", "请选择有效地区。");
            var id = Guid.NewGuid();
            await db.ExecuteAsync("""
                WITH created AS (
                    INSERT INTO web_group(id,owner_id,title,description,capacity,min_age,max_age,join_mode,category_ids,cover_category_id,region_code)
                    VALUES (@id,@ownerId,@title,@description,@capacity,@minAge,@maxAge,@joinMode,@categoryIds,@coverCategoryId,@regionCode)
                    RETURNING id
                ), members AS (
                    INSERT INTO web_group_member(group_id,user_id) SELECT id,@ownerId FROM created
                ), chat AS (
                    INSERT INTO conversation(conversation_type,group_id,title) SELECT 'group',id,@title FROM created RETURNING id
                )
                INSERT INTO conversation_member(conversation_id,user_id) SELECT id,@ownerId FROM chat
                """, new { id, ownerId, title, description, capacity = input.Capacity ?? MaximumGroupCapacity, input.MinAge, input.MaxAge,
                    joinMode = input.JoinMode ?? "open", categoryIds, input.CoverCategoryId, input.RegionCode }, ct);
            return ApiSupport.Ok(new { id });
        });

        api.MapGet("/web/groups/{id:guid}", async (Guid id, HttpContext context, Db db, CancellationToken ct) =>
        {
            var viewer = ApiSupport.GetOptionalUserId(context);
            var item = await db.QueryOneAsync("""
                SELECT g.id,g.owner_id,g.title,g.description,COALESCE(g.capacity,50) AS capacity,g.min_age,g.max_age,g.join_mode,
                    member_level(g.owner_id) AS owner_level,
                    (SELECT name_zh_cn FROM administrative_region WHERE code=g.region_code) AS region_name,
                    ARRAY(SELECT name_zh_cn::text FROM category WHERE id=ANY(g.category_ids) ORDER BY sort_order) AS categories,
                    COALESCE((SELECT code FROM category WHERE id=g.cover_category_id), 'other') AS cover_category_code,
                    (SELECT cover_image_url FROM category WHERE id=g.cover_category_id) AS category_cover_url,
                    CASE WHEN g.cover_storage_key IS NOT NULL THEN '/uploads/'||g.cover_storage_key END AS cover_url,
                    EXISTS(SELECT 1 FROM web_group_application WHERE group_id=g.id AND user_id=@viewer) AS pending,
                    (SELECT id FROM conversation WHERE group_id=g.id AND EXISTS (
                        SELECT 1 FROM conversation_member WHERE conversation_id=conversation.id AND user_id=@viewer AND left_at IS NULL)) AS conversation_id,
                    EXISTS(SELECT 1 FROM web_group_member WHERE group_id=g.id AND user_id=@viewer) AS joined,
                    (SELECT count(*) FROM web_group_member WHERE group_id=g.id) AS member_count
                FROM web_group g JOIN app_user owner ON owner.id=g.owner_id AND owner.status='active' AND owner.deleted_at IS NULL
                WHERE g.id=@id
                """, new { id, viewer }, ct) ?? throw Missing();
            var events = await db.QueryAsync($"""
                SELECT e.id,e.title,e.min_age,e.max_age,e.price_min,e.price_max,e.price_amount,
                       e.status,e.approved_count,e.capacity,
                    e.organizer_user_id, member_level(e.organizer_user_id) AS organizer_level,c.name_zh_cn AS category_name,
                    COALESCE(p.code,c.code) AS cover_category_code,c.code AS cover_subcategory_code,
                    (SELECT min(starts_at) FROM event_schedule s WHERE s.event_id=e.id AND s.status='scheduled') AS starts_at
                FROM web_group_event ge JOIN event e ON e.id=ge.event_id JOIN category c ON c.id=e.category_id
                LEFT JOIN category p ON p.id=c.parent_id
                WHERE ge.group_id=@id AND {PublicEvent} ORDER BY starts_at DESC NULLS LAST,e.id LIMIT 100
                """, new { id }, ct);
            var members = await db.QueryAsync("""
                SELECT m.user_id AS id,member_level(m.user_id) AS member_level,COALESCE(p.nickname,'搭木木用户') AS nickname
                FROM web_group_member m JOIN app_user u ON u.id=m.user_id AND u.status='active' AND u.deleted_at IS NULL
                LEFT JOIN user_profile p ON p.user_id=u.id WHERE m.group_id=@id ORDER BY nickname,u.id LIMIT CASE WHEN @owner THEN 500 ELSE 50 END
                """, new { id, owner = Equals(item["owner_id"], viewer) }, ct);
            var applications = Equals(item["owner_id"], viewer) ? await db.QueryAsync("""
                SELECT a.user_id AS id,COALESCE(p.nickname,'搭木木用户') AS nickname
                FROM web_group_application a JOIN app_user u ON u.id=a.user_id AND u.deleted_at IS NULL AND u.status='active'
                LEFT JOIN user_profile p ON p.user_id=a.user_id WHERE a.group_id=@id ORDER BY a.requested_at
                """, new { id }, ct) : [];
            context.Response.Headers.CacheControl = "private, no-store";
            return ApiSupport.Ok(new { item, events, members, applications });
        });

        api.MapPut("/web/groups/{id:guid}/membership", (
            Guid id, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            return db.InTransactionAsync(async tx =>
            {
                var group = await LockGroup(tx,id,ct);
                if (await IsGroupMember(tx,id,userId,ct)) return ApiSupport.Ok(new { joined = true });
                if ((string)group["join_mode"]! == "approval")
                {
                    await tx.ExecuteAsync("""
                        INSERT INTO web_group_application(group_id,user_id) VALUES(@id,@userId) ON CONFLICT DO NOTHING
                        """, new { id,userId },ct);
                    return ApiSupport.Ok(new { pending = true });
                }
                await AddGroupMember(tx,group,id,userId,ct);
                return ApiSupport.Ok(new { joined = true });
            }, ct);
        });

        api.MapDelete("/web/groups/{id:guid}/membership", (
            Guid id, HttpContext context, Db db, CancellationToken ct) =>
            RemoveGroupMember(id,ApiSupport.RequireUserId(context),null,db,ct));

        api.MapDelete("/web/groups/{id:guid}/members/{memberId:guid}", (
            Guid id, Guid memberId, HttpContext context, Db db, CancellationToken ct) =>
            RemoveGroupMember(id,memberId,ApiSupport.RequireUserId(context),db,ct));

        api.MapPost("/web/groups/{id:guid}/applications/{memberId:guid}", (
            Guid id, Guid memberId, GroupDecision decision, HttpContext context, Db db, CancellationToken ct) =>
        {
            var ownerId = ApiSupport.RequireUserId(context);
            return db.InTransactionAsync(async tx =>
            {
                var group = await LockGroup(tx,id,ct);
                RequireGroupOwner(group,ownerId);
                if (await tx.ExecuteAsync("DELETE FROM web_group_application WHERE group_id=@id AND user_id=@memberId",
                        new { id,memberId },ct) == 0)
                    throw new ApiException(404,"group_application_missing","加入申请已处理。");
                if (decision.Accept)
                {
                    if (await tx.ScalarAsync<int>("SELECT count(*) FROM app_user WHERE id=@memberId AND status='active' AND deleted_at IS NULL",new { memberId },ct)==0)
                        throw Missing();
                    await AddGroupMember(tx,group,id,memberId,ct);
                }
                return ApiSupport.Ok(decision);
            }, ct);
        });

        api.MapPost("/web/groups/{id:guid}/announcements", async (
            Guid id, GroupAnnouncement announcement, HttpContext context, Db db,
            RealtimeConnectionManager realtime, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var body = announcement.Body?.Trim();
            if (body is null or { Length: < 1 or > 500 })
                throw new ApiException(400,"group_announcement_invalid","请填写 1 至 500 字的公告。");
            var row = await db.QueryOneAsync("""
                INSERT INTO web_group_announcement(group_id,body)
                SELECT g.id,@body FROM web_group g JOIN app_user owner ON owner.id=g.owner_id
                WHERE g.id=@id AND g.owner_id=@userId AND owner.status='active' AND owner.deleted_at IS NULL
                RETURNING id,body,created_at
                """,new { id,userId,body },ct);
            if (row is null)
                throw new ApiException(403, "group_owner_required", "只有组主可以发布公告。");
            var recipients = await db.QueryAsync("""
                SELECT c.id AS conversation_id, m.user_id FROM conversation c
                JOIN conversation_member m ON m.conversation_id=c.id
                WHERE c.group_id=@id AND m.left_at IS NULL
                """, new { id }, ct);
            if (recipients.Count > 0)
                await realtime.PublishAsync(recipients.Select(member => (Guid)member["user_id"]!),
                    "conversation.changed", new { conversationId = recipients[0]["conversation_id"] }, ct);
            return ApiSupport.Ok(row);
        });

        api.MapPost("/web/groups/{id:guid}/cover", async (Guid id, HttpContext context, IFormFile cover,
            Db db, MediaStorage media, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            EventCoverImageValidator.Validate(cover);
            var group = await db.QueryOneAsync("""
                SELECT owner_id,cover_storage_key FROM web_group WHERE id=@id
                """, new { id }, ct) ?? throw Missing();
            RequireGroupOwner(group, userId);
            if (group["cover_storage_key"] is string existing)
                return ApiSupport.Ok(new { coverUrl = "/uploads/" + existing });

            var key = $"groups/{id:N}/{Guid.NewGuid():N}.jpg";
            var path = media.GetPath(key);
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            try
            {
                await using (var output = File.Create(path)) await cover.CopyToAsync(output, ct);
                var stored = await db.ScalarAsync<string>("""
                    UPDATE web_group SET cover_storage_key=COALESCE(cover_storage_key,@key)
                    WHERE id=@id AND owner_id=@userId
                    RETURNING cover_storage_key
                    """, new { id, userId, key }, ct) ?? throw Missing();
                if (stored != key) media.DeleteFile(key);
                return ApiSupport.Ok(new { coverUrl = "/uploads/" + stored });
            }
            catch
            {
                media.DeleteFile(key);
                throw;
            }
        }).DisableAntiforgery();

        api.MapPut("/web/groups/{id:guid}/events", async (Guid id, EventReference input,
            HttpContext context, Db db, CancellationToken ct) =>
        {
            var ownerId = ApiSupport.RequireUserId(context);
            if (!await db.ScalarAsync<bool>($"""
                SELECT EXISTS(SELECT 1 FROM web_group g,event e WHERE g.id=@id AND e.id=@eventId
                    AND g.owner_id=@ownerId AND e.organizer_user_id=@ownerId AND {PublicEvent})
                """, new { id, ownerId, input.EventId }, ct))
                throw new ApiException(403, "group_event_forbidden", "只能添加自己发起的公开活动");
            await db.ExecuteAsync("""
                INSERT INTO web_group_event(group_id,event_id) VALUES (@id,@eventId) ON CONFLICT DO NOTHING
                """, new { id, input.EventId }, ct);
            return ApiSupport.Ok(new { id });
        });

        api.MapGet("/web/follows/{targetId:guid}", async (Guid targetId, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            var following = await db.ScalarAsync<bool>(
                "SELECT EXISTS(SELECT 1 FROM web_follow WHERE user_id=@userId AND target_id=@targetId)",
                new { userId, targetId }, ct);
            return ApiSupport.Ok(new { following });
        });

        api.MapPut("/web/follows/{targetId:guid}", async (Guid targetId, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            if (userId == targetId) throw new ApiException(400, "cannot_follow_self", "无法关注自己");
            if (!await db.ScalarAsync<bool>("SELECT direct_contact_visible(@userId,@targetId)",
                new { userId, targetId }, ct)) throw Missing();
            await db.ExecuteAsync("INSERT INTO web_follow(user_id,target_id) VALUES (@userId,@targetId) ON CONFLICT DO NOTHING",
                new { userId, targetId }, ct);
            return ApiSupport.Ok(new { following = true });
        });

        api.MapDelete("/web/follows/{targetId:guid}", async (Guid targetId, HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            await db.ExecuteAsync("DELETE FROM web_follow WHERE user_id=@userId AND target_id=@targetId",
                new { userId, targetId }, ct);
            return ApiSupport.Ok(new { following = false });
        });

        api.MapGet("/web/following", async (HttpContext context, Db db, CancellationToken ct) =>
        {
            var userId = ApiSupport.RequireUserId(context);
            return ApiSupport.Ok(await db.QueryAsync($"""
                SELECT e.id,e.title,e.min_age,e.max_age,e.price_min,e.price_max,e.price_amount,
                       p.nickname AS organizer_name,c.name_zh_cn AS category_name,
                    COALESCE(parent.code,c.code) AS cover_category_code,c.code AS cover_subcategory_code,
                    (SELECT min(starts_at) FROM event_schedule s WHERE s.event_id=e.id AND s.status='scheduled') AS starts_at
                FROM event e JOIN category c ON c.id=e.category_id LEFT JOIN category parent ON parent.id=c.parent_id
                JOIN app_user organizer ON organizer.id=e.organizer_user_id AND organizer.status='active' AND organizer.deleted_at IS NULL
                LEFT JOIN user_profile p ON p.user_id=e.organizer_user_id
                WHERE {PublicEvent} AND e.status IN ('published','full')
                    AND NOT EXISTS (SELECT 1 FROM user_block b
                      WHERE (b.blocker_user_id=@userId AND b.blocked_user_id=e.organizer_user_id)
                         OR (b.blocked_user_id=@userId AND b.blocker_user_id=e.organizer_user_id))
                    AND (EXISTS(SELECT 1 FROM web_follow f WHERE f.user_id=@userId AND f.target_id=e.organizer_user_id)
                      OR EXISTS(SELECT 1 FROM web_group_event ge JOIN web_group_member m ON m.group_id=ge.group_id
                          JOIN web_group g ON g.id=ge.group_id JOIN app_user owner ON owner.id=g.owner_id
                          WHERE ge.event_id=e.id AND m.user_id=@userId AND owner.status='active' AND owner.deleted_at IS NULL))
                ORDER BY e.created_at DESC,e.id LIMIT 60
                """, new { userId }, ct));
        });

        api.MapGet("/web/map/{code}", async (string code, Db db, CancellationToken ct) =>
        {
            var item = await db.QueryOneAsync("""
                SELECT name_zh_cn AS name,
                  ST_XMin(boundary::geometry) AS west, ST_YMin(boundary::geometry) AS south,
                  ST_XMax(boundary::geometry) AS east, ST_YMax(boundary::geometry) AS north
                FROM administrative_region WHERE code=@code AND is_active AND boundary IS NOT NULL
                """, new { code }, ct) ?? throw Missing();
            return ApiSupport.Ok(item);
        });
        return api;
    }

    private static (string Title, string Description) Validate(string? title, string? description)
    {
        title = title?.Trim();
        description = description?.Trim();
        if (title is null or { Length: < 2 or > 100 } || description is null or { Length: < 2 or > 1000 })
            throw new ApiException(400, "web_content_invalid", "请填写标题和介绍");
        return (title, description);
    }

    private static async Task<Dictionary<string,object?>> LockGroup(Db db, Guid id, CancellationToken ct) =>
        await db.QueryOneAsync("""
            UPDATE web_group SET title=title WHERE id=@id AND EXISTS (
                SELECT 1 FROM app_user WHERE id=web_group.owner_id AND status='active' AND deleted_at IS NULL)
            RETURNING owner_id,capacity,join_mode
            """,new { id },ct) ?? throw Missing();

    private static void RequireGroupOwner(Dictionary<string,object?> group, Guid userId)
    {
        if (!Equals(group["owner_id"],userId))
            throw new ApiException(403,"group_owner_required","只有组主可以管理小组。");
    }

    private static async Task<bool> IsGroupMember(Db db, Guid id, Guid userId, CancellationToken ct) =>
        await db.ScalarAsync<bool>("SELECT EXISTS (SELECT 1 FROM web_group_member WHERE group_id=@id AND user_id=@userId)",
            new { id,userId },ct);

    private static async Task AddGroupMember(Db db, Dictionary<string,object?> group, Guid id, Guid userId, CancellationToken ct)
    {
        var capacity = group["capacity"] as int? ?? MaximumGroupCapacity;
        if (await db.ScalarAsync<int>(
                "SELECT count(*) FROM web_group_member WHERE group_id=@id",new { id },ct) >= capacity)
            throw new ApiException(409,"group_full","小组人数已满。");
        await db.ExecuteAsync("""
            INSERT INTO web_group_member(group_id,user_id) VALUES(@id,@userId) ON CONFLICT DO NOTHING;
            INSERT INTO conversation_member(conversation_id,user_id)
            SELECT id,@userId FROM conversation WHERE group_id=@id
            ON CONFLICT(conversation_id,user_id) DO UPDATE SET left_at=NULL,hidden_at=NULL,joined_at=now()
            """,new { id,userId },ct);
    }

    private static Task<IResult> RemoveGroupMember(Guid id, Guid userId, Guid? ownerId, Db db, CancellationToken ct) =>
        db.InTransactionAsync<IResult>(async tx =>
        {
            var group = await LockGroup(tx,id,ct);
            if (ownerId.HasValue) RequireGroupOwner(group,ownerId.Value);
            if (Equals(group["owner_id"],userId))
                throw new ApiException(409,"group_owner_cannot_leave","组主不能退出自己的小组。");
            await tx.ExecuteAsync("""
                DELETE FROM web_group_application WHERE group_id=@id AND user_id=@userId;
                DELETE FROM web_group_member WHERE group_id=@id AND user_id=@userId;
                UPDATE conversation_member SET left_at=now() WHERE user_id=@userId AND left_at IS NULL
                  AND conversation_id IN (SELECT id FROM conversation WHERE group_id=@id)
                """,new { id,userId },ct);
            return ApiSupport.Ok(new { left = true });
        },ct);

    private static ApiException Missing() => new(404, "web_content_not_found", "内容不存在或不可用");

    public sealed record IntentInput(string? Title, string? Description, string? RegionCode);
    public sealed record IntentVote(string? Slot);
    public sealed record GroupInput(string? Title, string? Description, int? Capacity = null,
        short? MinAge = null, short? MaxAge = null, string? JoinMode = null, Guid[]? CategoryIds = null,
        Guid? CoverCategoryId = null, string? RegionCode = null);
    public sealed record GroupDecision(bool Accept);
    public sealed record GroupAnnouncement(string? Body);
    public sealed record EventReference(Guid EventId);
}
