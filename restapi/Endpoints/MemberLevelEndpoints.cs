using Muda.Api.Infrastructure;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Muda.Api.Endpoints;

public static class MemberLevelEndpoints
{
    private const string Catalog = """
        SELECT d.level,d.name_zh_cn,d.name_en_us,d.name_ko_kr,d.badge_key,a.image_url AS badge_url,
               d.open_limit,d.monthly_limit,d.can_create_series,d.can_create_groups,d.recurring_limit
        FROM member_level_definition d
        LEFT JOIN emoji_asset a ON a.key=d.badge_key AND a.is_active
        WHERE d.archived_at IS NULL ORDER BY d.level
        """;

    public static void MapMemberLevelEndpoints(this RouteGroupBuilder api)
    {
        api.MapGet("/member-levels", async (Db db, CancellationToken ct) =>
            ApiSupport.Ok(await db.QueryAsync(Catalog, cancellationToken: ct)));

        var admin = api.MapGroup("/admin/member-levels").RequireAdmin();
        admin.MapGet("", async (Db db, CancellationToken ct) =>
            ApiSupport.Ok(await db.QueryAsync("""
                SELECT d.*,a.image_url AS badge_url,
                    (SELECT count(*) FROM member_level_grant g JOIN app_user u ON u.id=g.user_id
                     WHERE g.level=d.level AND u.deleted_at IS NULL) AS grant_count
                FROM member_level_definition d
                LEFT JOIN emoji_asset a ON a.key=d.badge_key AND a.is_active
                ORDER BY d.level
                """, cancellationToken: ct)));

        admin.MapPost("", (MemberLevelInput input, HttpContext context, Db db, CancellationToken ct) =>
            WriteDefinitionAsync(null, input, context, db, ct));
        admin.MapPut("/{level:int}", (int level, MemberLevelInput input, HttpContext context, Db db, CancellationToken ct) =>
            WriteDefinitionAsync(level, input, context, db, ct));

        admin.MapDelete("/{level:int}", (int level, HttpContext context, Db db, CancellationToken ct) =>
            db.InTransactionAsync<IResult>(async tx =>
            {
                var existing = await LockLevelAsync(tx, level, ct);
                if (level <= 4)
                    throw new ApiException(409, "system_level", "内置自动等级可编辑，不能归档。");
                if (existing["archived_at"] is not null) return Results.NoContent();
                if (await tx.ScalarAsync<bool>("""
                    SELECT EXISTS(SELECT 1 FROM member_level_grant g JOIN app_user u ON u.id=g.user_id
                                  WHERE g.level=@level AND u.deleted_at IS NULL)
                    """, new { level }, ct))
                    throw new ApiException(409, "member_level_in_use", "请先撤回该等级的用户授予，再归档。");
                await tx.ExecuteAsync("UPDATE member_level_definition SET archived_at=now() WHERE level=@level", new { level }, ct);
                await AuditAsync(tx, context, "admin.member_level.archived", null, new { level }, ct);
                return Results.NoContent();
            }, ct));

        admin.MapPut("/users/{userId:guid}", (Guid userId, MemberLevelGrantInput input,
            HttpContext context, Db db, CancellationToken ct) =>
        {
            var reason = input.Reason?.Trim();
            if (string.IsNullOrEmpty(reason) || reason.Length > 300)
                throw new ApiException(400, "member_level_reason_required", "请输入不超过 300 字的操作原因。");

            return db.InTransactionAsync<IResult>(async tx =>
            {
                await tx.ExecuteAsync("SELECT lock_event_user(@userId)", new { userId }, ct);
                var user = await tx.QueryOneAsync("""
                    SELECT u.status, d.level AS granted_level, member_level(u.id) AS effective_level
                    FROM app_user u LEFT JOIN member_level_grant d ON d.user_id=u.id
                    WHERE u.id=@userId AND u.deleted_at IS NULL FOR UPDATE OF u
                    """, new { userId }, ct)
                    ?? throw new ApiException(404, "user_not_found", "用户不存在。");
                var existing = (int?)user["granted_level"];
                if (existing == input.Level) return Results.NoContent();

                if (input.Level is { } level)
                {
                    if ((string)user["status"]! != "active" || level <= (int)user["effective_level"]!)
                        throw new ApiException(409, "member_level_upgrade_invalid", "只能为正常账号授予高于当前的等级。");
                    var definition = await LockLevelAsync(tx, level, ct);
                    if (definition["archived_at"] is not null)
                        throw new ApiException(409, "member_level_archived", "该等级已归档。");
                    await tx.ExecuteAsync("""
                        INSERT INTO member_level_grant (user_id,level,granted_by)
                        VALUES (@userId,@level,@actor)
                        ON CONFLICT (user_id) DO UPDATE
                        SET level=EXCLUDED.level,granted_by=EXCLUDED.granted_by,granted_at=now()
                        """, new { userId, level, actor = ApiSupport.AdminAccountId(context) }, ct);
                }
                else
                {
                    await tx.ExecuteAsync("DELETE FROM member_level_grant WHERE user_id=@userId", new { userId }, ct);
                }

                var effective = await tx.ScalarAsync<int>("SELECT member_level(@userId)", new { userId }, ct);
                await AuditAsync(tx, context, input.Level.HasValue ? "admin.member_level.granted" : "admin.member_level.revoked",
                    userId, new { reason, previousGrant = existing, grant = input.Level, effective }, ct);
                return Results.NoContent();
            }, ct);
        });
    }

