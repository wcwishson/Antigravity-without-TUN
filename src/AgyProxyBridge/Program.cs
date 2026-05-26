using System.Buffers;
using System.Net;
using System.Net.Sockets;
using System.Text;

const int defaultListenPort = 443;
const string defaultProxyHost = "127.0.0.1";
const int defaultProxyPort = 47397;
var arguments = CliArguments.Parse(args);

var listenPort = GetIntSetting(arguments, "listen-port", "AGY_BRIDGE_LISTEN_PORT", defaultListenPort);
var proxyHost = GetSetting(arguments, "proxy-host", "AGY_BRIDGE_PROXY_HOST", defaultProxyHost);
var proxyPort = GetIntSetting(arguments, "proxy-port", "AGY_BRIDGE_PROXY_PORT", defaultProxyPort);
var logFile = GetSetting(arguments, "log-file", "AGY_BRIDGE_LOG_FILE",
    Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "AntigravityWithoutTun",
        "agy-proxy-bridge.log"));
var logLock = new object();

var allowedHosts = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
{
    "cloudcode-pa.googleapis.com",
    "daily-cloudcode-pa.googleapis.com",
    "generativelanguage.googleapis.com",
    "play.googleapis.com",
    "www.googleapis.com",
};

Directory.CreateDirectory(Path.GetDirectoryName(logFile)!);
Log("Starting Agy proxy bridge on loopback:{0}; upstream proxy {1}:{2}", listenPort, proxyHost, proxyPort);

var ipv4Listener = new TcpListener(IPAddress.Loopback, listenPort);
var ipv6Listener = new TcpListener(IPAddress.IPv6Loopback, listenPort);
ipv4Listener.Start();
ipv6Listener.Start();

while (true)
{
    var client = await AcceptAnyAsync(ipv4Listener, ipv6Listener);
    _ = Task.Run(() => HandleClientAsync(client));
}

static async Task<TcpClient> AcceptAnyAsync(params TcpListener[] listeners)
{
    var accepts = listeners.Select(listener => listener.AcceptTcpClientAsync()).ToArray();
    var completed = await Task.WhenAny(accepts);
    return await completed;
}

async Task HandleClientAsync(TcpClient client)
{
    string? targetHost = null;
    try
    {
        using (client)
        {
            client.NoDelay = true;
            var clientStream = client.GetStream();
            var hello = await ReadClientHelloAsync(clientStream);
            targetHost = TlsSniParser.TryGetSniHost(hello);

            if (targetHost is null || !allowedHosts.Contains(targetHost))
            {
                Log("Rejecting connection without allowed SNI. SNI={0}", targetHost ?? "<none>");
                return;
            }

            using var upstream = new TcpClient();
            await upstream.ConnectAsync(proxyHost, proxyPort);
            upstream.NoDelay = true;
            var upstreamStream = upstream.GetStream();

            var connectRequest = Encoding.ASCII.GetBytes(
                $"CONNECT {targetHost}:443 HTTP/1.1\r\nHost: {targetHost}:443\r\nProxy-Connection: Keep-Alive\r\n\r\n");
            await upstreamStream.WriteAsync(connectRequest);
            await upstreamStream.FlushAsync();

            var response = await ReadProxyResponseAsync(upstreamStream);
            if (!response.StartsWith("HTTP/1.1 200", StringComparison.OrdinalIgnoreCase) &&
                !response.StartsWith("HTTP/1.0 200", StringComparison.OrdinalIgnoreCase))
            {
                Log("Proxy CONNECT failed for {0}: {1}", targetHost, response.Split('\r', '\n')[0]);
                return;
            }

            await upstreamStream.WriteAsync(hello);
            await upstreamStream.FlushAsync();

            Log("Forwarding {0} through Clash", targetHost);
            await Task.WhenAny(
                PumpAsync(clientStream, upstreamStream),
                PumpAsync(upstreamStream, clientStream));
        }
    }
    catch (Exception ex)
    {
        Log("Connection error for {0}: {1}", targetHost ?? "<unknown>", ex.Message);
    }
}

static async Task<byte[]> ReadClientHelloAsync(NetworkStream stream)
{
    var buffer = new byte[64 * 1024];
    var offset = 0;

    while (offset < buffer.Length)
    {
        var read = await stream.ReadAsync(buffer.AsMemory(offset, buffer.Length - offset));
        if (read == 0)
        {
            throw new IOException("Client closed before TLS hello was read.");
        }

        offset += read;
        if (TlsSniParser.IsCompleteTlsRecord(buffer.AsSpan(0, offset)))
        {
            return buffer.AsSpan(0, offset).ToArray();
        }
    }

    throw new IOException("TLS hello exceeded bridge buffer.");
}

static async Task<string> ReadProxyResponseAsync(NetworkStream stream)
{
    var buffer = new byte[8192];
    var offset = 0;

    while (offset < buffer.Length)
    {
        var read = await stream.ReadAsync(buffer.AsMemory(offset, buffer.Length - offset));
        if (read == 0)
        {
            break;
        }

        offset += read;
        if (Encoding.ASCII.GetString(buffer, 0, offset).Contains("\r\n\r\n", StringComparison.Ordinal))
        {
            break;
        }
    }

    return Encoding.ASCII.GetString(buffer, 0, offset);
}

static async Task PumpAsync(NetworkStream input, NetworkStream output)
{
    var rented = ArrayPool<byte>.Shared.Rent(64 * 1024);
    try
    {
        while (true)
        {
            var read = await input.ReadAsync(rented);
            if (read == 0)
            {
                break;
            }

            await output.WriteAsync(rented.AsMemory(0, read));
            await output.FlushAsync();
        }
    }
    catch
    {
        // One side closing a proxied TCP tunnel is normal.
    }
    finally
    {
        ArrayPool<byte>.Shared.Return(rented);
    }
}

