using System.Text.Json;

namespace Farm;

record LimitReading(DateTimeOffset RecordedAt, double Percent, DateTimeOffset? ResetsAt);
record TokenReading(DateTimeOffset Time, long Tokens);

sealed class UsageSnapshot
{
    public Dictionary<DateOnly, long> Days { get; } = new();
    public Dictionary<int, LimitReading> Limits { get; } = new();
    public bool HasSource { get; set; }
    public DateTimeOffset? Latest { get; set; }
}

sealed class UsageReader
{
    private record CachedFile(long Length, DateTime Modified, List<TokenReading> Tokens, Dictionary<int, LimitReading> Limits);
    private readonly Dictionary<string, CachedFile> cache = new();

    public UsageSnapshot Read()
    {
        var result = new UsageSnapshot();
        var root = Environment.GetEnvironmentVariable("CODEX_HOME");
        if (string.IsNullOrEmpty(root))
            root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".codex");

        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var folder in new[] { "sessions", "archived_sessions" })
        {
            var directory = Path.Combine(root, folder);
            if (!Directory.Exists(directory)) continue;
            result.HasSource = true;
            try
            {
                foreach (var path in Directory.EnumerateFiles(directory, "*.jsonl", SearchOption.AllDirectories))
                {
                    var name = Path.GetFileName(path);
                    if (!seen.Add(name)) continue;
                    try
                    {
                        var info = new FileInfo(path);
                        if (!cache.TryGetValue(name, out var file) || file.Length != info.Length || file.Modified != info.LastWriteTimeUtc)
                        {
                            file = ReadFile(path, info);
                            cache[name] = file;
                        }
                        foreach (var token in file.Tokens)
                        {
                            var day = DateOnly.FromDateTime(token.Time.LocalDateTime);
                            result.Days[day] = result.Days.GetValueOrDefault(day) + token.Tokens;
                            if (result.Latest is null || token.Time > result.Latest) result.Latest = token.Time;
                        }
                        foreach (var (period, reading) in file.Limits)
                            if (!result.Limits.TryGetValue(period, out var old) || reading.RecordedAt > old.RecordedAt)
                                result.Limits[period] = reading;
                    }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
        return result;
    }

    private static bool Property(JsonElement element, string name, out JsonElement value)
    {
        value = default;
        return element.ValueKind == JsonValueKind.Object && element.TryGetProperty(name, out value);
    }

    private static CachedFile ReadFile(string path, FileInfo info)
    {
        var tokens = new List<TokenReading>();
        var limits = new Dictionary<int, LimitReading>();
        long previous = 0;
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        using var reader = new StreamReader(stream);
        while (reader.ReadLine() is { } line)
        {
            if (!line.Contains("\"token_count\"", StringComparison.Ordinal)) continue;
            try
            {
                using var document = JsonDocument.Parse(line);
                var root = document.RootElement;
                if (!Property(root, "type", out var type) || type.GetString() != "event_msg" ||
                    !Property(root, "timestamp", out var timestamp) ||
                    !DateTimeOffset.TryParse(timestamp.GetString(), out var date) ||
                    !Property(root, "payload", out var payload) ||
                    !Property(payload, "type", out var eventType) || eventType.GetString() != "token_count") continue;

                if (Property(payload, "rate_limits", out var rates) &&
                    (!Property(rates, "limit_id", out var id) || id.ValueKind == JsonValueKind.Null || id.GetString() == "codex"))
                {
                    foreach (var name in new[] { "primary", "secondary" })
                    {
                        if (!Property(rates, name, out var window) ||
                            !Property(window, "window_minutes", out var minutes) || !minutes.TryGetInt32(out var period) ||
                            (period != 300 && period != 10080) ||
                            !Property(window, "used_percent", out var percent) || !percent.TryGetDouble(out var used)) continue;
                        DateTimeOffset? reset = null;
                        if (Property(window, "resets_at", out var resetValue) && resetValue.TryGetInt64(out var seconds))
                        {
                            try { reset = DateTimeOffset.FromUnixTimeSeconds(seconds); }
                            catch (ArgumentOutOfRangeException) { }
                        }
                        if (!limits.TryGetValue(period, out var old) || date > old.RecordedAt)
                            limits[period] = new(date, used, reset);
                    }
                }
                if (Property(payload, "info", out var details) &&
                    Property(details, "total_token_usage", out var totalUsage) &&
                    Property(totalUsage, "total_tokens", out var totalValue) &&
                    totalValue.TryGetInt64(out var total) && total >= 0)
                {
                    var increase = total >= previous ? total - previous : total;
                    previous = total;
                    if (increase > 0) tokens.Add(new(date, increase));
                }
            }
            catch (JsonException) { }
            catch (InvalidOperationException) { }
        }
        return new(info.Length, info.LastWriteTimeUtc, tokens, limits);
    }
}