    private static Task<IResult> WriteDefinitionAsync(int? level, MemberLevelInput input,
        HttpContext context, Db db, CancellationToken ct)
    {
        static bool ValidName(string? name) =>
            name?.Trim() is { Length: >= 1 and <= 40 } trimmed && !trimmed.Any(char.IsControl);

        if (!ValidName(input.NameZhCn) || !ValidName(input.NameEnUs) || !ValidName(input.NameKoKr)
            || input.OpenLimit is < 0 or > 1000 || input.MonthlyLimit is < 0 or > 1000
            || input.RecurringLimit is not (0 or >= 2 and <= 12))
            throw new ApiException(400, "member_level_invalid", "请填写有效的中英韩名称、发布配额和定期活动场数。");

        return db.InTransactionAsync<IResult>(async tx =>
        {
            var old = level.HasValue ? await LockLevelAsync(tx, level.Value, ct) : null;
            if (old?["archived_at"] is not null)
                throw new ApiException(409, "member_level_archived", "该等级已归档。");

            var icon = string.IsNullOrWhiteSpace(input.BadgeKey) ? null : input.BadgeKey.Trim();
            if (icon is not null && !await tx.ScalarAsync<bool>(
                "SELECT EXISTS(SELECT 1 FROM emoji_asset WHERE key=@icon AND is_active)",
                new { icon }, ct) && (string?)old?["badge_key"] != icon)
                throw new ApiException(400, "member_badge_invalid", "请选择已启用的图标素材。");

            var values = new
            {
                level, icon, zh = input.NameZhCn!.Trim(), en = input.NameEnUs!.Trim(), ko = input.NameKoKr!.Trim(),
                input.OpenLimit, input.MonthlyLimit, input.CanCreateSeries, input.CanCreateGroups, input.RecurringLimit
            };

            var result = await tx.QueryOneAsync(level.HasValue ? """
                UPDATE member_level_definition SET name_zh_cn=@zh,name_en_us=@en,name_ko_kr=@ko,badge_key=@icon,
                    open_limit=@openLimit,monthly_limit=@monthlyLimit,can_create_series=@canCreateSeries,
                    can_create_groups=@canCreateGroups,recurring_limit=@recurringLimit WHERE level=@level RETURNING *
                """ : """
                INSERT INTO member_level_definition
                    (name_zh_cn,name_en_us,name_ko_kr,badge_key,open_limit,monthly_limit,can_create_series,can_create_groups,recurring_limit)
                VALUES (@zh,@en,@ko,@icon,@openLimit,@monthlyLimit,@canCreateSeries,@canCreateGroups,@recurringLimit)
                RETURNING *
                """, values, ct);

            await AuditAsync(tx, context, level.HasValue ? "admin.member_level.updated" : "admin.member_level.created",
                null, new { before = old, after = result }, ct);
            return ApiSupport.Ok(result);
        }, ct);
    }

    private static async Task<Dictionary<string, object?>> LockLevelAsync(Db db, int level, CancellationToken ct) =>
        await db.QueryOneAsync("SELECT * FROM member_level_definition WHERE level=@level FOR UPDATE", new { level }, ct)
            ?? throw new ApiException(404, "member_level_not_found", "会员等级不存在。");

    private static Task<int> AuditAsync(Db db, HttpContext context, string action, Guid? userId, object changes, CancellationToken ct) =>
        db.ExecuteAsync("""
            INSERT INTO audit_log (admin_account_id,actor_role,action,target_type,target_id,trace_id,metadata)
            VALUES (@actor,'admin',@action,@target,@userId,@traceId,@metadata::jsonb)
            """, new
        {
            actor = ApiSupport.AdminAccountId(context), action, target = userId.HasValue ? "user" : "member_level",
            userId, traceId = context.TraceIdentifier, metadata = JsonSerializer.Serialize(changes)
        }, ct);

    public sealed record MemberLevelInput(
        string? NameZhCn, string? NameEnUs, string? NameKoKr, string? BadgeKey,
        [property: JsonRequired] int OpenLimit, [property: JsonRequired] int MonthlyLimit,
        [property: JsonRequired] bool CanCreateSeries, [property: JsonRequired] bool CanCreateGroups,
        [property: JsonRequired] int RecurringLimit);

    public sealed record MemberLevelGrantInput([property: JsonRequired] int? Level, string? Reason);
}
