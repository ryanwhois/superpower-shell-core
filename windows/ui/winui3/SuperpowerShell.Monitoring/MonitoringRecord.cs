namespace SuperpowerShell.Monitoring;

/// <summary>Immutable, UTC-timestamped monitoring payload shared by all sinks.</summary>
public sealed record MonitoringRecord
{
	private MonitoringRecord(
		DateTimeOffset timestamp,
        string category,
        string message,
        MonitoringLevel level,
        IReadOnlyDictionary<string, string> properties)
    {
        Timestamp = timestamp;
        Category = category;
        Message = message;
        Level = level;
        Properties = properties;
    }

	/// <summary>Gets the UTC timestamp assigned when the record was created.</summary>
	public DateTimeOffset Timestamp { get; }

	/// <summary>Gets the normalized record category.</summary>
	public string Category { get; }

	/// <summary>Gets the sanitized record message.</summary>
	public string Message { get; }

	/// <summary>Gets the record severity.</summary>
	public MonitoringLevel Level { get; }

	/// <summary>Gets sanitized property values keyed by normalized property names.</summary>
	public IReadOnlyDictionary<string, string> Properties { get; }

	/// <summary>Creates a record after validating and sanitizing its input.</summary>
	public static MonitoringRecord Create(
        string category,
        string message,
        MonitoringLevel level = MonitoringLevel.Information,
        IReadOnlyDictionary<string, string?>? properties = null)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(category);
        ArgumentException.ThrowIfNullOrWhiteSpace(message);

        return new MonitoringRecord(
            DateTimeOffset.UtcNow,
            SensitiveDataSanitizer.SanitizeCategory(category),
            SensitiveDataSanitizer.SanitizeText(message, 2048),
            level,
            SensitiveDataSanitizer.SanitizeProperties(properties));
    }
}
