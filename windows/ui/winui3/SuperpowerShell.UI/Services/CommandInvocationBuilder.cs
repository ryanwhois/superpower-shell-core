#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using SuperpowerShell.UI.Models;

namespace SuperpowerShell.UI.Services;

/// <summary>Builds the same literal argument tokens for execution and operator preview.</summary>
public static class CommandInvocationBuilder
{
	/// <summary>
	/// Converts explicitly supplied guided values to CLI tokens. Missing keys keep script
	/// defaults; supplied empty strings and whitespace are preserved. Advanced arguments
	/// defer required-parameter binding to PowerShell, which understands aliases and positions.
	/// </summary>
	public static IReadOnlyList<string> Build(
		SpsCommand command,
		IDictionary<string, string> parameterValues,
		IReadOnlyList<string> rawArguments)
	{
		ArgumentNullException.ThrowIfNull(command);
		ArgumentException.ThrowIfNullOrWhiteSpace(command.Name);
		ArgumentNullException.ThrowIfNull(parameterValues);
		ArgumentNullException.ThrowIfNull(rawArguments);

		var values = new Dictionary<string, string>(parameterValues, StringComparer.OrdinalIgnoreCase);
		var metadata = command.ParameterDetails.ToDictionary(parameter => parameter.Name, StringComparer.OrdinalIgnoreCase);
		if (rawArguments.Count == 0)
		{
			var setOptions = command.ParameterDetails.SelectMany(p => p.ParameterSets).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
			var selected = command.ParameterDetails.Where(p => values.ContainsKey(p.Name) && p.ParameterSets.Count > 0).ToArray();
			if (selected.Length > 0 && !setOptions.Any(set => selected.All(p => p.ParameterSets.Contains(set, StringComparer.OrdinalIgnoreCase)) &&
				command.ParameterDetails.Where(p => p.RequiredInSets.Contains(set, StringComparer.OrdinalIgnoreCase)).All(p => values.ContainsKey(p.Name))))
				throw new InvalidOperationException("The selected fields must satisfy one parameter set. Check the set and required-field labels.");
			var missing = command.ParameterDetails.Where(parameter => parameter.IsMandatory && !values.ContainsKey(parameter.Name)).Select(parameter => $"-{parameter.Name}").ToArray();
			if (missing.Length > 0)
			{
				throw new InvalidOperationException($"Provide required parameters: {string.Join(", ", missing)}.");
			}
		}

		var arguments = new List<string> { command.Name };
		foreach (var entry in values)
		{
			if (string.IsNullOrWhiteSpace(entry.Key) || entry.Key.Any(character => !char.IsLetterOrDigit(character) && character != '_'))
			{
				throw new InvalidOperationException("A parameter name contains unsupported characters.");
			}

			metadata.TryGetValue(entry.Key, out var parameter);
			var value = entry.Value ?? string.Empty;
			if (value.Contains('\0'))
			{
				throw new InvalidOperationException($"-{entry.Key} cannot contain a null character.");
			}
			var isCommonSwitch = command.SupportsShouldProcess && (entry.Key.Equals("WhatIf", StringComparison.OrdinalIgnoreCase) || entry.Key.Equals("Confirm", StringComparison.OrdinalIgnoreCase));
			if (parameter?.IsSwitch == true || isCommonSwitch)
			{
				if (!bool.TryParse(value.Trim(), out var enabled))
				{
					throw new InvalidOperationException($"-{entry.Key} must be true or false.");
				}
				arguments.Add($"-{entry.Key}:${enabled.ToString().ToLowerInvariant()}");
				continue;
			}
			if (parameter?.IsArray == true)
			{
				foreach (var item in value.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n'))
				{
					if (parameter.ValidateSet.Count > 0 && !parameter.ValidateSet.Contains(item, StringComparer.OrdinalIgnoreCase)) throw new InvalidOperationException($"Invalid value for -{entry.Key}: {item}");
					arguments.Add($"-{entry.Key}");
					arguments.Add(item);
				}
				continue;
			}
			if (parameter is { ValidateSet.Count: > 0 } && !parameter.ValidateSet.Contains(value, StringComparer.OrdinalIgnoreCase))
			{
				throw new InvalidOperationException($"-{entry.Key} must be one of: {string.Join(", ", parameter.ValidateSet)}.");
			}
			arguments.Add($"-{entry.Key}");
			arguments.Add(value);
		}
		arguments.AddRange(rawArguments);
		return arguments;
	}

	/// <summary>Formats tokens as literal PowerShell strings without expanding variables or expressions.</summary>
	public static string FormatPowerShell(IReadOnlyList<string> arguments)
	{
		ArgumentNullException.ThrowIfNull(arguments);
		return "sps " + string.Join(" ", arguments.Select(value => "'" + value.Replace("'", "''") + "'"));
	}
}
