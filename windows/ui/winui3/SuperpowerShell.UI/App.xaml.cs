using Microsoft.UI.Xaml;
using System.Diagnostics;
using SuperpowerShell.Monitoring;
using SuperpowerShell.UI.Services;
using Windows.Graphics;

namespace SuperpowerShell.UI;

public sealed partial class App : Application
{
	private readonly IMonitoringService _monitoring;
	private Window? _window;

	public App()
	{
		_monitoring = MonitoringFactory.Create(UiMonitoringConfiguration.CreateOptions());
		this.InitializeComponent();
		this.UnhandledException += App_UnhandledException;
		AppDomain.CurrentDomain.UnhandledException += CurrentDomain_UnhandledException;
		TaskScheduler.UnobservedTaskException += TaskScheduler_UnobservedTaskException;
	}

	protected override void OnLaunched(LaunchActivatedEventArgs args)
	{
		_monitoring.AddBreadcrumb(
			"app.lifecycle",
			"Application launched.",
			properties: new Dictionary<string, string?>
			{
				["has_arguments"] = (!string.IsNullOrWhiteSpace(args.Arguments)).ToString(),
				["sentry_enabled"] = _monitoring.IsRemoteEnabled.ToString()
			});

		_window = new MainWindow(_monitoring, UiMonitoringConfiguration.LogPath);
		_window.Closed += Window_Closed;
		_window.AppWindow.SetIcon(System.IO.Path.Combine(AppContext.BaseDirectory, "Assets", "Sps.ico"));
		_window.Activate();

		_window.AppWindow.Resize(new SizeInt32(1320, 860));
	}

	private void App_UnhandledException(object sender, Microsoft.UI.Xaml.UnhandledExceptionEventArgs e)
	{
		_monitoring.CaptureException(e.Exception, "winui.unhandled", MonitoringLevel.Fatal);
		e.Handled = false;
		Debug.WriteLine("Unhandled WinUI exception");
		Debug.WriteLine(e.Exception);
	}

	private void CurrentDomain_UnhandledException(object sender, System.UnhandledExceptionEventArgs e)
	{
		if (e.ExceptionObject is Exception exception)
		{
			_monitoring.CaptureException(exception, "app-domain.unhandled", MonitoringLevel.Fatal);
			return;
		}

		_monitoring.CaptureMessage(
			"exception",
			"The application domain reported a non-Exception unhandled failure.",
			MonitoringLevel.Fatal);
	}

	private void TaskScheduler_UnobservedTaskException(object? sender, UnobservedTaskExceptionEventArgs e)
	{
		_monitoring.CaptureException(e.Exception, "task.unobserved");
	}

	private async void Window_Closed(object sender, WindowEventArgs args)
	{
		_monitoring.AddBreadcrumb("app.lifecycle", "Application window closed.");
		await _monitoring.FlushAsync(TimeSpan.FromSeconds(2));
		await _monitoring.DisposeAsync();
	}
}
