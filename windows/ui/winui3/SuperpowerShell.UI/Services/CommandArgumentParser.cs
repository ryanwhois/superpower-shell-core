#nullable enable
using System;
using System.Collections.Generic;
using System.Text;

namespace SuperpowerShell.UI.Services;

/// <summary>Parses literal workbench arguments without shell interpolation or evaluation.</summary>
public static class CommandArgumentParser
{
	/// <summary>
	/// Splits single-line input on unquoted whitespace. Single and double quotes group
	/// values, including empty strings. Double a matching quote to embed it; double-quoted
	/// text also permits backtick-escaped quotes/backticks. Backslashes are always literal,
	/// so Windows and UNC paths can end in a separator without changing quote boundaries.
	/// </summary>
	public static IReadOnlyList<string> Parse(string? rawArguments)
	{
		if (rawArguments is null) return Array.Empty<string>();
		if (rawArguments.IndexOfAny(new[] { '\0', '\r', '\n' }) >= 0)
		{
			throw new InvalidOperationException("Advanced arguments must be entered on one line and cannot contain null characters.");
		}

		var result = new List<string>();
		var token = new StringBuilder();
		var quote = '\0';
		var started = false;
		for (var index = 0; index < rawArguments.Length; index++)
		{
			var character = rawArguments[index];
			if (quote != '\0')
			{
				if (character == quote)
				{
					if (index + 1 < rawArguments.Length && rawArguments[index + 1] == quote)
					{
						token.Append(quote);
						index++;
					}
					else quote = '\0';
				}
				else if (quote == '"' && character == '`' && index + 1 < rawArguments.Length && (rawArguments[index + 1] == '"' || rawArguments[index + 1] == '`'))
				{
					token.Append(rawArguments[++index]);
				}
				else token.Append(character);
				continue;
			}
			if (character == '"' || character == '\'')
			{
				quote = character;
				started = true;
			}
			else if (char.IsWhiteSpace(character))
			{
				if (started)
				{
					result.Add(token.ToString());
					token.Clear();
					started = false;
				}
			}
			else
			{
				token.Append(character);
				started = true;
			}
		}
		if (quote != '\0') throw new InvalidOperationException("Close the open quotation mark before running the command.");
		if (started) result.Add(token.ToString());
		return result;
	}
}
