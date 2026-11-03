# SuperpowerShell Monitoring

This project provides the reusable .NET monitoring boundary for Superpower Shell applications. It targets .NET 8, has no WinUI dependency, and exposes local-file monitoring with optional Sentry delivery.

## Public API

- `MonitoringOptions` holds application identity, local log path, Sentry settings, and shutdown timeout.
- `MonitoringFactory.Create` creates a service with a local file sink and, when configured, a Sentry sink.
- `IMonitoringService` is the application-facing contract for breadcrumbs, messages, exceptions, flushing, and asynchronous disposal.
- `MonitoringRecord` is the sanitized, UTC-timestamped payload passed to sinks.
- `IMonitoringSink` is the extension point for additional destinations.
- `MonitoringLevel` supports `Debug`, `Information`, `Warning`, `Error`, and `Fatal`.

## Use from an application

```csharp
var options = MonitoringOptions.FromEnvironment(
    applicationName: "SuperpowerShell.Component",
    localLogPath: logPath,
    defaultRelease: "superpower-shell-component@1.2.0");

await using var monitoring = MonitoringFactory.Create(options);
monitoring.AddBreadcrumb(
    "component.lifecycle",
    "Component started.",
    properties: new Dictionary<string, string?> { ["mode"] = "interactive" });

try
{
    await RunOperationAsync();
}
catch (Exception exception)
{
    monitoring.CaptureException(exception, "component.run");
    throw;
}
```

Call `FlushAsync` at a lifecycle boundary before disposal. The timeout must be positive; the service shares the timeout across sinks and isolates sink failures. Disposal is asynchronous, best effort, and idempotent. Calls made after disposal are ignored.

Applications should record identifiers, counts, states, and exit codes. They should not record credentials, command arguments, collected output, or other host data. Every record is sanitized before it reaches a sink:

- Categories are whitespace-normalized and limited to 80 characters.
- Messages and exception text have line breaks normalized, common credential patterns redacted, and limits of 2,048 and 16,384 characters respectively.
- Property names are normalized to category format; sensitive property names are replaced with `[redacted]` values, and other values are limited to 512 characters.

## Local file sink

`FileMonitoringSink` converts the supplied path to an absolute path, creates its parent directory, and appends UTF-8 text without a byte-order mark. Records are written by a single background queue and flushed after each line. The format is one space-delimited record per line:

`timestamp level=<level> kind=<breadcrumb|message|exception> category="..." message="..." property="..."`

Values are quoted with backslashes and quotation marks escaped. Exception records add an `exception="..."` field. The local sink is always created by `MonitoringFactory`, so local monitoring remains available even when Sentry is disabled or cannot initialize.

## Sentry configuration

Remote delivery requires both `SentryEnabled` and a non-empty DSN. `MonitoringOptions.FromEnvironment` reads the `SPS_*` variable first and falls back to the matching standard `SENTRY_*` variable:

- `SPS_SENTRY_DSN` / `SENTRY_DSN`
- `SPS_SENTRY_ENABLED` (defaults to `true`)
- `SPS_SENTRY_DEBUG` (defaults to `false`)
- `SPS_SENTRY_ENVIRONMENT` / `SENTRY_ENVIRONMENT` (defaults to `production`)
- `SPS_SENTRY_RELEASE` / `SENTRY_RELEASE` (then `defaultRelease`)
- `SPS_SENTRY_TRACES_SAMPLE_RATE` / `SENTRY_TRACES_SAMPLE_RATE`

Environment values are trimmed. Boolean values must parse as `true` or `false`; invalid values use their defaults. Trace sampling accepts invariant-culture numeric values greater than `0` and less than or equal to `1`; invalid, missing, zero, and negative values disable tracing.

The Sentry sink sets `SendDefaultPii` to `false`, enables global scope mode for desktop use, attaches stack traces, tracks sessions, and limits breadcrumbs to 100. If Sentry initialization throws, the factory records a warning locally and returns a local-only service. Sentry ingestion uses the DSN; `SENTRY_AUTH_TOKEN` is not required by the application and should never be embedded in a build.

## Verification

```powershell
dotnet test ../SuperpowerShell.Monitoring.Tests/SuperpowerShell.Monitoring.Tests.csproj
```

Tests do not send network traffic. They validate fan-out, failure isolation, remote-sink status, asynchronous flush, and sensitive-value redaction.