void Log(string message, params object?[] args)
{
    var line = $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss.fff}] {string.Format(message, args)}";
    Console.WriteLine(line);
    lock (logLock)
    {
        File.AppendAllText(logFile, line + Environment.NewLine, Encoding.UTF8);
    }
}

static string GetSetting(CliArguments arguments, string key, string envName, string defaultValue)
{
    var value = arguments.Get(key);
    if (!string.IsNullOrWhiteSpace(value))
    {
        return value;
    }

    value = Environment.GetEnvironmentVariable(envName);
    return string.IsNullOrWhiteSpace(value) ? defaultValue : value;
}

static int GetIntSetting(CliArguments arguments, string key, string envName, int defaultValue)
{
    var value = arguments.Get(key);
    if (string.IsNullOrWhiteSpace(value))
    {
        value = Environment.GetEnvironmentVariable(envName);
    }

    return int.TryParse(value, out var parsed) && parsed > 0 && parsed <= 65535 ? parsed : defaultValue;
}

sealed class CliArguments
{
    private readonly Dictionary<string, string> values;

    private CliArguments(Dictionary<string, string> values)
    {
        this.values = values;
    }

    public static CliArguments Parse(string[] args)
    {
        var values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        for (var i = 0; i < args.Length; i++)
        {
            var arg = args[i];
            if (!arg.StartsWith("--", StringComparison.Ordinal))
            {
                continue;
            }

            var keyValue = arg[2..].Split('=', 2);
            if (keyValue.Length == 2)
            {
                values[keyValue[0]] = keyValue[1];
                continue;
            }

            if (i + 1 < args.Length && !args[i + 1].StartsWith("--", StringComparison.Ordinal))
            {
                values[keyValue[0]] = args[++i];
            }
        }

        return new CliArguments(values);
    }

    public string? Get(string key)
    {
        return values.TryGetValue(key, out var value) ? value : null;
    }
}

static class TlsSniParser
{
    public static bool IsCompleteTlsRecord(ReadOnlySpan<byte> data)
    {
        if (data.Length < 5)
        {
            return false;
        }

        if (data[0] != 0x16)
        {
            throw new IOException("First packet is not a TLS handshake record.");
        }

        var recordLength = (data[3] << 8) | data[4];
        return data.Length >= 5 + recordLength;
    }

    public static string? TryGetSniHost(ReadOnlySpan<byte> data)
    {
        try
        {
            if (data.Length < 9 || data[0] != 0x16 || data[5] != 0x01)
            {
                return null;
            }

            var recordLength = (data[3] << 8) | data[4];
            if (data.Length < 5 + recordLength)
            {
                return null;
            }

            var position = 5;
            position += 1; // handshake_type
            position += 3; // handshake_length
            position += 2; // legacy_version
            position += 32; // random
            if (!TryReadVector8(data, ref position, out var sessionId))
            {
                return null;
            }
            position += sessionId.Length;

            if (!TryReadVector16(data, ref position, out var cipherSuites))
            {
                return null;
            }
            position += cipherSuites.Length;

            if (!TryReadVector8(data, ref position, out var compressionMethods))
            {
                return null;
            }
            position += compressionMethods.Length;

            if (position + 2 > data.Length)
            {
                return null;
            }

            var extensionsLength = (data[position] << 8) | data[position + 1];
            position += 2;
            var extensionsEnd = Math.Min(position + extensionsLength, data.Length);

            while (position + 4 <= extensionsEnd)
            {
                var extensionType = (data[position] << 8) | data[position + 1];
                var extensionLength = (data[position + 2] << 8) | data[position + 3];
                position += 4;
                if (position + extensionLength > extensionsEnd)
                {
                    return null;
                }

                if (extensionType == 0x0000)
                {
                    return ParseSniExtension(data.Slice(position, extensionLength));
                }

                position += extensionLength;
            }
        }
        catch
        {
            return null;
        }

        return null;
    }

    private static string? ParseSniExtension(ReadOnlySpan<byte> data)
    {
        if (data.Length < 2)
        {
            return null;
        }

        var listLength = (data[0] << 8) | data[1];
        var position = 2;
        var end = Math.Min(position + listLength, data.Length);

        while (position + 3 <= end)
        {
            var nameType = data[position];
            var nameLength = (data[position + 1] << 8) | data[position + 2];
            position += 3;
            if (position + nameLength > end)
            {
                return null;
            }

            if (nameType == 0)
            {
                return Encoding.ASCII.GetString(data.Slice(position, nameLength));
            }

            position += nameLength;
        }

        return null;
    }

    private static bool TryReadVector8(ReadOnlySpan<byte> data, ref int position, out ReadOnlySpan<byte> vector)
    {
        vector = default;
        if (position + 1 > data.Length)
        {
            return false;
        }

        var length = data[position++];
        if (position + length > data.Length)
        {
            return false;
        }

        vector = data.Slice(position, length);
        return true;
    }

    private static bool TryReadVector16(ReadOnlySpan<byte> data, ref int position, out ReadOnlySpan<byte> vector)
    {
        vector = default;
        if (position + 2 > data.Length)
        {
            return false;
        }

        var length = (data[position] << 8) | data[position + 1];
        position += 2;
        if (position + length > data.Length)
        {
            return false;
        }

        vector = data.Slice(position, length);
        return true;
    }
}
