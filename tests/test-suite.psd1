@{
	SchemaVersion = 1
	Deterministic = @(
		@{ Name = 'Windows security baseline'; Path = 'test-system-security-baseline.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Committed candidate packaging'; Path = 'test-package-candidate.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Scoped cloud inventory'; Path = 'test-cloud-scope.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Typed software cleanup'; Path = 'test-typed-software-cleanup.ps1'; TimeoutSeconds = 90 },
		@{ Name = 'Saved investigation comparison'; Path = 'test-investigation-comparison.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Backup correctness'; Path = 'test-backup-correctness.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Local investigation'; Path = 'test-local-investigation.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Integration repair fixtures'; Path = 'test-integration-repairs.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'GUID and random data generators'; Path = 'test-generators.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Suite manifest'; Path = 'test-suite-manifest.ps1'; TimeoutSeconds = 30 },
		@{ Name = 'Repository conventions'; Path = 'test-repository-conventions.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'All Windows command contracts'; Path = 'test-command-contracts.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Website PHP usage detection'; Path = 'test-website-php-usage.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Shared tool runtime'; Path = 'test-tool-runtime-contracts.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Fixture-backed transformations'; Path = 'test-data-transformations.ps1'; TimeoutSeconds = 180 },
		@{ Name = 'Release and packaging contracts'; Path = 'test-release-contracts.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Public release boundary'; Path = 'test-public-release-boundary.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Private source extension boundary'; Path = 'test-source-extension.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'WinUI layout and input contracts'; Path = 'test-winui-layout.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Command workbench behavior'; Path = 'test-command-workbench.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'SPS CLI'; Path = 'test-sps-cli.ps1'; TimeoutSeconds = 180 },
		@{ Name = 'Sps progress'; Path = 'test-sps-progress.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Canonical disclaimer'; Path = 'test-disclaimer-consistency.ps1'; TimeoutSeconds = 30 },
		@{ Name = 'Documentation portal'; Path = 'test-documentation-portal.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Windows security static contracts'; Path = 'test-windows-security-toolkit.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Linux security static contracts'; Path = 'test-linux-security-toolkit.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Windows management fixtures'; Path = 'test-windows-management-tooling.ps1'; TimeoutSeconds = 180 },
		@{ Name = 'Windows performance static contracts'; Path = 'test-windows-performance-workflow.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'Peripheral safety'; Path = 'test-peripheral-support.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Bluetooth reset safety'; Path = 'test-bluetooth-adapter-reset.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'Installer simulation'; Path = 'test-installer-simulation.ps1'; TimeoutSeconds = 120 },
		@{ Name = 'New-functionality regressions'; Path = 'test-new-functionality.ps1'; TimeoutSeconds = 60 },
		@{ Name = 'WinUI monitoring library'; Path = 'test-monitoring-library.ps1'; TimeoutSeconds = 360 }
	)
	Environment = @(
		@{ Name = 'Network suite'; Path = 'test-network-suite.ps1'; TimeoutSeconds = 300; Requires = 'Network connectivity and Windows networking commands' },
		@{ Name = 'HTTP endpoints'; Path = 'test-http-endpoints.ps1'; TimeoutSeconds = 180; Requires = 'Outbound HTTPS connectivity' },
		@{ Name = 'Bandwidth monitor'; Path = 'test-bandwidth-monitor.ps1'; TimeoutSeconds = 180; Requires = 'An active Windows network interface' },
		@{ Name = 'System audit'; Path = 'test-system-audit.ps1'; TimeoutSeconds = 300; Requires = 'Windows inventory providers' },
		@{ Name = 'Software package investigation'; Path = 'test-software-package-investigation.ps1'; TimeoutSeconds = 600; Requires = 'Installed package managers and Windows inventory providers' }
	)
	Package = @(
		@{ Name = 'Standalone tools package'; Path = 'test-standalone-tools.ps1'; TimeoutSeconds = 900; Requires = 'A package ZIP or pinned PowerShell archive' }
	)
	Samples = @(
		@{ Name = 'Test authoring sample'; Path = 'sample-test.ps1' },
		@{ Name = 'Sps console demonstration'; Path = 'test-sps-console-demo.ps1' }
	)
	Orchestrators = @(
		@{ Name = 'Complete suite runner'; Path = 'test-all.ps1' },
		@{ Name = 'CI smoke runner'; Path = 'test-ci-smoke.ps1' }
	)
}
