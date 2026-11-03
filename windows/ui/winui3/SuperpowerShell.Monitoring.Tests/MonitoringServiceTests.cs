namespace SuperpowerShell.Monitoring.Tests;

/// <summary>
/// Unit tests for <see cref="MonitoringService"/>.
/// </summary>
[TestClass]
public sealed class MonitoringServiceTests
{
	/// <summary>
	/// Tests that the <see cref="MonitoringService"/> correctly dispatches monitoring records to multiple sinks, even when one of the sinks throws an exception. The test creates a monitoring service with a healthy sink and a throwing sink, captures various types of monitoring records, and verifies that the healthy sink receives all records while the throwing sink fails gracefully without affecting the overall operation.
	/// </summary>
	/// <returns>A task that represents the asynchronous operation.</returns>
	[TestMethod]
	public async Task Dispatch_WhenOneSinkFails_ContinuesToHealthySink()
	{
		// Create a monitoring service with a healthy sink and a throwing sink, ensuring that the healthy sink receives all records even when the throwing sink fails.
		var healthySink = new RecordingSink();
		var service = new MonitoringService(
		[
			new ThrowingSink(),
			healthySink
		]);

		try
		{
			// Capture various types of monitoring records and verify that the healthy sink receives them while the throwing sink fails gracefully.
			service.AddBreadcrumb("test.operation", "Operation started.");
			service.CaptureMessage("test.operation", "Operation warning.");
			service.CaptureException(new InvalidOperationException("failure"), "test.operation");

			Assert.HasCount(1, healthySink.Breadcrumbs);
			Assert.HasCount(1, healthySink.Messages);
			Assert.HasCount(1, healthySink.Exceptions);
		}
		finally
		{
			// Clean up resources by disposing the monitoring service, ensuring that all sinks are properly disposed of.
			await service.DisposeAsync();
		}
	}

	/// <summary>
	/// Tests that the <see cref="MonitoringService"/> correctly reflects the remote-enabled status based on the configured sinks. The test creates two monitoring services, one with a local sink and another with a remote sink, and verifies that the <see cref="MonitoringService.IsRemoteEnabled"/> property accurately indicates whether remote monitoring is enabled.
	/// </summary>
	/// <returns>A task that represents the asynchronous operation.</returns>
	[TestMethod]
	public async Task IsRemoteEnabled_ReflectsConfiguredSinks()
	{
		// Create two monitoring services, one with a local sink and another with a remote sink, to verify that the IsRemoteEnabled property accurately reflects the configured sinks.
		var localService = new MonitoringService([new RecordingSink(isRemote: false)]);
		var remoteService = new MonitoringService([new RecordingSink(isRemote: true)]);

		try
		{
			// Verify that the IsRemoteEnabled property correctly indicates whether remote monitoring is enabled for each service.
			Assert.IsFalse(localService.IsRemoteEnabled);
			Assert.IsTrue(remoteService.IsRemoteEnabled);
		}
		finally
		{
			// Clean up resources by disposing both monitoring services, ensuring that all sinks are properly disposed of.
			await localService.DisposeAsync();
			await remoteService.DisposeAsync();
		}
	}

	/// <summary>
	/// Reads the content of a file at the specified path until a specific marker string is found or a timeout occurs. This method is useful for waiting for asynchronous operations that write to a file, allowing tests to verify that expected content has been written before proceeding.
	/// </summary>
	/// <param name="isRemote">Indicates whether the sink is remote.</param>
	/// <returns>A task that represents the asynchronous operation.</returns>
	private sealed class RecordingSink(bool isRemote = false) : IMonitoringSink
	{
		public List<MonitoringRecord> Breadcrumbs { get; } = new();

		public List<MonitoringRecord> Messages { get; } = new();

		public List<(Exception Exception, MonitoringRecord Record)> Exceptions { get; } = new();

		public string Name => "recording";

		public bool IsRemote { get; } = isRemote;

		public void AddBreadcrumb(MonitoringRecord record) => Breadcrumbs.Add(record);

		public void CaptureMessage(MonitoringRecord record) => Messages.Add(record);

		public void CaptureException(Exception exception, MonitoringRecord record) => Exceptions.Add((exception, record));

		public Task FlushAsync(CancellationToken cancellationToken = default) => Task.CompletedTask;

		public ValueTask DisposeAsync() => ValueTask.CompletedTask;
	}

	/// <summary>
	/// A monitoring sink that throws exceptions for all operations, used to test the resilience of the monitoring service when one of its sinks fails. This sink simulates failure scenarios by throwing an <see cref="InvalidOperationException"/> for each method call, allowing tests to verify that the monitoring service can continue to operate correctly even when one of its sinks is not functioning properly.
	/// </summary>
	private sealed class ThrowingSink : IMonitoringSink
	{
		public string Name => "throwing";

		public bool IsRemote => false;

		public void AddBreadcrumb(MonitoringRecord record) => throw new InvalidOperationException("sink failure");

		public void CaptureMessage(MonitoringRecord record) => throw new InvalidOperationException("sink failure");

		public void CaptureException(Exception exception, MonitoringRecord record) => throw new InvalidOperationException("sink failure");

		public Task FlushAsync(CancellationToken cancellationToken = default) => throw new InvalidOperationException("sink failure");

		public ValueTask DisposeAsync() => ValueTask.CompletedTask;
	}
}
