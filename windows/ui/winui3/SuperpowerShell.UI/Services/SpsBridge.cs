using System.ComponentModel;
using System.Diagnostics;
using System.Text.Json;
using System.Text;
using SuperpowerShell.Monitoring;

namespace SuperpowerShell.UI.Services;

/// <summary>
/// Bridge for invoking the local <c>sps</c> CLI from the UI layer.
/// Encapsulates discovery of the <c>sps</c> script or executable, process creation,
/// argument quoting, and basic monitoring breadcrumbs.
/// </summary>
public sealed class SpsBridge
{
	private readonly IMonitoringService _monitoring;
	private readonly string? _spsScriptPath;
	private readonly string _workingDirectory;
	private readonly bool _usePowerShellScript;
	private readonly string _powerShellExecutable;
	private readonly string _debugLogPath;
	private string? _toolkitRoot;

	private static readonly JsonSerializerOptions JsonOptions = new()
	{
		PropertyNameCaseInsensitive = true
	};

	/// <summary>
	/// Initializes a new instance of <see cref="SpsBridge"/>.
	/// </summary>
	/// <param name="monitoring">Monitoring service for breadcrumbs and diagnostics.</param>
	/// <param name="debugLogPath">Path to the debug log file to read for UI diagnostics.</param>
	public SpsBridge(IMonitoringService monitoring, string debugLogPath)
	{
		ArgumentNullException.ThrowIfNull(monitoring);
		ArgumentException.ThrowIfNullOrWhiteSpace(debugLogPath);

		_monitoring = monitoring;
		_spsScriptPath = ResolveSpsScriptPath();
		_usePowerShellScript = !string.IsNullOrWhiteSpace(_spsScriptPath);
		_powerShellExecutable = ResolvePowerShellExecutable();
		_workingDirectory = ResolveWorkingDirectory();
		_debugLogPath = Path.GetFullPath(debugLogPath);
		_toolkitRoot = Environment.GetEnvironmentVariable("SPS_TOOLKIT_ROOT");
		if (string.IsNullOrWhiteSpace(_toolkitRoot) && _spsScriptPath is not null)
		{
			_toolkitRoot = Directory.GetParent(Path.GetDirectoryName(_spsScriptPath)!)?.Parent?.FullName;
		}
	}

	/// <summary>
	/// Summary describing how <c>sps</c> will be invoked (script path or PATH command).
	/// </summary>
	public string InvocationSummary
	{
		get
		{
			if (_usePowerShellScript && !string.IsNullOrWhiteSpace(_spsScriptPath))
			{
				return _spsScriptPath;
			}

			return "sps command from PATH";
		}
	}

	/// <summary>
	/// Gets the configured debug log path.
	/// </summary>
	public string DebugLogPath => _debugLogPath;

	/// <summary>
	/// Single-line debug summary describing the bridge configuration.
	/// </summary>
	public string DebugSummary => $"Bridge({_powerShellExecutable}) Script={_spsScriptPath ?? "none"} WorkingDir={_workingDirectory}";

	/// <summary>
	/// Retrieves the catalog of commands exposed by the local <c>sps</c> tool.
	/// </summary>
	public async Task<IReadOnlyList<Models.SpsCommand>> GetCommandsAsync(CancellationToken cancellationToken = default)
	{
		var result = await RunSpsCommandAsync(cancellationToken, "list", "--json");
		EnsureSuccess(result);

		var commands = JsonSerializer.Deserialize<List<Models.SpsCommand>>(result.Output, JsonOptions) ?? new List<Models.SpsCommand>();
		_monitoring.AddBreadcrumb(
			"sps.catalog",
			"SPS command catalog loaded.",
			properties: new Dictionary<string, string?> { ["command_count"] = commands.Count.ToString() });
		return commands;
	}

