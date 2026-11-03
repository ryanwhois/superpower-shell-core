using System;
using System.Diagnostics;
using System.IO;
using SuperpowerShell.Monitoring;

namespace SuperpowerShell.UI.Services;

/// <summary>
/// Provides monitoring configuration values for the UI process.
///</summary>
internal static class UiMonitoringConfiguration
{
	private const string LogFileName = "superpowershell-ui-debug.log";

	/// <summary>
	/// Path to the directory where UI logs are stored (LocalApplicationData\SuperpowerShell\ui).
	/// </summary>
	public static string LogDirectoryPath =>
		Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SuperpowerShell", "ui");

	/// <summary>
	/// Full path to the local log file for the UI.
	/// </summary>
	public static string LogPath => Path.Combine(LogDirectoryPath, LogFileName);

	public static MonitoringOptions CreateOptions()
	{
		// Ensure the log directory exists before creating options that may write to disk.
		try
		{
			Directory.CreateDirectory(LogDirectoryPath);
		}
		catch
		{
			// If directory creation fails, options can still be created — logging will fall back.
		}

		return MonitoringOptions.FromEnvironment(
			applicationName: "SuperpowerShell.UI",
			localLogPath: LogPath,
			defaultRelease: ResolveRelease(),
			defaultEnvironment: Debugger.IsAttached ? "development" : "production");
	}

	private static string? ResolveRelease()
	{
		// Walk up the directory tree starting from the app base directory looking for a VERSION file.
		var current = new DirectoryInfo(AppContext.BaseDirectory);
		for (var index = 0; index < 12 && current != null; index++)
		{
			var versionPath = Path.Combine(current.FullName, "VERSION");
			if (File.Exists(versionPath))
			{
				var version = File.ReadAllText(versionPath).Trim();
				return string.IsNullOrWhiteSpace(version) ? null : $"superpower-shell-ui@{version}";
			}

			current = current.Parent;
		}

		return null;
	}
}
