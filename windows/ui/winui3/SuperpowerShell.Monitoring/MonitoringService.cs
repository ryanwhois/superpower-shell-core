namespace SuperpowerShell.Monitoring;

/// <summary>Fans sanitized monitoring records out to configured sinks.</summary>
public sealed class MonitoringService : IMonitoringService
{
    private readonly IReadOnlyList<IMonitoringSink> _sinks;
    private int _disposed;

	/// <summary>Creates a service from non-null sinks; null entries are ignored.</summary>
	/// <param name="sinks">The destinations that receive monitoring records.</param>
	public MonitoringService(IEnumerable<IMonitoringSink> sinks)
	{
        ArgumentNullException.ThrowIfNull(sinks);
        _sinks = sinks.Where(static sink => sink is not null).ToArray();
    }

	/// <summary>Gets whether any configured sink is remote.</summary>
	public bool IsRemoteEnabled => _sinks.Any(static sink => sink.IsRemote);

	/// <summary>Dispatches a breadcrumb while isolating sink failures from the caller.</summary>
	public void AddBreadcrumb(
		string category,
        string message,
        MonitoringLevel level = MonitoringLevel.Information,
        IReadOnlyDictionary<string, string?>? properties = null)
    {
        Dispatch(
            MonitoringRecord.Create(category, message, level, properties),
            static (sink, record) => sink.AddBreadcrumb(record));
    }

	/// <summary>Dispatches a message while isolating sink failures from the caller.</summary>
	public void CaptureMessage(
        string category,
        string message,
        MonitoringLevel level = MonitoringLevel.Warning,
        IReadOnlyDictionary<string, string?>? properties = null)
    {
        Dispatch(
            MonitoringRecord.Create(category, message, level, properties),
            static (sink, record) => sink.CaptureMessage(record));
    }

	/// <summary>Dispatches an exception while isolating sink failures from the caller.</summary>
	public void CaptureException(
        Exception exception,
        string operation,
        MonitoringLevel level = MonitoringLevel.Error,
        IReadOnlyDictionary<string, string?>? properties = null)
    {
        ArgumentNullException.ThrowIfNull(exception);
        var record = MonitoringRecord.Create(
            "exception",
            $"{exception.GetType().Name} during {operation}",
            level,
            MergeOperation(properties, operation));

        foreach (var sink in _sinks)
        {
            try
            {
                sink.CaptureException(exception, record);
            }
            catch
            {
                // Monitoring must never break the application path it observes.
            }
        }
    }

	/// <summary>Flushes sinks in registration order until the shared timeout expires.</summary>
	public async Task FlushAsync(TimeSpan timeout, CancellationToken cancellationToken = default)
    {
        if (timeout <= TimeSpan.Zero)
        {
            throw new ArgumentOutOfRangeException(nameof(timeout), "The monitoring flush timeout must be positive.");
        }

        using var timeoutSource = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeoutSource.CancelAfter(timeout);

        foreach (var sink in _sinks)
        {
            try
            {
                await sink.FlushAsync(timeoutSource.Token).ConfigureAwait(false);
            }
            catch (OperationCanceledException) when (timeoutSource.IsCancellationRequested)
            {
                break;
            }
            catch
            {
                // A failed sink must not prevent other sinks from flushing.
            }
        }
    }

	/// <summary>Disposes sinks in reverse registration order and ignores disposal failures.</summary>
	public async ValueTask DisposeAsync()
    {
        if (Interlocked.Exchange(ref _disposed, 1) != 0)
        {
            return;
        }

        for (var index = _sinks.Count - 1; index >= 0; index--)
        {
            try
            {
                await _sinks[index].DisposeAsync().ConfigureAwait(false);
            }
            catch
            {
                // Disposal is best effort because monitoring is non-critical.
            }
        }
    }

    private void Dispatch(MonitoringRecord record, Action<IMonitoringSink, MonitoringRecord> dispatch)
    {
        if (Volatile.Read(ref _disposed) != 0)
        {
            return;
        }

        foreach (var sink in _sinks)
        {
            try
            {
                dispatch(sink, record);
            }
            catch
            {
                // Sink failures are isolated from each other and the caller.
            }
        }
    }

    private static IReadOnlyDictionary<string, string?> MergeOperation(
        IReadOnlyDictionary<string, string?>? properties,
        string operation)
    {
        var merged = properties is null
            ? new Dictionary<string, string?>(StringComparer.OrdinalIgnoreCase)
            : new Dictionary<string, string?>(properties, StringComparer.OrdinalIgnoreCase);
        merged["operation"] = operation;
        return merged;
    }
}
