using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using SuperpowerShell.UI.Services;
using System.Diagnostics;
using System.IO;
using System.Net.Http;

namespace SuperpowerShell.UI;

public sealed partial class MainWindow
{
    private static readonly HttpClient UpdateClient = new();

    private async void CheckUpdates_Click(object sender, RoutedEventArgs e)
    {
        if (_isBusy) return;
        var current = Version.Parse(typeof(MainWindow).Assembly.GetName().Version!.ToString(3));
        using var cancellation = new CancellationTokenSource(TimeSpan.FromSeconds(30));
        _runCancellationTokenSource = cancellation;
        SetBusyState(true, "Checking GitHub Releases...");
        try
        {
            var updater = new WorkbenchUpdater(UpdateClient);
            var release = await updater.CheckAsync(cancellation.Token);
            cancellation.CancelAfter(Timeout.Infinite);
            if (release == null || release.Version <= current)
            {
                ShowOperation("Workbench Updates", release == null
                    ? $"No stable release is available on GitHub. Installed version {current}."
                    : $"Version {current} is up to date.", InfoBarSeverity.Informational);
                return;
            }
            var root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Programs", "Superpower Shell", "Workbench");
            var dialog = new ContentDialog
            {
                XamlRoot = RootGrid.XamlRoot, Title = $"Update to {release.Version}?",
                Content = $"Installed version {current}. Download and verify the portable Windows release from GitHub, then open it in a new window. Your current installation and shortcuts will stay unchanged.\n\n{Path.Combine(root, release.Version.ToString())}",
                PrimaryButtonText = "Install and Open", CloseButtonText = "Cancel"
            };
            if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
            cancellation.CancelAfter(TimeSpan.FromMinutes(10));
            SetBusyState(true, "Downloading and verifying the update...");
            var exe = await Task.Run(() => updater.InstallAsync(release, root, cancellation.Token));
            Process.Start(new ProcessStartInfo(exe) { WorkingDirectory = Path.GetDirectoryName(exe)! });
            ShowOperation("Update Installed", exe, InfoBarSeverity.Success);
        }
        catch (OperationCanceledException)
        {
            ShowOperation("Update Stopped", "The update was cancelled or timed out.", InfoBarSeverity.Warning);
        }
        catch (Exception ex)
        {
            ShowOperation("Update Failed", ex.Message, InfoBarSeverity.Error);
        }
        finally
        {
            _runCancellationTokenSource = null;
            SetBusyState(false, $"SPS Workbench v{current}");
        }
    }
}
