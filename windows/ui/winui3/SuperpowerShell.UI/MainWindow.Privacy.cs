using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using SuperpowerShell.UI.Services;
using System.IO;
using Windows.Storage;
using Windows.System;

namespace SuperpowerShell.UI;

public sealed partial class MainWindow
{
    private async void Privacy_Click(object sender, RoutedEventArgs args)
    {
        var root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SuperpowerShell");
        var panel = new StackPanel { Spacing = 10 };
        var message = new TextBlock { TextWrapping = TextWrapping.Wrap };
        var recording = new ToggleSwitch { Header = "Record Command Usage", IsOn = _usage.Enabled };
        recording.Toggled += (_, _) =>
        {
            if (recording.IsOn == _usage.Enabled) return;
            try
            {
                _usage.SetEnabled(recording.IsOn);
                message.Text = "Preference saved. Existing records are unchanged.";
            }
            catch (Exception ex)
            {
                recording.IsOn = _usage.Enabled;
                message.Text = ex.Message;
            }
        };
        panel.Children.Add(recording);
        panel.Children.Add(new TextBlock { TextWrapping = TextWrapping.Wrap,
            Text = "Usage records include command names, sequence, timing and outcomes. Arguments and results are excluded. Debug logs are separate and may contain sensitive details." });
        panel.Children.Add(new TextBlock { TextWrapping = TextWrapping.Wrap,
            Text = $"Remote monitoring: {(_monitoring.IsRemoteEnabled ? "Enabled" : "Disabled")}\nWorkbench updates: Manual GitHub checks\nIndividual commands can use the network or save files elsewhere." });
        panel.Children.Add(message);
        foreach (var (label, path) in new[]
        {
            ("Investigations", Path.Combine(root, "investigations")),
            ("Comparisons", Path.Combine(root, "comparisons")),
            ("Debug Logs", UiMonitoringConfiguration.LogDirectoryPath),
            ("Usage Records", _usage.Folder),
            ("Command Output", Path.Combine(AppContext.BaseDirectory, "output"))
        })
        {
            var button = new HyperlinkButton { Content = label, Padding = new Thickness(0) };
            button.Click += async (_, _) =>
            {
                try
                {
                    if (!Directory.Exists(path)) message.Text = $"No folder yet: {path}";
                    else if (!await Launcher.LaunchFolderAsync(await StorageFolder.GetFolderFromPathAsync(path)))
                        message.Text = $"Unable to open {path}";
                    else message.Text = "";
                }
                catch (Exception ex) { message.Text = ex.Message; }
            };
            panel.Children.Add(button);
            panel.Children.Add(new TextBlock { Text = path, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true, FontSize = 12 });
        }
        var dialog = new ContentDialog { XamlRoot = RootGrid.XamlRoot, Title = "Privacy and Storage",
            Content = new ScrollViewer { Content = panel, MaxHeight = Math.Clamp(RootGrid.ActualHeight - 200, 120, 480) },
            PrimaryButtonText = "Usage Statistics", CloseButtonText = "Close" };
        if (await dialog.ShowAsync() == ContentDialogResult.Primary) UsageStatistics_Click(sender, args);
    }
}
