namespace SuperpowerShell.Monitoring;

/// <summary>Application-facing monitoring contract that isolates callers from individual sinks.</summary>
public interface IMonitoringService : IAsyncDisposable
{
	/// <summary>Gets whether at least one configured sink delivers data to a remote service.</summary>
	bool IsRemoteEnabled { get; }

	/// <summary>Adds a sanitized breadcrumb for diagnostic context.</summary>
	void AddBreadcrumb(
		string category,
        string message,
        MonitoringLevel level = MonitoringLevel.Information,
        IReadOnlyDictionary<string, string?>? properties = null);

	/// <summary>Captures a sanitized message at the requested severity.</summary>
	void CaptureMessage(
        string category,
        string message,
        MonitoringLevel level = MonitoringLevel.Warning,
        IReadOnlyDictionary<string, string?>? properties = null);

	/// <summary>Captures an exception and associates it with the supplied operation.</summary>
	void CaptureException(
        Exception exception,
        string operation,
        MonitoringLevel level = MonitoringLevel.Error,
        IReadOnlyDictionary<string, string?>? properties = null);

	/// <summary>Flushes all sinks using the supplied shared positive timeout.</summary>
	Task FlushAsync(TimeSpan timeout, CancellationToken cancellationToken = default);
}
