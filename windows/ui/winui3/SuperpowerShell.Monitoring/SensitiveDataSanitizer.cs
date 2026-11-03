using System.Collections.ObjectModel;
using System.Text.RegularExpressions;

namespace SuperpowerShell.Monitoring;

/// <summary>
/// Provides methods for sanitizing sensitive data in monitoring records, including categories, text, and properties. This class is responsible for removing or redacting sensitive information such as passwords, tokens, and API keys from monitoring data before it is logged or sent to external services. It uses regular expressions to identify sensitive patterns and ensures that the sanitized output adheres to specified length constraints.
/// </summary>
internal static partial class SensitiveDataSanitizer
{
	private const string RedactedValue = "[redacted]";

	/// <summary>
	/// Sanitizes a category string by normalizing whitespace and truncating it to a maximum length. This method is used to ensure that category names in monitoring records are consistent and do not contain sensitive information. It replaces multiple whitespace characters with a single period and trims the result to a maximum of 80 characters.
	/// </summary>
	/// <param name="value">The category string to sanitize.</param>
	/// <returns>The sanitized category string, normalized and truncated to a maximum of 80 characters.</returns>
	public static string SanitizeCategory(string value)
	{
		var normalized = WhitespacePattern().Replace(value.Trim(), ".");
		return Truncate(normalized, 80);
	}

	/// <summary>
	/// Sanitizes the provided text by removing or redacting sensitive information such as bearer tokens, key-value secrets, and DSN credentials. The method replaces sensitive patterns with a redacted placeholder and truncates the resulting string to a specified maximum length. This ensures that sensitive data is not exposed in logs or monitoring records while maintaining a readable format for non-sensitive content.
	/// </summary>
	/// <param name="value">The text to sanitize.</param>
	/// <param name="maximumLength">The maximum length of the sanitized text.</param>
	/// <returns>The sanitized text with sensitive information redacted and truncated to the specified maximum length.</returns>
	public static string SanitizeText(string? value, int maximumLength)
	{
		if (string.IsNullOrWhiteSpace(value))
		{
			return string.Empty;
		}

		// Replace line breaks with a single space and remove carriage returns and newlines to normalize the text for further processing.
		var sanitized = value
			.Replace("\r\n", " | ", StringComparison.Ordinal)
			.Replace('\r', ' ')
			.Replace('\n', ' ');
		sanitized = BearerTokenPattern().Replace(sanitized, "$1[redacted]");
		sanitized = KeyValueSecretPattern().Replace(sanitized, "$1=[redacted]");
		sanitized = DsnCredentialPattern().Replace(sanitized, "$1[redacted]@");
		return Truncate(sanitized, maximumLength);
	}

	/// <summary>
	/// Sanitizes the provided properties dictionary by redacting sensitive keys and values. The method iterates through each key-value pair in the dictionary, sanitizes the keys using the <see cref="SanitizeCategory"/> method, and checks if the key matches any sensitive patterns. If a key is identified as sensitive, its value is replaced with a redacted placeholder. Non-sensitive values are sanitized using the <see cref="SanitizeText"/> method to ensure they do not exceed a specified maximum length. The resulting sanitized properties are returned as a read-only dictionary.
	/// </summary>
	/// <param name="properties">The dictionary of properties to sanitize.</param>
	/// <returns>A read-only dictionary containing the sanitized properties.</returns>
	public static IReadOnlyDictionary<string, string> SanitizeProperties(
		IReadOnlyDictionary<string, string?>? properties)
	{
		if (properties is null || properties.Count == 0)
		{
			return ReadOnlyDictionary<string, string>.Empty;
		}

		var sanitized = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
		foreach (var property in properties)
		{
			var key = SanitizeCategory(property.Key);
			sanitized[key] = SensitiveKeyPattern().IsMatch(key)
				? RedactedValue
				: SanitizeText(property.Value, 512);
		}

		return new ReadOnlyDictionary<string, string>(sanitized);
	}

