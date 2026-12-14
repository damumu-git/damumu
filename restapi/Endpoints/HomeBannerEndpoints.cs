using System.Text.Json;
using System.Text.RegularExpressions;
using Muda.Api.Infrastructure;
using SkiaSharp;

namespace Muda.Api.Endpoints;

public static class HomeBannerEndpoints
{
    internal const string Published = "is_enabled AND (starts_at IS NULL OR starts_at <= now()) AND (ends_at IS NULL OR ends_at > now())";
    private const string DisplayOrder = "sort_order, created_at, id";
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private static readonly Regex Target = new(@"^/(?:explore|guides(?:/[a-z0-9-]{1,100})?|series(?:/[a-z0-9-]{1,100})?|activities/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\z", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    public static void MapHomeBannerEndpoints(this RouteGroupBuilder api)
    {
        api.MapGet("/home-banners", async (string surface, HttpContext context, Db db, CancellationToken ct) =>
        {
            if (surface is not ("app" or "web")) throw Invalid("请选择 App 或网站投放端。");
            context.Response.Headers.CacheControl = "no-store";
            return ApiSupport.Ok(WithCopy(await db.QueryAsync($"""
                SELECT id,copy::text AS copy,target_path,image_url,theme
                FROM home_banner WHERE {Published} AND surface IN ('both', @surface)
                ORDER BY {DisplayOrder} LIMIT 5
                """, new { surface }, ct)));
        });

        var admin = api.MapGroup("/admin/home-banners").RequireAdmin();
        admin.MapGet("", async (Db db, CancellationToken ct) => ApiSupport.Ok(WithCopy(await db.QueryAsync($"""
            SELECT id,copy::text AS copy,target_path,surface,theme,sort_order,is_enabled,starts_at,ends_at
            FROM home_banner ORDER BY {DisplayOrder}
            """, cancellationToken: ct))));
        admin.MapGet("/{id:guid}/image", async (Guid id, Db db, MediaStorage media, CancellationToken ct) =>
        {
            var url = await db.ScalarAsync<string>("SELECT image_url FROM home_banner WHERE id=@id", new { id }, ct);
            if (url is null) return Results.NotFound();
            var path = media.GetPath(url[9..]);
            return File.Exists(path) ? Results.File(path, "image/webp") : Results.NotFound();
        });
        admin.MapPost("", (HttpContext context, Db db, MediaStorage media, ILoggerFactory logs, CancellationToken ct) =>
            SaveAsync(null, context, db, media, logs, ct));
        admin.MapPut("/{id:guid}", (Guid id, HttpContext context, Db db, MediaStorage media, ILoggerFactory logs, CancellationToken ct) =>
            SaveAsync(id, context, db, media, logs, ct));
    }

    private static IEnumerable<Dictionary<string, object?>> WithCopy(IEnumerable<Dictionary<string, object?>> rows)
    {
        foreach (var row in rows)
        {
            row["copy"] = JsonSerializer.Deserialize<JsonElement>((string)row["copy"]!);
            yield return row;
        }
    }

    private static async Task<IResult> SaveAsync(Guid? existingId, HttpContext context, Db db, MediaStorage media,
        ILoggerFactory logs, CancellationToken ct)
    {
        if (!context.Request.HasFormContentType) throw Invalid("请使用 Banner 编辑表单。");
        var form = await context.Request.ReadFormAsync(ct);
        var input = ReadInput(form["banner"]);
        var id = existingId ?? Guid.NewGuid();
        var file = form.Files.GetFile("image");
        if (file is null && existingId is null) throw Invalid("请上传封面图片。");
        var imageUrl = file is null ? null : $"/uploads/home-banners/{Guid.NewGuid():N}.webp";
        string? previous = null;
        try
        {
            if (file is not null) await SaveImageAsync(file, media.GetPath(imageUrl![9..]), ct);
            await db.InTransactionAsync(async tx =>
            {
                if (existingId.HasValue)
                    previous = await tx.ScalarAsync<string>("SELECT image_url FROM home_banner WHERE id=@id FOR UPDATE", new { id }, ct)
                        ?? throw new ApiException(404, "banner_not_found", "Banner 不存在。");
                await tx.ExecuteAsync("""
                    INSERT INTO home_banner(id,copy,target_path,image_url,surface,theme,sort_order,is_enabled,starts_at,ends_at)
                    VALUES (@id,@copy::jsonb,@targetPath,@imageUrl,@surface,@theme,@sortOrder,@enabled,@startsAt,@endsAt)
                    ON CONFLICT (id) DO UPDATE SET copy=EXCLUDED.copy,target_path=EXCLUDED.target_path,image_url=EXCLUDED.image_url,
                        surface=EXCLUDED.surface,theme=EXCLUDED.theme,sort_order=EXCLUDED.sort_order,is_enabled=EXCLUDED.is_enabled,
                        starts_at=EXCLUDED.starts_at,ends_at=EXCLUDED.ends_at,updated_at=now()
                    """, new
                {
                    id, copy = JsonSerializer.Serialize(input.Copy, JsonOptions), input.TargetPath, imageUrl = imageUrl ?? previous,
                    input.Surface, input.Theme, input.SortOrder, input.Enabled,
                    startsAt = input.StartsAt?.UtcDateTime, endsAt = input.EndsAt?.UtcDateTime
                }, ct);
                return await tx.ExecuteAsync("""
                    INSERT INTO audit_log(admin_account_id,actor_role,action,target_type,target_id,trace_id,metadata)
                    VALUES (@actor,'admin',@action,'home_banner',@id,@trace,jsonb_build_object('enabled',@enabled,'surface',@surface))
                    """, new
                {
                    id, actor = ApiSupport.AdminAccountId(context), action = existingId.HasValue ? "admin.banner.updated" : "admin.banner.created",
                    trace = context.TraceIdentifier, input.Enabled, input.Surface
                }, ct);
            }, ct);
        }
        catch
        {
            RemoveImage(media, logs, imageUrl);
            throw;
        }
        if (imageUrl is not null) RemoveImage(media, logs, previous);
        return ApiSupport.Ok(new { id });
    }

    private static BannerInput ReadInput(string? json)
    {
        BannerInput? input;
        try { input = json is null ? null : JsonSerializer.Deserialize<BannerInput>(json, JsonOptions); }
        catch (JsonException) { throw Invalid("Banner 表单格式不正确。"); }
        if (input is null || input.Copy is null || input.Surface is not ("both" or "app" or "web") ||
            input.Theme is not ("ocean" or "violet" or "forest") || input.SortOrder is < 0 or > 9999 || input.StartsAt >= input.EndsAt)
            throw Invalid("请检查投放端、主题、排序与上线时段。");

        var target = input.TargetPath?.Trim();
        if (target?.Length == 0) target = null;
        if (target is not null && !Target.IsMatch(target)) throw Invalid("请输入发现页、活动、周末指南或活动系列的站内路径。");
        var copy = new Dictionary<string, BannerCopy>();
        foreach (var (locale, value) in input.Copy)
        {
            if (locale is not ("zh" or "en" or "ko") || value is null) throw Invalid("不支持的文案语言。");
            var title = value.Title?.Trim() ?? "";
            var description = value.Description?.Trim() ?? "";
            var action = value.Action?.Trim() ?? "";
            if (title.Length == 0 && description.Length == 0 && action.Length == 0) continue;
            if (title.Length is < 1 or > 55 || description.Length > 100 || action.Length > 20 ||
                title.Any(char.IsControl) || description.Any(char.IsControl) || action.Any(char.IsControl) ||
                (target is not null && action.Length == 0)) throw Invalid("请检查标题、简介和按钮文案。设置链接时，已填写语言须有按钮文字。");
            copy.Add(locale, new(title, description, target is null ? "" : action));
        }
        if (!copy.ContainsKey("zh")) throw Invalid("请填写中文标题，作为缺少译文时的默认文案。");
        return input with { Copy = copy, TargetPath = target };
    }

    private static async Task SaveImageAsync(IFormFile file, string path, CancellationToken ct)
    {
        if (file.Length is < 1 or > 2 * 1024 * 1024) throw Invalid("图片大小不得超过 2 MB。");
        await using var source = file.OpenReadStream();
        using var codec = SKCodec.Create(source);
        if (codec is null || codec.FrameCount > 1 || codec.Info.Width is < 480 or > 4096 || codec.Info.Height is < 240 or > 4096 ||
            (codec.EncodedFormat, file.ContentType) is not ((SKEncodedImageFormat.Jpeg, "image/jpeg") or
                (SKEncodedImageFormat.Png, "image/png") or (SKEncodedImageFormat.Webp, "image/webp")))
            throw Invalid("请上传静态 JPEG、PNG 或 WebP，宽至少 480 像素、高至少 240 像素，两边均不超过 4096 像素。");
        using var bitmap = SKBitmap.Decode(codec);
        if (bitmap is null) throw Invalid("无法解码此图片。");
        // Match the operator preview: center-crop artwork to 2:1, with text drawn by clients.
        var width = Math.Min(bitmap.Width, bitmap.Height * 2);
        var height = width / 2;
        width = height * 2;
        var left = (bitmap.Width - width) / 2;
        var top = (bitmap.Height - height) / 2;
        var outputWidth = Math.Min(width, 1440);
        using var output = new SKBitmap(outputWidth, outputWidth / 2);
        using var canvas = new SKCanvas(output);
        canvas.Clear(new SKColor(21, 34, 56));
        using var sourceImage = SKImage.FromBitmap(bitmap);
        canvas.DrawImage(sourceImage, new SKRect(left, top, left + width, top + height),
            new SKRect(0, 0, output.Width, output.Height), new SKSamplingOptions(SKFilterMode.Linear, SKMipmapMode.Linear));
        using var image = SKImage.FromBitmap(output);
        using var webp = image.Encode(SKEncodedImageFormat.Webp, 82) ?? throw Invalid("图片压缩失败。");
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        await File.WriteAllBytesAsync(path, webp.ToArray(), ct);
    }

    private static void RemoveImage(MediaStorage media, ILoggerFactory logs, string? url)
    {
        if (url is null) return;
        try { media.DeleteFile(url[9..]); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        { logs.CreateLogger("HomeBanner").LogWarning(error, "Could not clean up replaced banner artwork."); }
    }

    private static ApiException Invalid(string message) => new(400, "invalid_home_banner", message);

    private sealed record BannerCopy(string? Title, string? Description, string? Action);
    private sealed record BannerInput(Dictionary<string, BannerCopy>? Copy, string? TargetPath,
        string Surface, string Theme, int SortOrder, bool Enabled, DateTimeOffset? StartsAt, DateTimeOffset? EndsAt);
}
