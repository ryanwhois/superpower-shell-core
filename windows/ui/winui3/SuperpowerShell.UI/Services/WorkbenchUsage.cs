using System.IO;
using System.Text;
using System.Text.Json;

namespace SuperpowerShell.UI.Services;

/// <summary>Local per-window journals allow simultaneous workbenches to append independently.</summary>
internal sealed class WorkbenchUsage(string directory)
{
    private readonly string _session = Guid.NewGuid().ToString("N");
    private long _sequence;

    private sealed record Entry(int Version, long Sequence, DateTimeOffset TimeUtc, string Operation,
        string Command, string? RunId, string? Outcome, long? DurationMs);

    public string Folder => directory;
    private string DisabledMarker => Path.Combine(directory, ".disabled");
    public bool Enabled => !File.Exists(DisabledMarker);

    public void SetEnabled(bool enabled)
    {
        Directory.CreateDirectory(directory);
        if (enabled) File.Delete(DisabledMarker);
        else File.WriteAllText(DisabledMarker, "");
    }

    public void Record(string operation, string command, string? runId = null, string? outcome = null, long? durationMs = null)
    {
        try
        {
            if (!Enabled) return;
            Directory.CreateDirectory(directory);
            var entry = new Entry(1, ++_sequence, DateTimeOffset.UtcNow, operation, command, runId, outcome, durationMs);
            File.AppendAllText(Path.Combine(directory, _session + ".jsonl"), JsonSerializer.Serialize(entry) + "\n");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            WriteError = ex.Message;
        }
    }

    public string? WriteError { get; private set; }

    private sealed class Counts
    {
        public int Selected, Started, Finished, Failed, Cancelled;
        public long DurationMs;
    }

    public string Summary()
    {
        var counts = new SortedDictionary<string, Counts>(StringComparer.OrdinalIgnoreCase);
        int skipped = 0;
        if (Directory.Exists(directory))
        {
            foreach (var file in Directory.EnumerateFiles(directory, "*.jsonl"))
            {
                using var stream = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
                using var reader = new StreamReader(stream);
                while (reader.ReadLine() is { } line)
                {
                    Entry? e;
                    try { e = JsonSerializer.Deserialize<Entry>(line); }
                    catch (JsonException) { skipped++; continue; }
                    if (e is not { Version: 1 } || string.IsNullOrEmpty(e.Command)) { skipped++; continue; }
                    if (!counts.TryGetValue(e.Command, out var c)) counts[e.Command] = c = new Counts();
                    switch (e.Operation)
                    {
                        case "selected": c.Selected++; break;
                        case "started": c.Started++; break;
                        case "finished":
                            c.Finished++;
                            c.DurationMs += e.DurationMs.GetValueOrDefault();
                            if (e.Outcome == "failed") c.Failed++;
                            if (e.Outcome == "cancelled") c.Cancelled++;
                            break;
                    }
                }
            }
        }
        var result = new StringBuilder();
        if (WriteError != null) result.AppendLine($"Some events could not be saved: {WriteError}");
        if (skipped > 0) result.AppendLine($"{skipped} unreadable events skipped.");
        if (counts.Count == 0) result.AppendLine("No workbench usage recorded yet.");
        foreach (var (command, c) in counts)
        {
            string mean = c.Finished == 0 ? "—" : $"{c.DurationMs / 1000d / c.Finished:0.###} s";
            result.AppendLine($"{command}\n  Selected {c.Selected} · Started {c.Started} · Finished {c.Finished} · Failed {c.Failed} · Cancelled {c.Cancelled} · Mean {mean}");
        }
        result.AppendLine($"\nOrdered session journals: {directory}");
        return result.ToString();
    }
}
