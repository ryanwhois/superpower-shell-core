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
    public string Output => Standard.ToString();
    public string Error => Diagnostic.ToString();
}
