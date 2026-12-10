using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Media;
using System.Text.Json;
using Windows.Foundation;

namespace SuperpowerShell.UI.Services;

internal static class InvestigationCharts
{
    internal static void Show(StackPanel panel, string manifest, string relative)
    {
        try
        {
            using var stream = InvestigationReport.OpenEvidence(manifest, relative);
            if (stream.Length > 16 * 1024 * 1024) throw new InvalidDataException("Performance data exceeds the 16 MiB chart limit.");
            using var document = JsonDocument.Parse(stream);
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("Tool", out var tool) ||
                tool.ValueKind != JsonValueKind.String || tool.GetString() != "collect-performance-evidence" ||
                !root.TryGetProperty("SystemSamples", out var samples) || samples.ValueKind != JsonValueKind.Array)
                throw new InvalidDataException("Unsupported performance evidence.");
            if (samples.GetArrayLength() > 4096) throw new InvalidDataException("The chart supports up to 4,096 samples.");
            var explicitAvailability = root.TryGetProperty("CounterAvailability", out var convention)
                && convention.ValueKind == JsonValueKind.String && convention.GetString() == "NullWhenUnavailable";
            foreach (var (key, title) in new[] { ("CpuPercent", "CPU"), ("PhysicalMemoryPercent", "Physical memory"), ("DiskActivePercent", "Disk activity") })
            {
                var values = InvestigationChartSeries.Read(samples, key, explicitAvailability);
                AddChart(panel, title, values);
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException or InvalidDataException)
        {
            panel.Children.Add(new TextBlock { Text = $"Chart unavailable. {ex.Message}", TextWrapping = TextWrapping.Wrap });
        }
    }

    private static void AddChart(StackPanel panel, string title, List<double?> values)
    {
        var measured = values.OfType<double>().ToArray();
        var summary = measured.Length == 0 ? $"{title} — unavailable" :
            $"{title} — {measured.Length}/{values.Count} samples measured, {measured.Min():0.#}–{measured.Max():0.#}%";
        var caption = new TextBlock { Text = summary, TextWrapping = TextWrapping.Wrap };
        panel.Children.Add(caption);
        if (measured.Length == 0) return;

        var upperBound = Math.Max(100d, measured.Max());
        var canvas = new Canvas { Height = 36, HorizontalAlignment = HorizontalAlignment.Stretch };
        AutomationProperties.SetName(canvas, $"{summary}. Capture order, with gaps for unavailable samples. Scale 0 to {upperBound:0.#} percent.");
        var graph = new Microsoft.UI.Xaml.Shapes.Path { Stroke = caption.Foreground, StrokeThickness = 2,
            StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round };
        canvas.Children.Add(graph);
        canvas.SizeChanged += (_, args) =>
        {
            var width = Math.Max(1, args.NewSize.Width - 4);
            var height = Math.Max(1, args.NewSize.Height - 4);
            var geometry = new PathGeometry();
            foreach (var points in InvestigationChartSeries.Segments(values, width, height, upperBound))
            {
                var first = points[0];
                var figure = new PathFigure { StartPoint = new Point(first.X, first.Y), IsClosed = false, IsFilled = false };
                geometry.Figures.Add(figure);
                if (points.Count == 1)
                {
                    // A tiny stroke and round cap keep isolated measurements visible.
                    figure.Segments.Add(new LineSegment { Point = new Point(first.X + 0.1, first.Y) });
                }
                else
                {
                    foreach (var (x, y) in points.Skip(1))
                        figure.Segments.Add(new LineSegment { Point = new Point(x, y) });
                }
            }
            graph.Data = geometry;
        };
        panel.Children.Add(canvas);
    }
}
