using System.Buffers.Binary;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace ControllerHost.Protocol;

public sealed record DiscoveryBeacon(
    [property: JsonPropertyName("type")] string Type,
    [property: JsonPropertyName("protocolVersion")] int ProtocolVersion,
    [property: JsonPropertyName("hostName")] string HostName,
    [property: JsonPropertyName("controlPort")] int ControlPort,
    [property: JsonPropertyName("inputPort")] int InputPort,
    [property: JsonPropertyName("activeProfile")] string ActiveProfile);

public sealed record QrPairingPayload(
    [property: JsonPropertyName("v")] int Version,
    [property: JsonPropertyName("ips")] string[] Ips,
    [property: JsonPropertyName("controlPort")] int ControlPort,
    [property: JsonPropertyName("inputPort")] int InputPort,
    [property: JsonPropertyName("pin")] string Pin,
    [property: JsonPropertyName("hostName")] string HostName);

public sealed record ControlEnvelope(
    [property: JsonPropertyName("type")] string Type,
    [property: JsonPropertyName("protocolVersion")] int? ProtocolVersion = null,
    [property: JsonPropertyName("deviceId")] string? DeviceId = null,
    [property: JsonPropertyName("deviceName")] string? DeviceName = null,
    [property: JsonPropertyName("pin")] string? Pin = null,
    [property: JsonPropertyName("nonceBase64")] string? NonceBase64 = null,
    [property: JsonPropertyName("hmacBase64")] string? HmacBase64 = null,
    [property: JsonPropertyName("accepted")] bool? Accepted = null,
    [property: JsonPropertyName("error")] string? Error = null,
    [property: JsonPropertyName("sessionId")] uint? SessionId = null,
    [property: JsonPropertyName("sessionKeyBase64")] string? SessionKeyBase64 = null,
    [property: JsonPropertyName("activeProfile")] string? ActiveProfile = null,
    [property: JsonPropertyName("targetHz")] int? TargetHz = null,
    [property: JsonPropertyName("profileId")] string? ProfileId = null);

public static class ControlFraming
{
    public const int MaxFrameBytes = 64 * 1024;

    public static async Task WriteMessageAsync(NetworkStream stream, ControlEnvelope message, CancellationToken ct)
    {
        var jsonBytes = JsonSerializer.SerializeToUtf8Bytes(message);
        if (jsonBytes.Length > MaxFrameBytes)
            throw new InvalidOperationException("Control message exceeds max frame size.");

        var header = new byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(header, (uint)jsonBytes.Length);
        await stream.WriteAsync(header, ct);
        await stream.WriteAsync(jsonBytes, ct);
        await stream.FlushAsync(ct);
    }

    public static async Task<ControlEnvelope?> ReadMessageAsync(NetworkStream stream, CancellationToken ct)
    {
        var header = new byte[4];
        int read = await ReadExactAsync(stream, header, ct);
        if (read == 0)
            return null;

        uint length = BinaryPrimitives.ReadUInt32BigEndian(header);
        if (length == 0 || length > MaxFrameBytes)
            throw new InvalidDataException($"Invalid control frame length: {length}");

        var payload = new byte[length];
        await ReadExactAsync(stream, payload, ct);
        return JsonSerializer.Deserialize<ControlEnvelope>(payload);
    }

    private static async Task<int> ReadExactAsync(Stream stream, byte[] buffer, CancellationToken ct)
    {
        int total = 0;
        while (total < buffer.Length)
        {
            int n = await stream.ReadAsync(buffer.AsMemory(total), ct);
            if (n == 0)
            {
                if (total == 0) return 0;
                throw new EndOfStreamException("Unexpected EOF while reading control frame.");
            }
            total += n;
        }
        return total;
    }

    public static string EncodeProfileId(ControllerProfileId id) => id switch
    {
        ControllerProfileId.ForzaHorizon => "forza_horizon",
        ControllerProfileId.GtaV => "gta_v",
        ControllerProfileId.RocketLeague => "rocket_league",
        _ => "custom",
    };

    public static ControllerProfileId ParseProfileId(string? raw) => raw?.Trim().ToLowerInvariant() switch
    {
        "forza_horizon" => ControllerProfileId.ForzaHorizon,
        "gta_v" => ControllerProfileId.GtaV,
        "rocket_league" => ControllerProfileId.RocketLeague,
        _ => ControllerProfileId.Custom,
    };
}