	/// <summary>
	/// Truncates the specified string to a maximum length, appending an ellipsis if the string exceeds the limit. This method is used to ensure that monitoring records do not contain excessively long strings, which could lead to performance issues or cluttered logs. If the input string is shorter than or equal to the maximum length, it is returned unchanged; otherwise, it is truncated and an ellipsis is added to indicate that the content has been shortened.
	/// </summary>
	/// <param name="value">The string to truncate.</param>
	/// <param name="maximumLength">The maximum allowed length of the string.</param>
	/// <returns>The truncated string with an ellipsis if it exceeded the maximum length.</returns>
	private static string Truncate(string value, int maximumLength)
	{
		return value.Length <= maximumLength
			? value
			: string.Concat(value.AsSpan(0, maximumLength - 1), "…");
	}

	/// <summary>
	/// Generates a regular expression that matches bearer tokens in authorization headers. The pattern is case-insensitive and looks for the "Bearer" keyword followed by a sequence of characters that represent the token. This regex is used to identify and redact bearer tokens from monitoring records to prevent sensitive information from being exposed in logs or error reports.
	/// </summary>
	/// <returns>The regular expression that matches bearer tokens in authorization headers.</returns>
	[GeneratedRegex(@"(?i)\b(Bearer\s+)[A-Za-z0-9._~+/=-]+", RegexOptions.CultureInvariant)]
	private static partial Regex BearerTokenPattern();

	/// <summary>
	/// Generates a regular expression that matches key-value pairs containing sensitive information, such as passwords, tokens, and API keys. The pattern is case-insensitive and looks for common sensitive keys followed by an equals sign or colon and their corresponding values. This regex is used to identify and redact sensitive key-value pairs from monitoring records to ensure that sensitive data is not exposed in logs or error reports.
	/// </summary>
	/// <returns>The regular expression that matches key-value pairs containing sensitive information.</returns>
	[GeneratedRegex(@"(?i)\b(password|passwd|pwd|secret|token|authorization|api[-_]?key|private[-_]?key|dsn)\b\s*[:=]\s*(?:""[^""]*""|'[^']*'|[^\s,;]+)", RegexOptions.CultureInvariant)]
	private static partial Regex KeyValueSecretPattern();

	/// <summary>
	/// Generates a regular expression that matches DSN credentials in URLs, specifically looking for patterns that include a username and password before the "@" symbol. The pattern is case-insensitive and is used to identify and redact DSN credentials from monitoring records to prevent sensitive information from being exposed in logs or error reports.
	/// </summary>
	/// <returns>The regular expression that matches DSN credentials in URLs.</returns>
	[GeneratedRegex(@"(?i)(https?://)[^@\s/]+@", RegexOptions.CultureInvariant)]
	private static partial Regex DsnCredentialPattern();

	/// <summary>
	/// Generates a regular expression that matches sensitive keys in monitoring records, such as passwords, tokens, and API keys. The pattern is case-insensitive and looks for common sensitive key names surrounded by word boundaries or specific delimiters. This regex is used to identify and redact sensitive keys from monitoring records to ensure that sensitive data is not exposed in logs or error reports.
	/// </summary>
	/// <returns>The regular expression that matches sensitive keys in monitoring records.</returns>
	[GeneratedRegex(@"(?i)(^|[._-])(password|passwd|pwd|secret|token|authorization|cookie|credential|dsn|api[-_]?key|private[-_]?key)($|[._-])", RegexOptions.CultureInvariant)]
	private static partial Regex SensitiveKeyPattern();

	/// <summary>
	/// Generates a regular expression that matches one or more whitespace characters in a string. This regex is used to normalize whitespace in category strings by replacing multiple whitespace characters with a single period, ensuring that category names are consistent and do not contain unnecessary spaces.
	/// </summary>
	/// <returns>The regular expression that matches one or more whitespace characters.</returns>
	[GeneratedRegex(@"\s+")]
	private static partial Regex WhitespacePattern();
}
