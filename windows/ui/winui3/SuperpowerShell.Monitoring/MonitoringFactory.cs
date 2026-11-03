namespace SuperpowerShell.Monitoring;

/// <summary>Creates monitoring services from application options.</summary>
public static class MonitoringFactory
{
	/// <summary>Creates a local-file service and adds Sentry when enabled with a valid DSN.</summary>
	/// <param name="options">The application and sink configuration.</param>
	/// <returns>A monitoring service whose local sink remains active if Sentry initialization fails.</returns>
	public static IMonitoringService Create(MonitoringOptions options)
    {
        ArgumentNullException.ThrowIfNull(options);

        var fileSink = new FileMonitoringSink(options.LocalLogPath);
        var sinks = new List<IMonitoringSink> { fileSink };

        if (options.SentryEnabled && !string.IsNullOrWhiteSpace(options.SentryDsn))
        {
            try
            {
                sinks.Add(new SentryMonitoringSink(options));
            }
            catch (Exception exception)
            {
                fileSink.CaptureException(
                    exception,
                    MonitoringRecord.Create(
                        "monitoring.initialization",
                        "Sentry monitoring initialization failed; local monitoring remains active.",
                        MonitoringLevel.Warning));
            }
        }

        return new MonitoringService(sinks);
    }
}
