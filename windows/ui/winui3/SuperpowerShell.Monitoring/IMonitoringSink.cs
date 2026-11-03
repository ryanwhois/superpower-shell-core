namespace SuperpowerShell.Monitoring;

/// <summary>Defines a destination for sanitized monitoring records.</summary>
public interface IMonitoringSink : IAsyncDisposable
{
	/// <summary>Gets the stable name of the sink.</summary>
	string Name { get; }

	/// <summary>Gets whether this sink sends data outside the local process.</summary>
	bool IsRemote { get; }

	/// <summary>Writes a breadcrumb to the destination.</summary>
	void AddBreadcrumb(MonitoringRecord record);

	/// <summary>Writes a message to the destination.</summary>
	void CaptureMessage(MonitoringRecord record);

	/// <summary>Writes an exception and its sanitized record to the destination.</summary>
	void CaptureException(Exception exception, MonitoringRecord record);

	/// <summary>Completes pending writes before the destination is closed.</summary>
	Task FlushAsync(CancellationToken cancellationToken = default);
}
