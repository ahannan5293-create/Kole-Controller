using System.Security.Cryptography;
using System.Text.Json;
using ControllerHost.Protocol;
using Xunit;

namespace ControllerHost.Tests;

public class ProtocolPacketTests
{
    private static readonly byte[] TestKey = Convert.FromBase64String("AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=");

    [Fact]
    public void RoundTrip_ValidPacket_VerifiesAndDecodes()
    {
        var original = new InputPacket(
            Type: PacketType.InputSnapshot,
            SessionId: 1001,
            Sequence: 42,
            TimestampUs: 12345678UL,
            State: new XInputGamepadState(
                LeftStickX: -16384,
                LeftStickY: 0,
                RightStickX: 8192,
                RightStickY: 0,
                LeftTrigger: 128,
                RightTrigger: 255,
                Buttons: XboxButtons.A | XboxButtons.Start),
            ProfileId: ControllerProfileId.ForzaHorizon);

        Span<byte> buffer = stackalloc byte[ProtocolPacketCodec.PacketSize];
        ProtocolPacketCodec.WritePacket(buffer, original, TestKey);

        bool ok = ProtocolPacketCodec.TryReadAndVerify(buffer, TestKey, out var decoded, out var error);
        Assert.True(ok, error);
        Assert.Equal(original, decoded);
    }

    [Fact]
    public void TamperedPacket_FailsHmacVerification()
    {
        var original = new InputPacket(
            PacketType.InputSnapshot,
            1001,
            1,
            100,
            XInputGamepadState.Neutral,
            ControllerProfileId.RocketLeague);

        Span<byte> buffer = stackalloc byte[ProtocolPacketCodec.PacketSize];
        ProtocolPacketCodec.WritePacket(buffer, original, TestKey);
        buffer[29] ^= 0xFF; // flip rightTrigger byte

        bool ok = ProtocolPacketCodec.TryReadAndVerify(buffer, TestKey, out _, out var error);
        Assert.False(ok);
        Assert.Contains("HMAC", error);
    }

    [Fact]
    public void WrongKey_FailsHmacVerification()
    {
        var original = new InputPacket(
            PacketType.Heartbeat,
            1001,
            1,
            100,
            XInputGamepadState.Neutral,
            ControllerProfileId.GtaV);

        Span<byte> buffer = stackalloc byte[ProtocolPacketCodec.PacketSize];
        ProtocolPacketCodec.WritePacket(buffer, original, TestKey);

        var wrongKey = RandomNumberGenerator.GetBytes(32);
        bool ok = ProtocolPacketCodec.TryReadAndVerify(buffer, wrongKey, out _, out _);
        Assert.False(ok);
    }

    [Fact]
    public void SequenceTracker_RejectsStaleAndDuplicateSequences()
    {
        var tracker = new SequenceTracker();
        Assert.False(tracker.TryAccept(0));
        Assert.True(tracker.TryAccept(1));
        Assert.False(tracker.TryAccept(1));
        Assert.True(tracker.TryAccept(5));
        Assert.False(tracker.TryAccept(3));
        Assert.False(tracker.TryAccept(4));
        Assert.True(tracker.TryAccept(6));
    }

    [Fact]
    public void SharedProtocolVectors_AllEncodeAndVerify()
    {
        var vectorPath = Path.GetFullPath(Path.Combine(
            AppContext.BaseDirectory, "..", "..", "..", "..", "..", "..", "shared-protocol", "test_vectors.json"));
        Assert.True(File.Exists(vectorPath), $"Missing shared test vectors at {vectorPath}");

        using var doc = JsonDocument.Parse(File.ReadAllText(vectorPath));
        Span<byte> buf = stackalloc byte[ProtocolPacketCodec.PacketSize];
        foreach (var v in doc.RootElement.GetProperty("vectors").EnumerateArray())
        {
            var key = Convert.FromBase64String(v.GetProperty("sessionKeyBase64").GetString()!);
            var pkt = new InputPacket(
                Type: (PacketType)v.GetProperty("packetType").GetByte(),
                SessionId: v.GetProperty("sessionId").GetUInt32(),
                Sequence: v.GetProperty("sequence").GetUInt32(),
                TimestampUs: v.GetProperty("timestampUs").GetUInt64(),
                State: new XInputGamepadState(
                    LeftStickX: v.GetProperty("leftStickX").GetInt16(),
                    LeftStickY: v.GetProperty("leftStickY").GetInt16(),
                    RightStickX: v.GetProperty("rightStickX").GetInt16(),
                    RightStickY: v.GetProperty("rightStickY").GetInt16(),
                    LeftTrigger: v.GetProperty("leftTrigger").GetByte(),
                    RightTrigger: v.GetProperty("rightTrigger").GetByte(),
                    Buttons: (XboxButtons)v.GetProperty("buttons").GetUInt16()),
                ProfileId: (ControllerProfileId)v.GetProperty("profileIdCode").GetByte());

            ProtocolPacketCodec.WritePacket(buf, pkt, key);
            Assert.True(ProtocolPacketCodec.TryReadAndVerify(buf, key, out var decoded, out var err), err);
            Assert.Equal(pkt, decoded);
        }
    }
}
