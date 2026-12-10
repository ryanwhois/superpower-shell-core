#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;

namespace SuperpowerShell.UI.Models;

public sealed class SpsCommand
{
	private List<string> _parameters = new();
	private List<SpsParameter> _parameterDetails = new();

	public string Name { get; set; } = string.Empty;

	/// <summary>Operator-facing title. Name remains the stable PowerShell identifier.</summary>
	public string DisplayTitle => TitleFor(Name);
	public string CategoryTitle => FormatWords(Category);

	private static readonly Dictionary<string, string> Titles = new(StringComparer.OrdinalIgnoreCase)
	{
		["assert-task-baseline"] = "Check Scheduled Tasks Against a Baseline",
		["audit-dns-client"] = "Review DNS Client Settings",
		["audit-filesystem-permissions"] = "Review File System Permissions",
		["audit-service-startup-posture"] = "Review Service Startup Settings",
		["aws-ec2-inventory"] = "List AWS EC2 Instances",
		["aws-iam-user-audit"] = "Review AWS IAM Users",
		["aws-s3-bucket-audit"] = "Review AWS S3 Buckets",
		["cloud-inventory-suite"] = "Collect Cloud Inventory",
		["collect-host-facts"] = "Collect Computer Details",
		["get-system-info"] = "View System Information",
		["invest-installed-programs"] = "Investigate Installed Programs",
		["map-bluetooth-surface"] = "List Local Bluetooth Devices",
		["run-windows-quick-triage"] = "Run a Windows Investigation",
		["sysclean-report"] = "Create a System Cleanup Report"
	};

	public static string TitleFor(string name) =>
		Titles.TryGetValue(name, out var title) ? title : FormatWords(name);

	public static string FormatWords(string value)
	{
		var words = value.Split(new[] { '-', '_', ' ' }, StringSplitOptions.RemoveEmptyEntries);
		return string.Join(" ", words.Select(word => word.ToLowerInvariant() switch
		{
			"ad" or "aws" or "cpu" or "dns" or "ec2" or "gcp" or "gpu" or "http" or "iam" or "ip" or "os" or "php" or "s3" or "sps" or "tls" or "vm" or "vpn" => word.ToUpperInvariant(),
			"vms" => "VMs",
			"bitlocker" => "BitLocker",
			"appdata" => "AppData",
			"filesystem" => "File System",
			"by" or "for" or "of" or "to" => word.ToLowerInvariant(),
			_ => char.ToUpperInvariant(word[0]) + word.Substring(1)
		}));
	}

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
	public override string ToString() => string.IsNullOrWhiteSpace(Category) ? DisplayTitle : $"{DisplayTitle}, {CategoryTitle}";
}
