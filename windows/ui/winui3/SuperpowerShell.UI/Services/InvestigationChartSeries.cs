using System;
using System.Collections.Generic;
using System.Text.Json;

namespace SuperpowerShell.UI.Services;

internal static class InvestigationChartSeries
{
    internal static List<double?> Read(JsonElement samples, string metric, bool explicitAvailability)
    {
        var values = new List<double?>(samples.GetArrayLength());
        foreach (var sample in samples.EnumerateArray())
        {
            double? reading = null;
            if (sample.ValueKind == JsonValueKind.Object && sample.TryGetProperty(metric, out var item)
                && item.ValueKind == JsonValueKind.Number && item.TryGetDouble(out var value)
                && double.IsFinite(value) && value >= 0
                && (explicitAvailability || metric != "DiskActivePercent" || value != 0))
                reading = value;
            values.Add(reading);
        }
        return values;
    }

    internal static IEnumerable<List<(double X, double Y)>> Segments(
        IReadOnlyList<double?> values, double width, double height, double upperBound)
    {
        var segment = new List<(double X, double Y)>();
        for (var index = 0; index < values.Count; index++)
        {
            if (values[index] is double value)
            {
                segment.Add((2 + width * index / Math.Max(1, values.Count - 1), 2 + height * (1 - value / upperBound)));
            }
            else if (segment.Count > 0)
            {
                yield return segment;
                segment = new List<(double X, double Y)>();
            }
        }
        if (segment.Count > 0) yield return segment;
    }
}