	/// <summary>
	/// Queries the <c>sps status --json</c> output and returns a deserialized status model.
	/// Returns <c>null</c> when the command fails.
	/// </summary>
	public async Task<Models.SpsStatus?> GetStatusAsync(CancellationToken cancellationToken = default)
	{
		var result = await RunSpsCommandAsync(cancellationToken, "status", "--json");
		if (result.ExitCode != 0)
		{
			_monitoring.AddBreadcrumb(
				"sps.status",
				"SPS status request failed.",
				MonitoringLevel.Warning,
				new Dictionary<string, string?> { ["exit_code"] = result.ExitCode.ToString() });
			return null;
		}

		_monitoring.AddBreadcrumb("sps.status", "SPS status loaded.");
		var status = JsonSerializer.Deserialize<Models.SpsStatus>(result.Output, JsonOptions);
		if (!string.IsNullOrWhiteSpace(status?.ToolkitRoot)) _toolkitRoot = status.ToolkitRoot;
		return status;
	}

	/// <summary>
	/// Executes an <c>sps</c> subcommand with supplied parameters and raw arguments.
	/// </summary>
	public async Task<Models.SpsRunResult> RunToolAsync(
		Models.SpsCommand command,
		IDictionary<string, string> parameterValues,
		IReadOnlyList<string> rawArguments,
		CancellationToken cancellationToken = default,
		RunOutput? liveOutput = null)
	{
		var args = CommandInvocationBuilder.Build(command, parameterValues, rawArguments);

		_monitoring.AddBreadcrumb(
			"sps.command",
			"SPS command requested.",
			properties: new Dictionary<string, string?>
			{
				["command"] = command.Name,
				["parameter_count"] = parameterValues.Count.ToString(),
				["raw_argument_count"] = rawArguments.Count.ToString()
			});
		var output = liveOutput ?? new RunOutput();
		if (!command.Name.Equals("map-bluetooth-surface", StringComparison.OrdinalIgnoreCase))
			return await CaptureAsync(cancellationToken, output, false, args.ToArray());

		using var deadline = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
		deadline.CancelAfter(TimeSpan.FromMinutes(2));
		var result = await CaptureAsync(deadline.Token, output, false, args.ToArray());
		if (!result.Cancelled || cancellationToken.IsCancellationRequested) return result;
		return new Models.SpsRunResult {
			ExitCode = 124, CommandLine = result.CommandLine, Output = result.Output,
			Error = (result.Error + Environment.NewLine + "Bluetooth inventory exceeded its two-minute limit. The collector was stopped.").Trim()
		};
	}

	/// <summary>Resolves a catalog script beneath the active toolkit's Windows directory.</summary>
	public string GetCommandPath(Models.SpsCommand command)
	{
		ArgumentNullException.ThrowIfNull(command);
		if (string.IsNullOrWhiteSpace(_toolkitRoot)) throw new InvalidOperationException("The toolkit location is unavailable. Refresh status before opening a script.");
		if (string.IsNullOrWhiteSpace(command.RelativePath) || Path.IsPathRooted(command.RelativePath)) throw new InvalidOperationException("The command has no valid relative script path.");
		var sourceRoot = _toolkitRoot;
		if (!string.IsNullOrWhiteSpace(command.SourceRoot) && !Path.GetFullPath(command.SourceRoot).TrimEnd(Path.DirectorySeparatorChar).Equals(Path.GetFullPath(_toolkitRoot).TrimEnd(Path.DirectorySeparatorChar), StringComparison.OrdinalIgnoreCase))
		{
			var extensionRoot = Environment.GetEnvironmentVariable("SPS_EXTENSION_ROOT");
			if (string.IsNullOrWhiteSpace(extensionRoot) || !Path.IsPathFullyQualified(extensionRoot) || File.Exists(Path.Combine(_toolkitRoot, ".sps-core-distribution")) || !Path.GetFullPath(command.SourceRoot).TrimEnd(Path.DirectorySeparatorChar).Equals(Path.GetFullPath(extensionRoot).TrimEnd(Path.DirectorySeparatorChar), StringComparison.OrdinalIgnoreCase) || !File.Exists(Path.Combine(extensionRoot, "sps-extension.psd1")))
			{
				throw new InvalidOperationException("The command's source extension is no longer enabled. Refresh the catalog.");
			}
			sourceRoot = extensionRoot;
		}
		var root = Path.GetFullPath(Path.Combine(sourceRoot, "windows")) + Path.DirectorySeparatorChar;
		var path = Path.GetFullPath(Path.Combine(root, command.RelativePath));
		if (!path.StartsWith(root, StringComparison.OrdinalIgnoreCase) || !path.EndsWith(".ps1", StringComparison.OrdinalIgnoreCase) || !File.Exists(path))
		{
			throw new InvalidOperationException("The command script could not be found inside the active toolkit.");
		}
		return path;
	}

