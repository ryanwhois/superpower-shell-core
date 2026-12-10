namespace SuperpowerShell.UI.Models;

/// <summary>
/// Represents the result of running a SuperpowerShell command.
/// Immutable record-like type containing exit code, captured output, error and the command line.
/// </summary>
public sealed class SpsRunResult
{
	/// <summary>
	/// The process exit code. By convention 0 indicates success.
	/// </summary>
	public bool Cancelled { get; init; }

	public int ExitCode { get; init; }

	/// <summary>
	/// Returns true when <see cref="ExitCode"/> equals zero.
	/// </summary>
	public bool Success => ExitCode == 0;

	/// <summary>
	/// Standard output captured from the process. Never null.
	/// </summary>
	public string Output { get; init; } = string.Empty;

	/// <summary>
	/// Standard error captured from the process. Never null.
	/// </summary>
	public string Error { get; init; } = string.Empty;

	/// <summary>
	/// The full command line that was executed. Never null.
	/// </summary>
	public string CommandLine { get; init; } = string.Empty;

	/// <summary>
	/// Returns a short single-line representation of the run result.
	/// </summary>
	public override string ToString()
		=> $"ExitCode={ExitCode}, Success={Success}, CommandLine={CommandLine}";
}
