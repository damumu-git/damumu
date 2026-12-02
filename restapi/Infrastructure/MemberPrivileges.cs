namespace Muda.Api.Infrastructure;

public static class MemberPrivileges
{
    public static async Task RequireSeriesCreatorAsync(Db db, Guid userId, CancellationToken ct)
    {
        if (!await db.ScalarAsync<bool>(
            "SELECT can_create_series FROM member_level_definition WHERE level=member_level(@userId)",
            new { userId }, ct))
            throw new ApiException(403, "member_level_required", "当前会员等级无法创建活动系列。");
    }

    public static async Task RequireGroupCreatorAsync(Db db, Guid userId, CancellationToken ct)
    {
        if (!await db.ScalarAsync<bool>(
            "SELECT can_create_groups FROM member_level_definition WHERE level=member_level(@userId)",
            new { userId }, ct))
            throw new ApiException(403, "member_level_required", "当前会员等级无法创建活动小组。");
    }

    public static Task<int> RecurringLimitAsync(Db db, Guid userId, CancellationToken ct) =>
        db.ScalarAsync<int>("SELECT recurring_limit FROM member_level_definition WHERE level=member_level(@userId)",
            new { userId }, ct);

    public static async Task CheckPublicationAsync(Db db, Guid userId, bool recurring, CancellationToken ct)
    {
        var limits = await db.QueryOneAsync("""
            SELECT open_limit,monthly_limit,recurring_limit
            FROM member_level_definition WHERE level=member_level(@userId)
            """, new { userId }, ct) ?? throw new InvalidOperationException("Effective member level is missing.");
        if (recurring && (int)limits["recurring_limit"]! == 0)
            throw new ApiException(403, "member_level_required", "当前会员等级无法发布定期活动。");
        var openLimit = (int)limits["open_limit"]!;
        var monthlyLimit = (int)limits["monthly_limit"]!;
        var counts = await db.QueryOneAsync("""
            SELECT count(*) FILTER (
                WHERE e.deleted_at IS NULL AND e.status IN ('published','full') AND EXISTS (
                    SELECT 1 FROM event_schedule s WHERE s.event_id=e.id AND s.status='scheduled' AND s.ends_at>now()
                )) AS open_count,
                count(*) FILTER (WHERE e.published_at > now()-interval '30 days') AS recent_count
            FROM event e WHERE e.organizer_user_id=@userId
            """, new { userId }, ct);
        if ((long)counts!["open_count"]! >= openLimit)
            throw new ApiException(409, "active_activity_limit", $"你的等级最多可同时开放 {openLimit} 场活动。");
        if ((long)counts["recent_count"]! >= monthlyLimit)
            throw new ApiException(409, "publication_limit", $"你的等级每 30 天最多可发布 {monthlyLimit} 场活动。");
    }
}
