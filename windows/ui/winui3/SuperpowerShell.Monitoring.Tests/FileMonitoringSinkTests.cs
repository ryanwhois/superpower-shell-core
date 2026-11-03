namespace SuperpowerShell.Monitoring.Tests;

/// <summary>
/// Unit tests for <see cref="FileMonitoringSink"/>.
/// </summary>
[TestClass]
public sealed class FileMonitoringSinkTests
{
	/// <summary>
	/// Tests that the <see cref="FileMonitoringSink"/> correctly writes monitoring messages to a log file and redacts sensitive values from those messages. The test creates a temporary directory and log file, captures a message with sensitive information, and then flushes the monitoring service to ensure the message is written to the log file. It verifies that the sensitive values are redacted in the log output.
	/// </summary>
	/// <returns>A task that represents the asynchronous operation.</returns>
	[TestMethod]
	public async Task FlushAsync_WritesAndRedactsSensitiveValues()
	{
		// Create a temporary directory and log file for testing, ensuring that sensitive values are redacted in the output.
		var temporaryDirectory = Path.Combine(Path.GetTempPath(), $"sps-monitoring-{Guid.NewGuid():N}");
		var logPath = Path.Combine(temporaryDirectory, "monitoring.log");
		var service = new MonitoringService([new FileMonitoringSink(logPath)]);

		// Capture a message with sensitive information and verify that it is redacted in the log output.
		try
		{
			service.CaptureMessage(
				"test.security",
				"Authorization: Bearer top-secret-value",
				properties: new Dictionary<string, string?>
				{
					["api_token"] = "property-secret-value",
					["operation"] = "redaction-test"
				});

			// Wait for the log file to be created and the message to be written, then read the content and verify redaction.
			var content = await ReadUntilVisibleAsync(logPath, "redaction-test", TimeSpan.FromSeconds(5));
			await service.FlushAsync(TimeSpan.FromSeconds(5), TestContext.CancellationToken);

			Assert.Contains("[redacted]", content);
			Assert.DoesNotContain("top-secret-value", content);
			Assert.DoesNotContain("property-secret-value", content);
			Assert.Contains("redaction-test", content);
		}
		finally
		{
			// Clean up resources by disposing the monitoring service and deleting the temporary directory.
			await service.DisposeAsync();
			if (Directory.Exists(temporaryDirectory))
			{
				Directory.Delete(temporaryDirectory, recursive: true);
			}
		}
	}

	/// <summary>
	/// Reads the content of a file at the specified path until a specific marker string is found or a timeout occurs. This method is useful for waiting for asynchronous operations that write to a file, allowing tests to verify that expected content has been written before proceeding.
	/// </summary>
	/// <param name="path">The path to the file to read.</param>
	/// <param name="marker">The marker string to wait for.</param>
	/// <param name="timeout">The maximum amount of time to wait for the marker to appear.</param>
	/// <returns>The content of the file once the marker is found.</returns>
	private static async Task<string> ReadUntilVisibleAsync(string path, string marker, TimeSpan timeout)
	{
		// Calculate the deadline for the timeout and repeatedly check for the existence of the file and the presence of the marker string in its content.
		var deadline = DateTimeOffset.UtcNow + timeout;
		do
		{
			// If the file exists, open it for reading and check if the marker string is present in its content.
			if (File.Exists(path))
			{
				await using var stream = new FileStream(
					path,
					FileMode.Open,
					FileAccess.Read,
					FileShare.ReadWrite | FileShare.Delete,
					bufferSize: 4096,
					useAsync: true);

				// Read the entire content of the file asynchronously and check for the presence of the marker string.
				using var reader = new StreamReader(stream);
				var content = await reader.ReadToEndAsync();
				if (content.Contains(marker, StringComparison.Ordinal))
				{
					return content;
				}
			}

			// Wait for a short delay before checking again to avoid busy-waiting and to give time for the file to be written.
			await Task.Delay(25);
		}
		while (DateTimeOffset.UtcNow < deadline);

		// If the marker string was not found within the timeout period, fail the test with an appropriate message.
		Assert.Fail($"Monitoring record '{marker}' was not visible within {timeout}.");
		return string.Empty;
	}

	/// <summary>
	/// Gets or sets the test context which provides information about and functionality for the current test run. This property is used to access test-specific data, such as test results, and to manage test execution.
	/// </summary>
	public TestContext TestContext { get; set; }
}
