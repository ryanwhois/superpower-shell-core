# Windows Peripheral Support Module

Read-only diagnostics and guarded repair tools for keyboards, mice, HID devices,
USB peripherals, Bluetooth devices, audio endpoints, cameras, monitors, printers,
ports, biometrics, and Windows portable devices. The commands share the reusable
`SuperpowerShell.Peripherals` module so inventory, problem-code classification,
event interpretation, and safety rules remain consistent across SPS and direct
PowerShell use.

## Tools

| Tool | Purpose | State Change | Outputs |
| --- | --- | --- | --- |
| `get-peripheral-diagnostics.ps1` | Correlate PnP state, Configuration Manager codes, driver metadata, Windows services, and recent failure events. | None; elevation is not required. | JSON report, device CSV, and optional report object. |
| `repair-peripheral-device.ps1` | Reset or enable one exact peripheral, rescan hardware, or recover the HID service. | Explicit, elevated, and protected by `WhatIf`/`Confirm`. | Console status and optional result object. |
| `SuperpowerShell.Peripherals.psd1` | Importable module for other package scripts and advanced PowerShell workflows. | Exported repair function uses `ShouldProcess`. | Normalized objects. |

## Start With Diagnostics

Run the default inventory and inspect the generated artifacts under `output/`:

```powershell
sps get-peripheral-diagnostics
```

Collect a week of event evidence for keyboard, mouse, and HID devices:

```powershell
sps get-peripheral-diagnostics `
    -Class Keyboard,Mouse,HIDClass,USB,USBDevice `
    -EventLookbackHours 168 `
    -PassThru
```

Include disconnected historical devices when Windows currently cannot see the
peripheral:

```powershell
sps get-peripheral-diagnostics -IncludeDisconnected
```

The JSON report contains:

- Normalized device health and Configuration Manager problem codes.
- Driver provider, version, date, manufacturer, and service metadata.
- Recent Kernel-PnP, DriverFrameworks, HID, USB, and Bluetooth events.
- State for `PlugPlay`, `DeviceAssociationService`, `hidserv`, and `bthserv`.
- Prioritized findings with bounded repair recommendations.

Treat these artifacts as sensitive host inventory and do not commit them.

## Preview Repairs

Copy an exact `InstanceId` from the diagnostic report. Always preview first:

```powershell
sps repair-peripheral-device `
    -Action ResetDevice `
    -InstanceId 'HID\VID_1234&PID_5678\1' `
    -WhatIf
```

Run the reviewed action from an elevated PowerShell session:

```powershell
sps repair-peripheral-device `
    -Action ResetDevice `
    -InstanceId 'HID\VID_1234&PID_5678\1' `
    -Confirm:$false `
    -PassThru
```

Other bounded actions are:

```powershell
sps repair-peripheral-device -Action EnableDevice -InstanceId 'HID\...' -WhatIf
sps repair-peripheral-device -Action RescanDevices -WhatIf
sps repair-peripheral-device -Action RestartHidService -WhatIf
```

## Safety Boundaries

- Repairs require an exact device ID; wildcard or class-wide reset is not supported.
- Device disable is followed by an enable attempt from a `finally` block.
- USB root hubs, generic hubs, composite infrastructure, and host controllers are rejected.
- Resetting the last healthy keyboard or mouse is rejected unless
  `-AllowSoleInputDevice` is explicitly provided. Keep another input method or
  remote session available before using that override.
- Hardware rescan does not uninstall drivers or remove devices.
- HID service recovery does not stop or restart the core Plug and Play service.
- The toolkit does not automatically change USB selective-suspend policy,
  uninstall drivers, or alter vendor software.

Bluetooth adapter failures can also use the dedicated
[`reset-bluetooth-adapter.ps1`](../bluetooth/reset-bluetooth-adapter.ps1) command,
which identifies physical Bluetooth radios separately from paired endpoints.

## Reusable Module

Import the module directly when composing another package workflow:

```powershell
Import-Module ./windows/peripherals/SuperpowerShell.Peripherals.psd1

$devices = Get-SpsPeripheralDevice -Class Keyboard,Mouse -IncludeDeviceProperties
$events = Get-SpsPeripheralEvent -Since ([DateTimeOffset]::Now.AddDays(-1))
$services = Get-SpsPeripheralService
Get-SpsPeripheralDiagnosticReport -Device $devices -EventRecord $events -Service $services
```

The public repair entry point, `Invoke-SpsPeripheralRepair`, retains the same
`ShouldProcess`, exact-target, elevation, and last-input safeguards as the SPS
wrapper.

## Validation

```powershell
pwsh ./tests/test-peripheral-support.ps1
pwsh ./tests/test-ci-smoke.ps1
```

The focused test replaces every state-changing PnP command with module-scoped
mocks. It never disables, enables, rescans, or restarts real host components.

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Bluetooth Module](../bluetooth/README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
