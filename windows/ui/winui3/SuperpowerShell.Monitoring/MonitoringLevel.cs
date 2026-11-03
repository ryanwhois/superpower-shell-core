namespace SuperpowerShell.Monitoring;

/// <summary>Severity used for monitoring records and their sink-specific representations.</summary>
public enum MonitoringLevel
{
	/// <summary>Diagnostic detail useful during development.</summary>
	Debug,
	/// <summary>Normal lifecycle or operational information.</summary>
	Information,
	/// <summary>A condition that does not stop the operation.</summary>
	Warning,
	/// <summary>An operation failed or requires attention.</summary>
	Error,
	/// <summary>A severe failure that may terminate the application.</summary>
	Fatal
}
