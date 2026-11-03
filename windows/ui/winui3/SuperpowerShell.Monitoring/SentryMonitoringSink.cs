namespace SuperpowerShell.Monitoring;

/// <summary>Sends sanitized monitoring records to Sentry with desktop-oriented privacy defaults.</summary>
public sealed class SentryMonitoringSink : IMonitoringSink
{
	private readonly IDisposable _sdkHandle;
	private readonly TimeSpan _shutdownTimeout;
	private int _disposed;

	/// <summary>Initializes the Sentry SDK from the supplied options.</summary>
	/// <param name="configuration">The Sentry and application configuration.</param>
	/// <exception cref="ArgumentException">Thrown when the Sentry DSN is missing.</exception>
	/// <exception cref="ArgumentNullException">Thrown when <paramref name="configuration"/> is null.</exception>
	public SentryMonitoringSink(MonitoringOptions configuration)
	{
		ArgumentNullException.ThrowIfNull(configuration);
		if (string.IsNullOrWhiteSpace(configuration.SentryDsn))
		{
			throw new ArgumentException("A Sentry DSN is required to create the remote monitoring sink.", nameof(configuration));
		}

		_shutdownTimeout = configuration.ShutdownTimeout;
		_sdkHandle = SentrySdk.Init(options =>
		{
			options.Dsn = configuration.SentryDsn;
			options.Environment = configuration.Environment;
			options.Release = configuration.Release;
			options.SendDefaultPii = false;
			options.IsGlobalModeEnabled = true;
			options.AutoSessionTracking = true;
			options.AttachStacktrace = true;
			options.MaxBreadcrumbs = 100;
			options.Debug = configuration.SentryDebug;
			options.ShutdownTimeout = configuration.ShutdownTimeout;

			if (configuration.TracesSampleRate is not null)
			{
				options.TracesSampleRate = configuration.TracesSampleRate;
			}
		});

		SentrySdk.ConfigureScope(scope =>
		{
			scope.SetTag("application", configuration.ApplicationName);
			scope.SetTag("monitoring.schema", "1");
		});
	}

	/// <summary>Gets the stable sink name.</summary>
	public string Name => "sentry";

	/// <summary>Always returns <see langword="true"/> because this sink sends data to Sentry.</summary>
	public bool IsRemote => true;

	/// <summary>Adds a breadcrumb to the current Sentry scope.</summary>
	public void AddBreadcrumb(MonitoringRecord record)
	{
		SentrySdk.AddBreadcrumb(
			record.Message,
			record.Category,
			"default",
			new Dictionary<string, string>(record.Properties, StringComparer.OrdinalIgnoreCase),
			MapBreadcrumbLevel(record.Level));
	}

	/// <summary>Captures a sanitized message with its monitoring properties.</summary>
	public void CaptureMessage(MonitoringRecord record)
	{
		SentrySdk.CaptureMessage(
			record.Message,
			scope => ApplyRecord(scope, record),
			MapSentryLevel(record.Level));
	}

	/// <summary>Captures an exception with its sanitized monitoring context.</summary>
	public void CaptureException(Exception exception, MonitoringRecord record)
	{
		ArgumentNullException.ThrowIfNull(exception);
		SentrySdk.CaptureException(exception, scope => ApplyRecord(scope, record));
	}

	/// <summary>Flushes pending Sentry events using the configured shutdown timeout.</summary>
	public async Task FlushAsync(CancellationToken cancellationToken = default)
	{
		await SentrySdk.FlushAsync(_shutdownTimeout).WaitAsync(cancellationToken).ConfigureAwait(false);
	}

	/// <summary>Disposes the Sentry SDK handle once.</summary>
	public ValueTask DisposeAsync()
	{
		if (Interlocked.Exchange(ref _disposed, 1) == 0)
		{
			_sdkHandle.Dispose();
		}

		return ValueTask.CompletedTask;
	}

	private static void ApplyRecord(Scope scope, MonitoringRecord record)
	{
		scope.Level = MapSentryLevel(record.Level);
		scope.SetTag("monitoring.category", record.Category);
		foreach (var property in record.Properties)
		{
			scope.SetTag(property.Key, property.Value);
		}
	}

	private static SentryLevel MapSentryLevel(MonitoringLevel level)
	{
		return level switch
		{
			MonitoringLevel.Debug => SentryLevel.Debug,
			MonitoringLevel.Information => SentryLevel.Info,
			MonitoringLevel.Warning => SentryLevel.Warning,
			MonitoringLevel.Error => SentryLevel.Error,
			MonitoringLevel.Fatal => SentryLevel.Fatal,
			_ => SentryLevel.Info
		};
	}

	private static BreadcrumbLevel MapBreadcrumbLevel(MonitoringLevel level)
	{
		return level switch
		{
			MonitoringLevel.Debug => BreadcrumbLevel.Debug,
			MonitoringLevel.Information => BreadcrumbLevel.Info,
			MonitoringLevel.Warning => BreadcrumbLevel.Warning,
			MonitoringLevel.Error => BreadcrumbLevel.Error,
			MonitoringLevel.Fatal => BreadcrumbLevel.Fatal,
			_ => BreadcrumbLevel.Info
		};
	}
}
