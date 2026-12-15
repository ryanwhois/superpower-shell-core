using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using SuperpowerShell.UI.Services;
using Windows.Storage;
using Windows.System;

namespace SuperpowerShell.UI;

public sealed partial class MainWindow
{
    private void DisplayOutput(string text)
    {
        OutputTextBox.Text = text;
        LinkedOutput.Inlines.Clear();
        var offset = 0;
        foreach (var path in RunOutput.SavedPaths(text))
        {
            LinkedOutput.Inlines.Add(new Run { Text = text[offset..path.Index] });
            var link = new Hyperlink();
            link.Inlines.Add(new Run { Text = path.Value });
            link.Click += async (_, _) =>
            {
                try
                {
                    var file = await StorageFile.GetFileFromPathAsync(path.Value);
                    if (!await Launcher.LaunchFileAsync(file))
                        ShowOperation("Open File", "Windows could not open this file.", InfoBarSeverity.Warning);
                }
                catch (Exception ex)
                {
                    ShowOperation("Open File", ex.Message, InfoBarSeverity.Warning);
                }
            };
            LinkedOutput.Inlines.Add(link);
            offset = path.Index + path.Length;
        }
        if (offset > 0) LinkedOutput.Inlines.Add(new Run { Text = text[offset..] });
        LinkedScroll.Visibility = offset > 0 ? Visibility.Visible : Visibility.Collapsed;
        OutputTextBox.Visibility = offset > 0 ? Visibility.Collapsed : Visibility.Visible;
        if (offset > 0) LinkedScroll.ChangeView(0, 0, null, true);
    }
}