	/// <summary>
	/// Reads the last <paramref name="lineCount"/> lines from the configured debug log file.
	/// </summary>
	public async Task<IReadOnlyList<string>> GetDebugTailAsync(int lineCount, CancellationToken cancellationToken = default)
	{
		if (lineCount <= 0 || !File.Exists(_debugLogPath))
		{
			return Array.Empty<string>();
		}

		await using var stream = new FileStream(
			_debugLogPath,
			FileMode.Open,
			FileAccess.Read,
			FileShare.ReadWrite | FileShare.Delete,
			bufferSize: 4096,
			useAsync: true);
		// Bound both I/O and memory even when a log is huge or continuously growing.
		const int maximumTailBytes = 256 * 1024;
		var length = (int)Math.Min(stream.Length, maximumTailBytes);
		var truncated = stream.Length > length;
		stream.Seek(-length, SeekOrigin.End);
		var bytes = new byte[length];
		var read = await stream.ReadAtLeastAsync(bytes, length, throwOnEndOfStream: false, cancellationToken);
		var tail = Encoding.UTF8.GetString(bytes, 0, read);
		if (truncated)
		{
			var firstNewline = tail.IndexOf('\n');
			tail = firstNewline < 0 ? string.Empty : tail[(firstNewline + 1)..];
		}
		using var reader = new StringReader(tail);
		var lines = new Queue<string>();
		while (reader.ReadLine() is { } line)
		{
			lines.Enqueue(line);
			if (lines.Count > lineCount) lines.Dequeue();
		}
		return lines.ToArray();
	}

	/// <summary>
	/// Runs the <c>sps</c> command (or the discovered script) and collects the output.
	/// </summary>
	private Task<Models.SpsRunResult> RunSpsCommandAsync(CancellationToken cancellationToken, params string[] commandArguments)
		=> CaptureAsync(cancellationToken, new RunOutput(16 * 1024 * 1024), true, commandArguments);

	private async Task<Models.SpsRunResult> CaptureAsync(CancellationToken cancellationToken, RunOutput capture, bool requireComplete, string[] commandArguments)
	{
		cancellationToken.ThrowIfCancellationRequested();
		using var process = CreateProcess(commandArguments);
		var commandLine = BuildCommandLine(commandArguments);
		var commandName = commandArguments.FirstOrDefault() ?? "unknown";
		_monitoring.AddBreadcrumb(
			"process.lifecycle",
			"SPS process starting.",
			properties: new Dictionary<string, string?> { ["command"] = commandName });

		try
		{
			process.Start();
		}
		catch (Win32Exception ex)
		{
			_monitoring.AddBreadcrumb(
				"process.lifecycle",
				"SPS process failed to start.",
				MonitoringLevel.Error,
				new Dictionary<string, string?> { ["command"] = commandName });
			throw new InvalidOperationException($"Failed to start '{process.StartInfo.FileName}'. Verify that the launch command is available.", ex);
		}

		process.StandardInput?.Close();

		// Readers must outlive cancellation so the killed child can close its pipes cleanly.
		var outputTask = capture.Standard.DrainAsync(process.StandardOutput);
		var errorTask = capture.Diagnostic.DrainAsync(process.StandardError);
		try
		{
			await Task.WhenAll(process.WaitForExitAsync(cancellationToken), outputTask, errorTask).WaitAsync(cancellationToken);
		}
		catch (OperationCanceledException)
		{
			_monitoring.AddBreadcrumb(
				"process.lifecycle",
				"SPS process cancellation requested.",
				MonitoringLevel.Warning,
				new Dictionary<string, string?> { ["command"] = commandName });
			try
			{
				process.Kill(entireProcessTree: true);
			}
			catch
			{
			}
			var cleanup = Task.WhenAll(process.WaitForExitAsync(CancellationToken.None), outputTask, errorTask);
			try
			{
				await cleanup.WaitAsync(TimeSpan.FromSeconds(5));
			}
			catch (Exception ex) when (ex is TimeoutException or IOException or InvalidOperationException)
			{
				_monitoring.AddBreadcrumb("process.lifecycle", "SPS cancellation cleanup did not complete within its deadline.", MonitoringLevel.Warning);
				// Observe any later read failure when process disposal closes the streams.
				_ = cleanup.ContinueWith(task => _ = task.Exception, TaskContinuationOptions.OnlyOnFaulted);
			}

			if (requireComplete) throw;
			return new Models.SpsRunResult { Cancelled = true, ExitCode = -1, Output = capture.Output, Error = capture.Error, CommandLine = commandLine };
		}

		if (requireComplete && capture.Standard.Truncated) throw new InvalidDataException("SPS metadata exceeded the response limit.");
		var output = capture.Output;
		var error = capture.Error;
		_monitoring.AddBreadcrumb(
			"process.lifecycle",
			"SPS process exited.",
			process.ExitCode == 0 ? MonitoringLevel.Information : MonitoringLevel.Warning,
			new Dictionary<string, string?>
			{
				["command"] = commandName,
				["exit_code"] = process.ExitCode.ToString()
			});
		return new Models.SpsRunResult
		{
			ExitCode = process.ExitCode,
			Output = output?.TrimEnd() ?? string.Empty,
			Error = error?.TrimEnd() ?? string.Empty,
			CommandLine = commandLine
		};
	}

