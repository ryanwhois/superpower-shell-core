using System.Net;

using SuperpowerShell.UI.Services;

var zip = File.ReadAllBytes(args[0]);
var name = Path.GetFileName(args[0]);
var root = Directory.CreateTempSubdirectory("sps-updater-").FullName;
try
{
    var handler = new Fixture();
    using var client = new HttpClient(handler);
    var updater = new WorkbenchUpdater(client);
    if (await updater.CheckAsync(default) != null) throw new Exception();
    handler.Metadata = $$"""{"tag_name":"v{{File.ReadAllText("VERSION").Trim()}}","draft":false,"prerelease":false,"assets":[{"name":"{{name}}"},{"name":"{{name}}.sha256"}]}""";
    var release = await updater.CheckAsync(default) ?? throw new Exception();
    handler.Zip = zip;
    try { await updater.InstallAsync(release, root, default); throw new Exception(); }
    catch (InvalidDataException e) when (e.Message.Contains("SHA-256")) {}
    handler.Hash = File.ReadAllText(args[0]+".sha256");
    var exe = await updater.InstallAsync(release, root, default);
    Console.WriteLine(exe);
    try { await updater.InstallAsync(release, root, default); throw new Exception(); }
    catch (IOException e) when (e.Message.Contains("occupied")) {}
    Console.WriteLine("Passed 404, stable release, bad hash, retry, install, collision.");
}
finally
{
    Directory.Delete(root, true);
}

class Fixture : HttpMessageHandler
{
    public string? Metadata;
    public string Hash = new string('0',64);
    public byte[] Zip = [];
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        var path = request.RequestUri!.AbsolutePath;
        return Task.FromResult(new HttpResponseMessage(Metadata == null ? HttpStatusCode.NotFound : HttpStatusCode.OK)
        {
            Content = path.EndsWith("latest") ? new StringContent(Metadata ?? "") :
                path.EndsWith(".sha256") ? new StringContent(Hash) : new ByteArrayContent(Zip)
        });
    }
}
