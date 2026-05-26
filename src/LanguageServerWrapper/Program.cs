using System.Collections;
using System.Diagnostics;

string LogPath = Path.Combine(
    Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
    "Antigravity",
    "logs",
    "wrapper.log");

void Log(string message)
{
    try
    {
        Directory.CreateDirectory(Path.GetDirectoryName(LogPath)!);
        File.AppendAllText(LogPath, $"[{DateTime.Now:O}] {message}{Environment.NewLine}");
    }
    catch
    {
        // Logging must never block startup.
    }
}

static string ResolveOriginalBinary()
{
    var explicitPath = Environment.GetEnvironmentVariable("ANTIGRAVITY_REAL_LS");
    if (!string.IsNullOrWhiteSpace(explicitPath) && File.Exists(explicitPath))
    {
        return explicitPath;
    }

    var currentExe = Environment.ProcessPath;
    if (!string.IsNullOrWhiteSpace(currentExe))
    {
        var currentDir = Path.GetDirectoryName(currentExe);
        if (!string.IsNullOrWhiteSpace(currentDir))
        {
            var siblingReal = Path.Combine(currentDir, "language_server.real.exe");
            if (File.Exists(siblingReal))
            {
                return siblingReal;
            }
        }
    }

    var appRoot = Environment.GetEnvironmentVariable("ANTIGRAVITY_EDITOR_APP_ROOT");
    if (!string.IsNullOrWhiteSpace(appRoot))
    {
        var fromAppRoot = Path.GetFullPath(Path.Combine(appRoot, "..", "bin", "language_server.real.exe"));
        if (File.Exists(fromAppRoot))
        {
            return fromAppRoot;
        }

        fromAppRoot = Path.GetFullPath(Path.Combine(appRoot, "..", "bin", "language_server.exe"));
        if (File.Exists(fromAppRoot) && !string.Equals(fromAppRoot, currentExe, StringComparison.OrdinalIgnoreCase))
        {
            return fromAppRoot;
        }
    }

    var fallback = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "Programs",
        "Antigravity",
        "resources",
        "bin",
        "language_server.exe");
    return fallback;
}

static string GetProxyUrl()
{
    var proxy = Environment.GetEnvironmentVariable("HTTP_PROXY");
    if (string.IsNullOrWhiteSpace(proxy))
    {
        proxy = Environment.GetEnvironmentVariable("http_proxy");
    }

    if (string.IsNullOrWhiteSpace(proxy))
    {
        proxy = Environment.GetEnvironmentVariable("AGY_PROXY_URL");
    }

    if (string.IsNullOrWhiteSpace(proxy))
    {
        proxy = $"http://{GetProxyHost()}:{GetProxyPort()}";
    }

    return proxy;
}

static string GetProxyHost()
{
    var host = Environment.GetEnvironmentVariable("AGY_PROXY_HOST");
    return string.IsNullOrWhiteSpace(host) ? "127.0.0.1" : host;
}

static int GetProxyPort()
{
    var port = Environment.GetEnvironmentVariable("AGY_PROXY_PORT");
    return int.TryParse(port, out var parsed) && parsed > 0 && parsed <= 65535 ? parsed : 47397;
}

static void ApplyProxyEnv(ProcessStartInfo psi, string proxy)
{
    foreach (var key in new[] { "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy" })
    {
        psi.Environment[key] = proxy;
    }

    foreach (var key in new[] { "NO_PROXY", "no_proxy" })
    {
        psi.Environment[key] = "localhost,127.0.0.1,::1";
    }
}

var originalBinary = ResolveOriginalBinary();
Log($"invoked path={Environment.ProcessPath}; args={string.Join(" ", Environment.GetCommandLineArgs().Skip(1))}; original={originalBinary}");
if (!File.Exists(originalBinary))
{
    Log($"missing original binary: {originalBinary}");
    Console.Error.WriteLine($"Original language server not found: {originalBinary}");
    return 1;
}

var forwardedArgs = new List<string>(Environment.GetCommandLineArgs().Skip(1));
var proxyUrl = GetProxyUrl();
if (!forwardedArgs.Any(a => a.StartsWith("--browser_eval_env", StringComparison.OrdinalIgnoreCase)))
{
    forwardedArgs.Add("--browser_eval_env=true");
}

if (!forwardedArgs.Any(a => a.StartsWith("--use_local_chrome", StringComparison.OrdinalIgnoreCase)))
{
    forwardedArgs.Add("--use_local_chrome=false");
}

if (!forwardedArgs.Any(a => a.StartsWith("--proxy_server_url", StringComparison.OrdinalIgnoreCase)))
{
    forwardedArgs.Add($"--proxy_server_url={proxyUrl}");
}

var psi = new ProcessStartInfo
{
    FileName = originalBinary,
    UseShellExecute = false,
    RedirectStandardInput = true,
    RedirectStandardOutput = true,
    RedirectStandardError = true,
    CreateNoWindow = true
};

foreach (var arg in forwardedArgs)
{
    psi.ArgumentList.Add(arg);
}

ApplyProxyEnv(psi, proxyUrl);

var process = new Process { StartInfo = psi, EnableRaisingEvents = true };
if (!process.Start())
{
    Log("failed to start original binary");
    Console.Error.WriteLine("Failed to start the original Antigravity language server.");
    return 1;
}
Log($"spawned pid={process.Id}; proxy={proxyUrl}; args={string.Join(" ", forwardedArgs)}");

var stdinPump = Task.Run(async () =>
{
    try
    {
        await Console.OpenStandardInput().CopyToAsync(process.StandardInput.BaseStream);
    }
    catch
    {
        // Ignore pipe shutdown races.
    }
    finally
    {
        try { process.StandardInput.Close(); } catch { }
    }
});

var stdoutPump = Task.Run(async () =>
{
    try
    {
        await process.StandardOutput.BaseStream.CopyToAsync(Console.OpenStandardOutput());
    }
    catch
    {
        // Ignore pipe shutdown races.
    }
});

var stderrPump = Task.Run(async () =>
{
    try
    {
        await process.StandardError.BaseStream.CopyToAsync(Console.OpenStandardError());
    }
    catch
    {
        // Ignore pipe shutdown races.
    }
});

await process.WaitForExitAsync();
Log($"child exited code={process.ExitCode}");
try { process.StandardInput.Close(); } catch { }
await Task.WhenAll(stdoutPump, stderrPump);
return process.ExitCode;
