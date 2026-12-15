using System.Text.RegularExpressions;
using System.Text;

namespace SuperpowerShell.UI.Services;

/// <summary>Drains both process pipes independently. Renderers can sample the bounded tails.</summary>
public sealed class RunOutput
{
    internal sealed class StreamTail
    {
        private readonly StringBuilder _text = new();
        private readonly int _limit;
        public bool Truncated { get; private set; }

        public StreamTail(int limit) => _limit = limit;

        public async Task DrainAsync(StreamReader reader)
        {
            var buffer = new char[4096];
            int count;
            while ((count = await reader.ReadAsync(buffer.AsMemory()).ConfigureAwait(false)) > 0)
            {
                lock (_text)
                {
                    _text.Append(buffer, 0, count);
                    if (_text.Length > _limit)
                    {
                        _text.Remove(0, _text.Length - _limit);
                        Truncated = true;
                    }
                }
            }
        }

        public override string ToString()
        {
            lock (_text) return (Truncated ? "[Earlier output truncated]\n" : "") + _text.ToString();
        }
    }

    internal StreamTail Standard { get; }
    internal StreamTail Diagnostic { get; }
    public RunOutput() : this(65536) { }
    internal RunOutput(int limit) { Standard = new(limit); Diagnostic = new(limit); }
    // Only link SPS receipts for local data files, never arbitrary paths in command output.
    private static readonly Regex Receipt = new(
        @"^Saved: (?<path>[a-z]:\\[^\r\n:<>""|?*]+\.(?:csv|json|txt|log|xml|jsonl|tsv|md)) \([0-9]+ bytes\)\r?$",
        RegexOptions.Multiline | RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    public static IEnumerable<Group> SavedPaths(string text) =>
        Receipt.Matches(text).Cast<Match>().Select(match => match.Groups["path"]);

    private static readonly Regex TerminalCodes = new(
        @"(?:\x1b\[|\x9b)[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b");

    private static string PlainText(string text) => TerminalCodes.Replace(text, "");
    public string Output => PlainText(Standard.ToString());
    public string Error => PlainText(Diagnostic.ToString());
}
