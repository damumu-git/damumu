using Muda.Api.Infrastructure;

namespace Muda.Api.Endpoints;

public static class MyActivityFilterEndpoints
{
    private const string Columns = "id,state,scope,name_zh,name_ko,name_en,sort_order,is_enabled";

    public static void MapMyActivityFilterEndpoints(this RouteGroupBuilder api)
    {
        api.MapGet("/app/my-activity-filters", async (HttpContext context, Db db, CancellationToken ct) =>
        {
            context.Response.Headers.CacheControl = "no-store";
            return ApiSupport.Ok(await db.QueryAsync($"SELECT {Columns} FROM my_activity_filter WHERE is_enabled ORDER BY sort_order,id", cancellationToken: ct));
        });

        var admin = api.MapGroup("/admin/my-activity-filters").RequireAdmin();
        admin.MapGet("", async (Db db, CancellationToken ct) => ApiSupport.Ok(await db.QueryAsync(
            $"SELECT {Columns} FROM my_activity_filter ORDER BY sort_order,id", cancellationToken: ct)));
        admin.MapPost("", (FilterInput input, Db db, CancellationToken ct) => Save(null, input, db, ct));
        admin.MapPut("/{id:guid}", (Guid id, FilterInput input, Db db, CancellationToken ct) => Save(id, input, db, ct));
    }

    private static async Task<IResult> Save(Guid? id, FilterInput input, Db db, CancellationToken ct)
    {
        if (input.State is not ("upcoming" or "feedback" or "history" or "ended" or "cancelled" or "recurring") ||
            input.Scope is not ("both" or "joined" or "hosted") || input.State == "feedback" && input.Scope != "joined" ||
            input.SortOrder is < 0 or > 9999 || !ValidName(input.NameZh) || !ValidName(input.NameKo) || !ValidName(input.NameEn))
            throw new ApiException(400, "activity_filter_invalid", "请填写有效的筛选条件、显示范围、中韩英文案与排序。待评价仅用于我报名的。");
        var values = new { id, input.State, input.Scope, NameZh = input.NameZh!.Trim(), NameKo = input.NameKo!.Trim(),
            NameEn = input.NameEn!.Trim(), input.SortOrder, input.IsEnabled };
        var row = await db.QueryOneAsync(id.HasValue ? $"""
            UPDATE my_activity_filter SET state=@state,scope=@scope,name_zh=@nameZh,name_ko=@nameKo,name_en=@nameEn,
                sort_order=@sortOrder,is_enabled=@isEnabled WHERE id=@id RETURNING {Columns}
            """ : $"""
            INSERT INTO my_activity_filter(state,scope,name_zh,name_ko,name_en,sort_order,is_enabled)
            VALUES (@state,@scope,@nameZh,@nameKo,@nameEn,@sortOrder,@isEnabled) RETURNING {Columns}
            """, values, ct) ?? throw new ApiException(404, "activity_filter_not_found", "筛选标签不存在。");
        return ApiSupport.Ok(row);
    }

    private static bool ValidName(string? name) => name?.Trim() is { Length: >= 1 and <= 32 } value && !value.Any(char.IsControl);

    public sealed record FilterInput(string? State, string? Scope, string? NameZh, string? NameKo, string? NameEn, int SortOrder, bool IsEnabled);
}
