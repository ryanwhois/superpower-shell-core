using System.Text;
using System.Text.Json;

namespace SuperpowerShell.UI.Services;

internal sealed class InvestigationReport
{
    public string Profile { get; set; } = "";
    public string SchemaVersion { get; set; } = "";
    public Guid RunId { get; set; }
    public string Status { get; set; } = "";
    public DateTimeOffset StartedAt { get; set; }
    public DateTimeOffset? EndedAt { get; set; }
    public List<InvestigationStep> Steps { get; set; } = new();

    public static InvestigationReport Open(string path)
    {
        using var stream = File.OpenRead(path);
        if (stream.Length > 1024 * 1024) throw new InvalidDataException("Manifest exceeds the 1 MiB limit.");
        var result = JsonSerializer.Deserialize<InvestigationReport>(stream);
        if (result?.Profile != "InvestigateThisPC" || result.SchemaVersion != "1.0" || result.RunId == Guid.Empty || result.Steps == null)
            throw new InvalidDataException("Unsupported investigation manifest.");
        if (result.Status == "Running")
            result.Status = File.Exists(Path.Combine(Path.GetDirectoryName(path)!, result.RunId + ".cancelled")) ? "Cancelled" : "Incomplete";
        foreach (var step in result.Steps.Where(s => s.Status == "Running"))
        {
            step.Status = result.Status == "Cancelled" ? "Cancelled" : "Incomplete";
            step.Message = "Collection stopped before this step finished.";
            foreach (var relative in step.ExpectedArtifacts)
            {
                if (!Path.IsPathRooted(relative) && !relative.Contains(':') && !relative.Split('/', '\\').Any(p => p is "." or ".." or "")
                    && File.Exists(Path.Combine(Path.GetDirectoryName(path)!, relative)) && !step.Artifacts.Contains(relative))
                    step.Artifacts.Add(relative);
            }
        }
        return result;
    }

    public string Summary => $"{Status} · {StartedAt:u}\n" + string.Join("\n", Steps.Select(s => $"{s.Script} — {s.Status}: {s.Message}"));
    public IEnumerable<string> Files => Steps.SelectMany(s => s.Artifacts).Distinct();

    // Render saved evidence as bounded text. A manifest cannot select another folder or launch a handler.
    internal static FileStream OpenEvidence(string manifest, string relative)
    {
        var root = Path.GetFullPath(Path.GetDirectoryName(manifest)!);
        if (Path.IsPathRooted(relative) || relative.Contains(':') || relative.Split('/', '\\').Any(p => p is "." or ".." or ""))
            throw new InvalidDataException("Invalid relative artifact path.");
        var file = new FileInfo(Path.Combine(root, relative));
        if (!(file.Extension.Equals(".csv", StringComparison.OrdinalIgnoreCase) || file.Extension.Equals(".json", StringComparison.OrdinalIgnoreCase)))
            throw new InvalidDataException("Unsupported artifact format.");
        for (FileSystemInfo? item = file; item != null && !item.FullName.Equals(root, StringComparison.OrdinalIgnoreCase);
             item = item is FileInfo f ? f.Directory : ((DirectoryInfo)item).Parent)
            if (item.Attributes.HasFlag(FileAttributes.ReparsePoint)) throw new InvalidDataException("Linked artifacts cannot be opened.");
        return file.OpenRead();
    }

    public static string ReadPreview(string manifest, string relative)
    {
        using var reader = new StreamReader(OpenEvidence(manifest, relative));
        var chars = new char[65536];
        var n = reader.ReadBlock(chars, 0, chars.Length);
        return new string(chars, 0, n) + (reader.Peek() == -1 ? "" : "\n[Preview truncated]");
    }
}
internal sealed class InvestigationStep
{
    public string Script { get; set; } = "";
    public string Status { get; set; } = "";
    public List<string> ExpectedArtifacts { get; set; } = new();
    public string Message { get; set; } = "";
    public List<string> Artifacts { get; set; } = new();
}
