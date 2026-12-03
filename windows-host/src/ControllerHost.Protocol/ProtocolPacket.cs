using System.Buffers.Binary;
using System.Security.Cryptography;

namespace ControllerHost.Protocol;

public enum PacketType : byte
{
    InputSnapshot = 1,
    Heartbeat = 2,
    Ping = 3,
    Pong = 4,
    Disconnect = 5,
}

public readonly record struct InputPacket(
    PacketType Type,
    uint SessionId,
    uint Sequence,
    ulong TimestampUs,
    XInputGamepadState State,
    ControllerProfileId ProfileId);

/// <summary>
/// 48-byte little-endian authenticated binary packet codec.
/// </summary>
public static class ProtocolPacketCodec
{
    public const ushort Magic = 0x4357; // 'W', 'C'
    public const byte ProtocolVersion = 1;
    public const int PacketSize = 48;
    public const int SignedPayloadLength = 36;
    public const int HmacTagLength = 12;

    public static void WritePacket(
        Span<byte> destination,
        in InputPacket packet,
        ReadOnlySpan<byte> sessionKey)
    {
        if (destination.Length < PacketSize)
            throw new ArgumentException($"Destination buffer must be at least {PacketSize} bytes.", nameof(destination));
        if (sessionKey.Length < 16)
            throw new ArgumentException("Session key must be at least 16 bytes.", nameof(sessionKey));

        destination[..PacketSize].Clear();

        BinaryPrimitives.WriteUInt16LittleEndian(destination[0..2], Magic);
        destination[2] = ProtocolVersion;
        destination[3] = (byte)packet.Type;
        BinaryPrimitives.WriteUInt32LittleEndian(destination[4..8], packet.SessionId);
        BinaryPrimitives.WriteUInt32LittleEndian(destination[8..12], packet.Sequence);
        BinaryPrimitives.WriteUInt64LittleEndian(destination[12..20], packet.TimestampUs);
        BinaryPrimitives.WriteInt16LittleEndian(destination[20..22], packet.State.LeftStickX);
        BinaryPrimitives.WriteInt16LittleEndian(destination[22..24], packet.State.LeftStickY);
        BinaryPrimitives.WriteInt16LittleEndian(destination[24..26], packet.State.RightStickX);
        BinaryPrimitives.WriteInt16LittleEndian(destination[26..28], packet.State.RightStickY);
        destination[28] = packet.State.LeftTrigger;
        destination[29] = packet.State.RightTrigger;
        BinaryPrimitives.WriteUInt16LittleEndian(destination[30..32], (ushort)packet.State.Buttons);
        destination[32] = (byte)packet.ProfileId;
        // bytes 33..36 remain zero

        Span<byte> fullMac = stackalloc byte[32];
        HMACSHA256.HashData(sessionKey, destination[..SignedPayloadLength], fullMac);
        fullMac[..HmacTagLength].CopyTo(destination[SignedPayloadLength..PacketSize]);
    }

    public static bool TryReadAndVerify(
        ReadOnlySpan<byte> source,
        ReadOnlySpan<byte> sessionKey,
        out InputPacket packet,
        out string? error)
    {
        packet = default;
        error = null;

        if (source.Length != PacketSize)
        {
            error = $"Invalid packet length {source.Length} (expected {PacketSize}).";
            return false;
        }

        if (sessionKey.Length < 16)
        {
            error = "Invalid session key.";
            return false;
        }

        ushort magic = BinaryPrimitives.ReadUInt16LittleEndian(source[0..2]);
        if (magic != Magic)
        {
            error = $"Invalid magic 0x{magic:X4}.";
            return false;
        }

        byte version = source[2];
        if (version != ProtocolVersion)
        {
            error = $"Unsupported protocol version {version}.";
            return false;
        }

        byte rawType = source[3];
        if (rawType < (byte)PacketType.InputSnapshot || rawType > (byte)PacketType.Disconnect)
        {
            error = $"Unknown packet type {rawType}.";
            return false;
        }

        Span<byte> expectedMac = stackalloc byte[32];
        HMACSHA256.HashData(sessionKey, source[..SignedPayloadLength], expectedMac);
        if (!CryptographicOperations.FixedTimeEquals(expectedMac[..HmacTagLength], source[SignedPayloadLength..PacketSize]))
        {
            error = "HMAC authentication failed.";
            return false;
        }

        var state = new XInputGamepadState(
            LeftStickX: BinaryPrimitives.ReadInt16LittleEndian(source[20..22]),
            LeftStickY: BinaryPrimitives.ReadInt16LittleEndian(source[22..24]),
            RightStickX: BinaryPrimitives.ReadInt16LittleEndian(source[24..26]),
            RightStickY: BinaryPrimitives.ReadInt16LittleEndian(source[26..28]),
            LeftTrigger: source[28],
            RightTrigger: source[29],
            Buttons: (XboxButtons)BinaryPrimitives.ReadUInt16LittleEndian(source[30..32]));

        byte rawProfile = source[32];
        var profile = rawProfile <= (byte)ControllerProfileId.RocketLeague
            ? (ControllerProfileId)rawProfile
            : ControllerProfileId.Custom;

        packet = new InputPacket(
            Type: (PacketType)rawType,
            SessionId: BinaryPrimitives.ReadUInt32LittleEndian(source[4..8]),
            Sequence: BinaryPrimitives.ReadUInt32LittleEndian(source[8..12]),
            TimestampUs: BinaryPrimitives.ReadUInt64LittleEndian(source[12..20]),
            State: state,
            ProfileId: profile);

        return true;
    }
}

/// <summary>
/// Rejects duplicate and out-of-order stale UDP sequence numbers.
/// </summary>
public sealed class SequenceTracker
{
    private uint _lastSequence;
    private bool _hasSeenAny;

    public void Reset()
    {
        _lastSequence = 0;
        _hasSeenAny = false;
    }

    public bool TryAccept(uint sequence)
    {
        if (sequence == 0)
            return false;

        if (!_hasSeenAny)
        {
            _hasSeenAny = true;
            _lastSequence = sequence;
            return true;
        }

        // Standard RFC 1982 serial number arithmetic (32-bit wrap-safe)
        int delta = unchecked((int)(sequence - _lastSequence));
        if (delta <= 0)
            return false;

        _lastSequence = sequence;
        return true;
    }
}
