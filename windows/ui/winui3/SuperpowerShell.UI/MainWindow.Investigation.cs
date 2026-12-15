using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Automation;
using SuperpowerShell.UI.Services;
using System.IO;
using Windows.Storage.Pickers;

namespace SuperpowerShell.UI;

public sealed partial class MainWindow
{
    private string? _guidedDirectory;

    private async void Investigate_Click(object sender, RoutedEventArgs args)
    {
        if (_isBusy) return;
        var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "SuperpowerShell", "investigations", Guid.NewGuid().ToString("N"));
        var drift = new CheckBox { Content = new TextBlock { Text = "Include Scheduled Tasks and Windows Update Service Posture", TextWrapping = TextWrapping.Wrap } };
        var dialog = new ContentDialog
        {
            XamlRoot = RootGrid.XamlRoot, Title = "Investigate This PC",
            Content = new ScrollViewer { Content = new StackPanel { Spacing = 8, Children = { new TextBlock { TextWrapping = TextWrapping.Wrap, Text = "Collect local host facts, installed software, up to 300 services, and a 10-second performance sample (10 processes per sample).\n\nSave results to\n" + directory }, drift } } },
            PrimaryButtonText = "Run", CloseButtonText = "Cancel", DefaultButton = ContentDialogButton.Close
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        if (!TrySelectCommand("run-windows-quick-triage")) { ShowOperation("Investigation Unavailable", "Refresh the public core catalog and try again.", InfoBarSeverity.Warning); return; }
        CommandList_SelectionChanged(CommandList, null!);
        if (!_parameterInputs.TryGetValue("Profile", out var selector) || selector is not ComboBox choice
            || !_parameterInputs.TryGetValue("OutputDirectory", out var input) || input is not TextBox pathBox)
        { ShowOperation("Investigation Unavailable", "This backend needs the InvestigateThisPC profile.", InfoBarSeverity.Warning); return; }
        choice.SelectedItem = choice.Items.OfType<ComboBoxItem>().FirstOrDefault(i => Equals(i.Tag, "InvestigateThisPC"));
        if (choice.SelectedItem == null) { ShowOperation("Investigation Unavailable", "The backend does not offer this profile.", InfoBarSeverity.Warning); return; }
        if (drift.IsChecked == true && _parameterInputs.TryGetValue("IncludeDriftInventories", out var extra) && extra is ComboBox extraChoice)
            extraChoice.SelectedItem = extraChoice.Items.OfType<ComboBoxItem>().FirstOrDefault(i => Equals(i.Tag, "true"));
        pathBox.Text = directory;
        _guidedDirectory = directory;
        RunButton_Click(sender, args);
    }

    private void CompareInvestigations_Click(object sender, RoutedEventArgs args)
    {
        if (_isBusy) return;
        if (!TrySelectCommand("compare-investigations"))
        {
            ShowOperation("Comparison Unavailable", "Refresh the public core catalog to find compare-investigations.", InfoBarSeverity.Warning);
            return;
        }
        CommandList_SelectionChanged(CommandList, null!);
        if (_parameterInputs.TryGetValue("OutputJson", out var output) && output is TextBox destination)
            destination.Text = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SuperpowerShell", "comparisons", Guid.NewGuid() + ".json");
        ShowOperation("Compare Investigations", "Choose baseline and current investigation manifests, then choose Run.");
    }

    private static string FormatComparison(string path)
    {
        using var stream = File.OpenRead(path);
        if (stream.Length > 16 * 1024 * 1024) return $"Comparison saved to {path}. Open the JSON report to inspect this large result.";
        using var document = System.Text.Json.JsonDocument.Parse(stream);
        var root = document.RootElement;
        var text = new System.Text.StringBuilder();
        text.AppendLine($"Earlier run: {root.GetProperty("Baseline").GetProperty("StartedAt")}");
        text.AppendLine($"Later run: {root.GetProperty("Current").GetProperty("StartedAt")}");
        foreach (var section in root.GetProperty("Sections").EnumerateArray())
        {
            text.AppendLine();
            text.AppendLine($"{section.GetProperty("Name")} — {section.GetProperty("Status")}");
            text.AppendLine($"Coverage: {section.GetProperty("BaselineCoverage").GetProperty("Status")} → {section.GetProperty("CurrentCoverage").GetProperty("Status")}");
            text.AppendLine(section.GetProperty("Message").ToString());
            var changes = section.GetProperty("Changes");
            foreach (var change in changes.EnumerateArray().Take(50))
                text.AppendLine($"{change.GetProperty("Kind")} · {change.GetProperty("Key")}: {change.GetProperty("Before")} → {change.GetProperty("After")}");
            if (changes.GetArrayLength() > 50) text.AppendLine($"Showing 50 of {changes.GetArrayLength()} changes.");
        }
        text.AppendLine($"Saved report: {path}");
        return text.ToString();
    }

    private async void OpenInvestigation_Click(object sender, RoutedEventArgs args)
    {
        if (_isBusy) return;
        try
        {
            var picker = new FileOpenPicker();
            picker.FileTypeFilter.Add(".json");
            WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
            var file = await picker.PickSingleFileAsync();
            if (file != null) await InspectInvestigationAsync(file.Path);
        }
        catch (Exception ex) { ShowOperation("Cannot Open Investigation", ex.Message, InfoBarSeverity.Error); }
    }

    private async Task InspectInvestigationAsync(string path)
    {
        var report = InvestigationReport.Open(path);
        var summary = new TextBlock { Text = report.Summary, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true };
        var choices = new ComboBox { HorizontalAlignment = HorizontalAlignment.Stretch, ItemsSource = report.Files.ToArray(), PlaceholderText = "Choose an evidence file" };
        AutomationProperties.SetName(choices, "Investigation evidence files");
        var preview = new TextBox { IsReadOnly = true, AcceptsReturn = true, Height = Math.Clamp(RootGrid.ActualHeight / 3, 100, 190), TextWrapping = TextWrapping.Wrap };
        AutomationProperties.SetName(preview, "Evidence preview");
        var chart = new StackPanel { Spacing = 4 };
        choices.SelectionChanged += (_, _) =>
        {
            chart.Children.Clear();
            try
            {
                if (choices.SelectedItem is string relative)
                {
                    preview.Text = InvestigationReport.ReadPreview(path, relative);
                    if (Path.GetFileName(relative).Equals("performance-evidence.json", StringComparison.OrdinalIgnoreCase))
                        InvestigationCharts.Show(chart, path, relative);
                }
            }
            catch (Exception ex) { preview.Text = ex.Message; }
        };
        var panel = new StackPanel { Spacing = 8, Children = { summary, choices, chart, preview } };
        var dialog = new ContentDialog { XamlRoot = RootGrid.XamlRoot, Title = "Investigation Results", Content = new ScrollViewer { Content = panel }, CloseButtonText = "Close", PrimaryButtonText = "Export Summary" };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        var save = new FileSavePicker { SuggestedFileName = "investigation-summary" };
        save.FileTypeChoices.Add("Text", new List<string> { ".txt" });
        WinRT.Interop.InitializeWithWindow.Initialize(save, WinRT.Interop.WindowNative.GetWindowHandle(this));
        var target = await save.PickSaveFileAsync();
        if (target != null) await Windows.Storage.FileIO.WriteTextAsync(target, report.Summary);
    }
}