	/// <summary>
	/// Create a configured <see cref="Process"/> for the requested command arguments.
	/// </summary>
	private Process CreateProcess(string[] commandArguments)
	{
		var process = new Process();
		var startInfo = process.StartInfo;
		startInfo.UseShellExecute = false;
		startInfo.Environment["SPS_WORKBENCH_OUTPUT"] = "1";
		startInfo.CreateNoWindow = true;
		startInfo.RedirectStandardInput = true;
		startInfo.RedirectStandardOutput = true;
		startInfo.RedirectStandardError = true;
		startInfo.WorkingDirectory = _workingDirectory;

		if (_usePowerShellScript && !string.IsNullOrWhiteSpace(_spsScriptPath))
		{
			startInfo.FileName = _powerShellExecutable;
			startInfo.StandardOutputEncoding = Encoding.UTF8;
			startInfo.StandardErrorEncoding = Encoding.UTF8;
			startInfo.Environment["NO_COLOR"] = "1";
			startInfo.ArgumentList.Add("-NoProfile");
			startInfo.ArgumentList.Add("-NoLogo");
			startInfo.ArgumentList.Add("-NonInteractive");
			startInfo.ArgumentList.Add("-ExecutionPolicy");
			startInfo.ArgumentList.Add("Bypass");
			startInfo.ArgumentList.Add("-OutputFormat");
			startInfo.ArgumentList.Add("Text");
			// -File rewrites parameter-looking values such as "-Enabled:$false" before
			// the script sees them. A fixed launcher restores JSON string tokens instead;
			// operator text and paths never become executable PowerShell source.
			const string launcher =
				"[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); " +
				"if ($PSStyle) { $PSStyle.OutputRendering = 'PlainText' }; " +
				"$invocation = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:SPS_UI_INVOCATION_DATA)) | ConvertFrom-Json; " +
				"Remove-Item Env:SPS_UI_INVOCATION_DATA; [string[]]$invocationArguments = $invocation.Arguments; " +
				"$global:LASTEXITCODE = 0; try { & $invocation.Script @invocationArguments; $invocationSucceeded = $?; " +
				"if ($invocationSucceeded) { exit 0 }; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; exit 1 " +
				"} catch { Write-Error -ErrorRecord $_ -ErrorAction Continue; exit 1 }";
			var payload = JsonSerializer.Serialize(new { Script = _spsScriptPath, Arguments = commandArguments });
			startInfo.Environment["SPS_UI_INVOCATION_DATA"] = Convert.ToBase64String(Encoding.UTF8.GetBytes(payload));
			startInfo.ArgumentList.Add("-EncodedCommand");
			startInfo.ArgumentList.Add(Convert.ToBase64String(Encoding.Unicode.GetBytes(launcher)));
		}
		else
		{
			startInfo.FileName = "sps";
			foreach (var arg in commandArguments)
			{
				startInfo.ArgumentList.Add(arg);
			}
		}

		return process;
	}

