#nullable enable
using System.Collections.Generic;

namespace SuperpowerShell.UI.Models;

/// <summary>Static script metadata for guided inputs; default expressions are display text only.</summary>
public sealed class SpsParameter
{
	private List<string> _validateSet = new();

	public string Name { get; set; } = string.Empty;
	public List<string> ParameterSets { get; set; } = new();
	public List<string> RequiredInSets { get; set; } = new();
	public bool IsArray { get; set; }
	public string FileExtension { get; set; } = string.Empty;
	public string PathKind { get; set; } = string.Empty;
	public string TypeName { get; set; } = "object";
	public bool IsSwitch { get; set; }
	public bool IsMandatory { get; set; }
	public string Description { get; set; } = string.Empty;
	public string DefaultValue { get; set; } = string.Empty;
	public List<string> ValidateSet
	{
		get => _validateSet;
		set => _validateSet = value ?? new List<string>();
	}
}
