using System.IO;
using System.IO.Compression;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace SuperpowerShell.UI.Services;

internal sealed record WorkbenchRelease(Version Version, Uri Archive, Uri Checksum);

internal sealed class WorkbenchUpdater(HttpClient client)
{
    private const string Repository = "ryanwhois/superpower-shell-core";
    private const long ArchiveLimit = 512L * 1024 * 1024;

    public async Task<WorkbenchRelease?> CheckAsync(CancellationToken token)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, $"https://api.github.com/repos/{Repository}/releases/latest");
        request.Headers.UserAgent.ParseAdd("SuperpowerShell-Workbench");
        using var response = await client.SendAsync(request,
            HttpCompletionOption.ResponseHeadersRead, token);
        if (response.StatusCode == HttpStatusCode.NotFound) return null;
        response.EnsureSuccessStatusCode();
        await response.Content.LoadIntoBufferAsync(2_000_000).WaitAsync(token);
        using var json = JsonDocument.Parse(await response.Content.ReadAsByteArrayAsync(token));
        var release = json.RootElement;
        var tag = release.GetProperty("tag_name").GetString() ?? "";
        if (release.GetProperty("draft").GetBoolean() || release.GetProperty("prerelease").GetBoolean()
            || !Regex.IsMatch(tag, @"\Av?[0-9]+\.[0-9]+\.[0-9]+\z"))
            throw new InvalidDataException("Expected a stable three-part SPS release tag.");
        var version = Version.Parse(tag.TrimStart('v'));
        var name = $"superpower-shell-ui-{version}-windows-x64-portable.zip";
        var assets = release.GetProperty("assets").EnumerateArray()
            .Select(asset => asset.GetProperty("name").GetString()).ToHashSet();
        if (!assets.Contains(name) || !assets.Contains(name + ".sha256"))
            throw new InvalidDataException($"Release {tag} is missing the portable Windows ZIP or its SHA-256 file.");
        var url = $"https://github.com/{Repository}/releases/download/{tag}/{name}";
        return new(version, new Uri(url), new Uri(url + ".sha256"));
    }

    public async Task<string> InstallAsync(WorkbenchRelease release, string root, CancellationToken token)
    {
        var destination = Path.Combine(root, release.Version.ToString());
        if (Directory.Exists(destination)) throw new IOException($"Already installed or occupied: {destination}");
        var staging = Path.Combine(root, ".update-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(staging);
        try
        {
            using var checksum = await client.GetAsync(release.Checksum, HttpCompletionOption.ResponseHeadersRead, token);
            checksum.EnsureSuccessStatusCode();
            await checksum.Content.LoadIntoBufferAsync(4096).WaitAsync(token);
            var expected = (await checksum.Content.ReadAsStringAsync(token)).Trim().Split((char[]?)null, 2)[0];
            if (!Regex.IsMatch(expected, @"\A[0-9a-fA-F]{64}\z")) throw new InvalidDataException("Invalid checksum file.");
            using var response = await client.GetAsync(release.Archive, HttpCompletionOption.ResponseHeadersRead, token);
            response.EnsureSuccessStatusCode();
            await using var input = await response.Content.ReadAsStreamAsync(token);
            var path = Path.Combine(staging, "download.zip");
            var payload = Path.Combine(staging, "payload");
            await using (var file = File.Create(path))
            {
                var buffer = new byte[81920];
                int read;
                while ((read = await input.ReadAsync(buffer, token)) > 0)
                {
                    if (file.Length + read > ArchiveLimit) throw new InvalidDataException("Update exceeds 512 MB.");
                    await file.WriteAsync(buffer.AsMemory(0, read), token);
                }
                file.Position = 0;
                var hash = Convert.ToHexString(await SHA256.HashDataAsync(file, token));
                if (!hash.Equals(expected, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("The update failed SHA-256 verification.");
            }
            using (var zip = ZipFile.OpenRead(path))
            {
                if (zip.Entries.Count > 20000 || zip.Entries.Sum(entry => entry.Length) > 4 * ArchiveLimit)
                    throw new InvalidDataException("Unexpected package size.");
                foreach (var entry in zip.Entries)
                {
                    token.ThrowIfCancellationRequested();
                    if (entry.FullName.Contains(':')) throw new InvalidDataException("Invalid package path.");
                }
                zip.ExtractToDirectory(payload);
            }
            foreach (var required in new[] { "SuperpowerShell.UI.exe", "windows/cli/sps.ps1", ".sps-core-distribution" })
                if (!File.Exists(Path.Combine(payload, required))) throw new InvalidDataException($"Missing {required}.");
            if ((await File.ReadAllTextAsync(Path.Combine(payload, "VERSION"), token)).Trim() != release.Version.ToString())
                throw new InvalidDataException("The package version differs from the release tag.");
            token.ThrowIfCancellationRequested();
            Directory.Move(payload, destination);
            return Path.Combine(destination, "SuperpowerShell.UI.exe");
        }
        finally
        {
            Directory.Delete(staging, true);
        }
    }
}
