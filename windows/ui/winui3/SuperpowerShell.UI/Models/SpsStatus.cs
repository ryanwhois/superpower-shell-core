namespace SuperpowerShell.UI.Models
{
	/// <summary>
	/// Represents the current status information for SuperpowerShell.
	/// Contains version, installation roots and simple metrics.
	/// </summary>
	public sealed class SpsStatus
	{
		/// <summary>Current installed version string, if known.</summary>
		public string? Version { get; set; }

		/// <summary>Information about update availability and details.</summary>
		public SpsUpdateStatus? Update { get; set; }

		/// <summary>Root path for the toolkit installation, if available.</summary>
		public string? ToolkitRoot { get; set; }

		/// <summary>Root path for modules installation, if available.</summary>
		public string? ModuleRoot { get; set; }

		/// <summary>Optional cached count of commands discovered.</summary>
		public int? CommandCount { get; set; }

		/// <summary>Optional cached count of categories discovered.</summary>
		public int? CategoryCount { get; set; }
	}

	/// <summary>
	/// Details about update checks and the latest known upstream version.
	/// </summary>
	public sealed class SpsUpdateStatus
	{
		/// <summary>State of update check (for example: "Idle", "Checking", "Failed").</summary>
		public string? State { get; set; }

		/// <summary>True if a newer version is available.</summary>
		public bool UpdateAvailable { get; set; }

		/// <summary>Latest version string reported by the update source, if known.</summary>
		public string? LatestVersion { get; set; }

		/// <summary>Human readable message from the update check (errors, notes, etc.).</summary>
		public string? Message { get; set; }

		/// <summary>Timestamp (string) when the update check was last performed.</summary>
		public string? CheckedAt { get; set; }
	}
}
