using System.Globalization;
using System.Text;
using System.Threading.Channels;

namespace SuperpowerShell.Monitoring;

/// <summary>Appends sanitized monitoring records to a local UTF-8 text file asynchronously.</summary>
public sealed class FileMonitoringSink : IMonitoringSink
{
    private readonly Channel<QueueItem> _queue;
    private readonly Task _writerTask;
    private int _disposed;

	/// <summary>Creates a sink and resolves the log path to an absolute path.</summary>
	/// <param name="logPath">The file path to append to.</param>
	public FileMonitoringSink(string logPath)
	{
        ArgumentException.ThrowIfNullOrWhiteSpace(logPath);
        LogPath = Path.GetFullPath(logPath);
        _queue = Channel.CreateUnbounded<QueueItem>(new UnboundedChannelOptions
        {
            AllowSynchronousContinuations = false,
            SingleReader = true,
            SingleWriter = false
        });
        _writerTask = Task.Run(ProcessQueueAsync);
    }

	/// <summary>Gets the stable sink name.</summary>
	public string Name => "local-file";

	/// <summary>Always returns <see langword="false"/> because this sink is local.</summary>
	public bool IsRemote => false;

	/// <summary>Gets the absolute path used for the local log.</summary>
	public string LogPath { get; }

	/// <summary>Queues a breadcrumb for background writing.</summary>
	public void AddBreadcrumb(MonitoringRecord record)
	{
        Enqueue(FormatRecord("breadcrumb", record));
    }

	/// <summary>Queues a message for background writing.</summary>
	public void CaptureMessage(MonitoringRecord record)
    {
        Enqueue(FormatRecord("message", record));
    }

	/// <summary>Queues a sanitized exception record for background writing.</summary>
	public void CaptureException(Exception exception, MonitoringRecord record)
    {
        ArgumentNullException.ThrowIfNull(exception);
        var exceptionText = SensitiveDataSanitizer.SanitizeText(exception.ToString(), 16_384);
        Enqueue($"{FormatRecord("exception", record)} exception={Quote(exceptionText)}");
    }

	/// <summary>Waits until all records queued before the flush marker are written.</summary>
	public async Task FlushAsync(CancellationToken cancellationToken = default)
    {
        if (Volatile.Read(ref _disposed) != 0)
        {
            return;
        }

        var completion = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        if (!_queue.Writer.TryWrite(new FlushItem(completion)))
        {
            return;
        }

        await completion.Task.WaitAsync(cancellationToken).ConfigureAwait(false);
    }

	/// <summary>Completes the queue and waits for the background writer to exit.</summary>
	public async ValueTask DisposeAsync()
    {
        if (Interlocked.Exchange(ref _disposed, 1) != 0)
        {
            return;
        }

        _queue.Writer.TryComplete();
        await _writerTask.ConfigureAwait(false);
    }

    private void Enqueue(string line)
    {
        if (Volatile.Read(ref _disposed) == 0)
        {
            _queue.Writer.TryWrite(new LineItem(line));
        }
    }

    private async Task ProcessQueueAsync()
    {
        var logDirectory = Path.GetDirectoryName(LogPath);
        if (string.IsNullOrWhiteSpace(logDirectory))
        {
            throw new InvalidOperationException("The monitoring log path has no parent directory.");
        }

        Directory.CreateDirectory(logDirectory);
        await using var stream = new FileStream(
            LogPath,
            FileMode.Append,
            FileAccess.Write,
            FileShare.ReadWrite,
            bufferSize: 4096,
            useAsync: true);
        await using var writer = new StreamWriter(stream, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));

        await foreach (var item in _queue.Reader.ReadAllAsync().ConfigureAwait(false))
        {
            switch (item)
            {
                case LineItem line:
                    await writer.WriteLineAsync(line.Value).ConfigureAwait(false);
                    await writer.FlushAsync().ConfigureAwait(false);
                    break;
                case FlushItem flush:
                    await writer.FlushAsync().ConfigureAwait(false);
                    flush.Completion.TrySetResult();
                    break;
            }
        }

        await writer.FlushAsync().ConfigureAwait(false);
    }

    private static string FormatRecord(string kind, MonitoringRecord record)
    {
        var builder = new StringBuilder();
        builder.Append(record.Timestamp.ToString("o", CultureInfo.InvariantCulture));
        builder.Append(" level=").Append(record.Level.ToString().ToLowerInvariant());
        builder.Append(" kind=").Append(kind);
        builder.Append(" category=").Append(Quote(record.Category));
        builder.Append(" message=").Append(Quote(record.Message));

        foreach (var property in record.Properties.OrderBy(static item => item.Key, StringComparer.OrdinalIgnoreCase))
        {
            builder.Append(' ').Append(property.Key).Append('=').Append(Quote(property.Value));
        }

        return builder.ToString();
    }

    private static string Quote(string value)
    {
        return $"\"{value.Replace("\\", "\\\\", StringComparison.Ordinal).Replace("\"", "\\\"", StringComparison.Ordinal)}\"";
    }

    private abstract record QueueItem;

    private sealed record LineItem(string Value) : QueueItem;

    private sealed record FlushItem(TaskCompletionSource Completion) : QueueItem;
}
