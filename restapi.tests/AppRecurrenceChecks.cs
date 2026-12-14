using Muda.Api.Endpoints;
using Muda.Api.Infrastructure;

internal static class AppRecurrenceChecks
{
    public static void Validate()
    {
        var first = new DateTime(2031, 1, 30, 17, 0, 0, DateTimeKind.Utc); // January 31 in Seoul.
        var now = first.AddDays(-1);
        var input = new CreateEventRequest(Guid.Empty, "Fixture", "Fixture", "KR-11", "KR-11440",
            first, first.AddHours(2), 2, 6, "manual", "public", null, null, 0, 0, "KRW",
            false, null, null, null, null, null, null, null);
        DateTime[] Plan(string frequency, short total) => RecurringEventEndpoints.BuildAppSchedule(
            input with { RepeatFrequency = frequency, RepeatCount = total }, now);
        Check(Plan("daily", 9)[^1] == first.AddDays(8), "Daily limit must support 8 repeats after first");
        Check(Plan("weekly", 4)[^1] == first.AddDays(21), "Weekly cadence");
        Check(Plan("biweekly", 4)[^1] == first.AddDays(42), "Biweekly cadence");
        // Jan 31 to Mar 31 at the same time is the limit, leaving no room for a session on Mar 31.
        Expect("recurrence_range_invalid", () => Plan("monthly", 2));
        var day20 = first.AddDays(-11);
        var monthly = RecurringEventEndpoints.BuildAppSchedule(input with { StartsAt = day20, EndsAt = day20.AddHours(2),
            RepeatFrequency = "monthly", RepeatCount = 2 }, day20.AddDays(-1));
        Check(monthly[1].AddHours(9).Day == 20 && monthly[1].AddHours(9).Month == 2, "Monthly cadence follows the Korean calendar");
        Expect("recurrence_invalid", () => Plan("daily", 10));
        Expect("recurrence_range_invalid", () => Plan("biweekly", 6));
        Expect("recurrence_schedule_overlap", () => RecurringEventEndpoints.BuildAppSchedule(
            input with { RepeatFrequency = "daily", RepeatCount = 2, EndsAt = first.AddHours(25) }, now));
        var custom = input with { RepeatFrequency = "custom", RepeatDates = [new(2031, 2, 5), new(2031, 2, 2), new(2031, 2, 4), new(2031, 2, 3)] };
        var dates = RecurringEventEndpoints.BuildAppSchedule(custom, now);
        Check(dates.Length == 5 && dates[1] == first.AddDays(2) && dates[^1] == first.AddDays(5), "Custom dates must sort and retain Seoul start time");
        Expect("recurrence_dates_invalid", () => RecurringEventEndpoints.BuildAppSchedule(
            custom with { RepeatDates = [..custom.RepeatDates!, new(2031, 2, 6)] }, now));
        Expect("recurrence_dates_invalid", () => RecurringEventEndpoints.BuildAppSchedule(
            custom with { RepeatDates = [new(2031, 2, 5), new(2031, 2, 5)] }, now));
        Expect("recurrence_range_invalid", () => RecurringEventEndpoints.BuildAppSchedule(
            custom with { RepeatDates = [new(2031, 4, 1)] }, now));
        Check(RecurringEventEndpoints.PlanOccurrence(new() { ["occurrence_starts_at"] = dates }, 2) == dates[2], "Stored schedule must preserve indices");
        Check(RecurringEventEndpoints.PlanOccurrence(new() { ["occurrence_starts_at"] = null, ["frequency"] = "weekly",
            ["first_starts_at"] = first }, 1) == first.AddDays(7), "Existing plans retain legacy cadence");
        Console.WriteLine("PASS: app recurrence limits, Seoul cadence, stored dates, overlap, and legacy fallback");
    }

    private static void Check(bool condition, string message) { if (!condition) throw new Exception(message); }

    private static void Expect(string code, Func<DateTime[]> operation)
    {
        try { operation(); }
        catch (ApiException error) when (error.Code == code) { return; }
        throw new Exception("Expected " + code);
    }
}
