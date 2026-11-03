using System.Globalization;

namespace SuperpowerShell.Monitoring;

/// <summary>Configures local and optional Sentry monitoring for one application.</summary>
public sealed record MonitoringOptions
{
	/// <summary>Creates options with the required application name and local log path.</summary>
	public MonitoringOptions(string applicationName, string localLogPath)
	{
        ArgumentException.ThrowIfNullOrWhiteSpace(applicationName);
        ArgumentException.ThrowIfNullOrWhiteSpace(localLogPath);
        ApplicationName = applicationName;
        LocalLogPath = localLogPath;
    }

	/// <summary>Gets the application name attached to remote monitoring scope.</summary>
	public string ApplicationName { get; init; }

	/// <summary>Gets the local log file path.</summary>
	public string LocalLogPath { get; init; }

	/// <summary>Gets the Sentry environment; defaults to <c>production</c>.</summary>
	public string Environment { get; init; } = "production";

	/// <summary>Gets the optional release identifier sent to Sentry.</summary>
	public string? Release { get; init; }

	/// <summary>Gets the optional Sentry DSN.</summary>
	public string? SentryDsn { get; init; }

	/// <summary>Gets whether Sentry may be initialized when a DSN is present.</summary>
	public bool SentryEnabled { get; init; } = true;

	/// <summary>Gets whether Sentry SDK diagnostic output is enabled.</summary>
	public bool SentryDebug { get; init; }

	/// <summary>Gets the optional Sentry trace sampling rate.</summary>
	public double? TracesSampleRate { get; init; }

	/// <summary>Gets the Sentry shutdown timeout; defaults to two seconds.</summary>
	public TimeSpan ShutdownTimeout { get; init; } = TimeSpan.FromSeconds(2);

	/// <summary>Builds options from SPS-prefixed environment variables with SENTRY fallbacks.</summary>
	public static MonitoringOptions FromEnvironment(
        string applicationName,
        string localLogPath,
        string? defaultRelease = null,
        string defaultEnvironment = "production")
    {
        return new MonitoringOptions(applicationName, localLogPath)
        {
            SentryDsn = FirstEnvironmentValue("SPS_SENTRY_DSN", "SENTRY_DSN"),
            SentryEnabled = ParseBoolean("SPS_SENTRY_ENABLED", defaultValue: true),
            SentryDebug = ParseBoolean("SPS_SENTRY_DEBUG", defaultValue: false),
            Environment = FirstEnvironmentValue("SPS_SENTRY_ENVIRONMENT", "SENTRY_ENVIRONMENT")
                ?? defaultEnvironment,
            Release = FirstEnvironmentValue("SPS_SENTRY_RELEASE", "SENTRY_RELEASE")
                ?? defaultRelease,
            TracesSampleRate = ParseRate(
                FirstEnvironmentValue("SPS_SENTRY_TRACES_SAMPLE_RATE", "SENTRY_TRACES_SAMPLE_RATE"))
        };
    }

    private static string? FirstEnvironmentValue(params string[] names)
    {
        foreach (var name in names)
        {
            var value = System.Environment.GetEnvironmentVariable(name);
            if (!string.IsNullOrWhiteSpace(value))
            {
                return value.Trim();
            }
        }

        return null;
    }

    private static bool ParseBoolean(string name, bool defaultValue)
    {
        var value = System.Environment.GetEnvironmentVariable(name);
        return bool.TryParse(value, out var parsed) ? parsed : defaultValue;
    }

    private static double? ParseRate(string? value)
    {
        if (string.IsNullOrWhiteSpace(value) ||
            !double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out var parsed) ||
            parsed <= 0 ||
            parsed > 1)
        {
            return null;
        }

        return parsed;
    }
}