	/// <summary>
	/// Throws an <see cref="InvalidOperationException"/> when the run result exit code is non-zero.
	/// </summary>
	private static void EnsureSuccess(Models.SpsRunResult result)
	{
		if (result.ExitCode != 0)
		{
			throw new InvalidOperationException(
				$"sps returned exit code {result.ExitCode}. Review the local error output and monitoring log for details.");
		}
	}

	/// <summary>
	/// Resolves a sensible working directory when running the discovered PowerShell script.
	/// </summary>
	private string ResolveWorkingDirectory()
	{
		if (_usePowerShellScript && !string.IsNullOrWhiteSpace(_spsScriptPath))
		{
			var scriptDirectory = Path.GetDirectoryName(_spsScriptPath);
			if (scriptDirectory is null)
			{
				return Environment.CurrentDirectory;
			}

			var cliDirectory = Path.GetFullPath(scriptDirectory);
			var windowsDirectory = Directory.GetParent(cliDirectory);
			return windowsDirectory?.FullName ?? Environment.CurrentDirectory;
		}

		return Environment.CurrentDirectory;
	}

	/// <summary>
	/// Resolves the PowerShell executable to use, honoring environment override and PATH.
	/// </summary>
	private static string ResolvePowerShellExecutable()
	{
		var environmentValue = Environment.GetEnvironmentVariable("SPS_UI_POWERSHELL_EXE");
		if (!string.IsNullOrWhiteSpace(environmentValue) && File.Exists(environmentValue))
		{
			return environmentValue;
		}

		var candidates = new[] { "pwsh", "pwsh.exe" };
		foreach (var candidate in candidates)
		{
			if (ExistsInPath(candidate))
			{
				return candidate;
			}
		}

		return candidates.First();
	}

	/// <summary>
	/// Attempts to locate a packaged <c>sps.ps1</c> script using environment overrides,
	/// toolkit root, or by walking up from the application base directory.
	/// </summary>
	private static string? ResolveSpsScriptPath()
	{
		var explicitPath = Environment.GetEnvironmentVariable("SPS_UI_SPS_SCRIPT");
		if (!string.IsNullOrWhiteSpace(explicitPath) && File.Exists(explicitPath))
		{
			return Path.GetFullPath(explicitPath);
		}

		var toolkitRoot = Environment.GetEnvironmentVariable("SPS_TOOLKIT_ROOT");
		if (!string.IsNullOrWhiteSpace(toolkitRoot))
		{
			var candidate = Path.Combine(toolkitRoot, "windows", "cli", "sps.ps1");
			if (File.Exists(candidate))
			{
				return Path.GetFullPath(candidate);
			}
		}

		var baseDirectory = AppContext.BaseDirectory;
		var current = new DirectoryInfo(baseDirectory);
		for (var index = 0; index < 12 && current != null; index++)
		{
			var candidate = Path.Combine(current.FullName, "windows", "cli", "sps.ps1");
			if (File.Exists(candidate))
			{
				return Path.GetFullPath(candidate);
			}

			if (current.Parent == null)
			{
				break;
			}

			current = current.Parent;
		}

		return null;
	}

	/// <summary>
	/// Checks whether a file exists in the system PATH (or as an absolute path).
	/// </summary>
	private static bool ExistsInPath(string fileName)
	{
		if (Path.IsPathRooted(fileName) && File.Exists(fileName))
		{
			return true;
		}

		var envPath = Environment.GetEnvironmentVariable("PATH");
		if (string.IsNullOrWhiteSpace(envPath))
		{
			return false;
		}

		var paths = envPath.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
		return paths.Any(
			p => File.Exists(Path.Combine(p, fileName)) ||
				 File.Exists(Path.Combine(p, $"{fileName}.exe")));
	}

	/// <summary>
	/// Builds a single-line command string for logging/diagnostics.
	/// </summary>
	private string BuildCommandLine(IEnumerable<string> commandArguments)
	{
		return CommandInvocationBuilder.FormatPowerShell(commandArguments.ToArray());
	}

}
