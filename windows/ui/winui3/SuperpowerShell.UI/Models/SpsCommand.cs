#nullable enable
using System.Collections.Generic;

namespace SuperpowerShell.UI.Models;

public sealed class SpsCommand
{
	private List<string> _parameters = new();
	private List<SpsParameter> _parameterDetails = new();

	public string Name { get; set; } = string.Empty;

	public string Category { get; set; } = string.Empty;

	public string Synopsis { get; set; } = string.Empty;

	public string RelativePath { get; set; } = string.Empty;

	public string Source { get; set; } = "core";

	public string SourceRoot { get; set; } = string.Empty;

	public bool SupportsShouldProcess { get; set; }

	public List<SpsParameter> ParameterDetails
	{
		get => _parameterDetails;
		set => _parameterDetails = value ?? new List<SpsParameter>();
	}

	public List<string> Parameters
	{
		get => _parameters;
		set => _parameters = value ?? new List<string>();
	}

	/// <summary>Provides a meaningful fallback name for native list accessibility.</summary>
	public override string ToString() => string.IsNullOrWhiteSpace(Category) ? Name : $"{Category}/{Name}";
}
