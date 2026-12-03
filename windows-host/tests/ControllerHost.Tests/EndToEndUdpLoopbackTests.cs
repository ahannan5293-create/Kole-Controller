using System.Net;
using System.Net.Sockets;
using System.Text.Json;
using ControllerHost.App.Services;
using ControllerHost.Protocol;
using VirtualGamepad.Core;
using Xunit;

namespace ControllerHost.Tests;

public class EndToEndUdpLoopbackTests : IDisposable
{
    private readonly string _tempDir;

    public EndToEndUdpLoopbackTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), $"wxc_e2e_{Guid.NewGuid():N}");
        Directory.CreateDirectory(_tempDir);
    }

    private sealed class LoopbackMockBackend : IVirtualGamepadBackend
    {
        public LoopbackMockGamepad Pad { get; } = new();
        public VirtualGamepadBackendKind Kind => VirtualGamepadBackendKind.HidMaestro;
        public string DisplayName => "Loopback Mock";
        public bool RequiresElevationAtRuntime => false;

        public DriverStatusInfo ProbeStatus() => new(
            Kind, VirtualGamepadHealthState.ReadyDisconnected, true, true, false, "1.0", "Ready", "");

        public DriverInstallConsentRequest GetInstallConsentInfo() =>
            new(Kind, DisplayName, "Summary", "Disclosure", false);

        public Task<DriverInstallResult> InstallDriverWithConsentAsync(bool userExplicitlyConsented, CancellationToken ct = default) =>
            Task.FromResult(new DriverInstallResult(true, false, "OK"));

        public IVirtualGamepad CreateGamepad() => Pad;
    }

    private sealed class LoopbackMockGamepad : IVirtualGamepad
    {
        public VirtualGamepadBackendKind BackendKind => VirtualGamepadBackendKind.HidMaestro;
        public GamepadCapabilities Capabilities => GamepadCapabilities.FullXbox360;
        public bool IsConnected { get; private set; }
        public int? XInputUserIndex => IsConnected ? 0 : null;
        public XInputGamepadState LastSubmittedState { get; private set; }
        public event EventHandler<RumbleFeedbackEvent>? RumbleReceived { add { } remove { } }

        public void Connect() => IsConnected = true;
        public void SubmitState(in XInputGamepadState state) => LastSubmittedState = state;
        public void ResetToNeutral() => LastSubmittedState = XInputGamepadState.Neutral;
        public void Disconnect()
        {
            ResetToNeutral();
            IsConnected = false;
        }
        public void Dispose() => Disconnect();
    }

    [Fact]
    public async Task FullLoopback_PairStreamPingAndNeutralizeOnDisconnect()
    {
        var settingsSvc = new HostSettingsService(_tempDir);
        settingsSvc.Current.DiscoveryBroadcastEnabled = false;
        settingsSvc.Current.ControlPort = GetFreeTcpPort();
        settingsSvc.Current.InputPort = GetFreeUdpPort();
        settingsSvc.Current.DiscoveryPort = GetFreeUdpPort();

        var pairingSvc = new PairingService(_tempDir);
        var backend = new LoopbackMockBackend();
        using var manager = new VirtualGamepadManager([backend]) { WatchdogTimeoutMs = 200 };
        var (connected, _) = manager.ConnectVirtualController();
        Assert.True(connected);

        using var receiver = new NetworkReceiverService(pairingSvc, settingsSvc, manager);
        receiver.Start();
        await Task.Delay(80);

        // 1. Pair over TCP
        using var tcp = new TcpClient();
        await tcp.ConnectAsync(IPAddress.Loopback, settingsSvc.Current.ControlPort);
        var stream = tcp.GetStream();

        await ControlFraming.WriteMessageAsync(stream, new ControlEnvelope(
            Type: "PAIR_REQUEST",
            ProtocolVersion: 1,
            DeviceId: "android-e2e",
            DeviceName: "Test Phone",
            Pin: pairingSvc.CurrentPin), CancellationToken.None);

        var pairResp = await ControlFraming.ReadMessageAsync(stream, CancellationToken.None);
        Assert.NotNull(pairResp);
        Assert.True(pairResp!.Accepted);
        var sessionKey = Convert.FromBase64String(pairResp.SessionKeyBase64!);
        uint sessionId = pairResp.SessionId!.Value;

        // 2. Stream authenticated UDP input snapshot + Ping/Pong
        using var udp = new UdpClient(0);
        var targetEp = new IPEndPoint(IPAddress.Loopback, settingsSvc.Current.InputPort);

        var inputPkt = new InputPacket(
            PacketType.InputSnapshot,
            sessionId,
            Sequence: 1,
            TimestampUs: 1000,
            State: new XInputGamepadState(-16384, 0, 8192, 0, 128, 255, XboxButtons.A),
            ProfileId: ControllerProfileId.ForzaHorizon);

        var bytes = new byte[ProtocolPacketCodec.PacketSize];
        ProtocolPacketCodec.WritePacket(bytes, inputPkt, sessionKey);
        await udp.SendAsync(bytes, targetEp);

        // Stale sequence (1 again) should be rejected while seq 2 is accepted
        await Task.Delay(40);
        Assert.Equal((byte)255, backend.Pad.LastSubmittedState.RightTrigger);
        Assert.Equal((byte)128, backend.Pad.LastSubmittedState.LeftTrigger);
        Assert.Equal((short)-16384, backend.Pad.LastSubmittedState.LeftStickX);
        Assert.Equal(XboxButtons.A, backend.Pad.LastSubmittedState.Buttons);

        // Send Ping (seq 2) and verify Pong
        var pingPkt = inputPkt with { Type = PacketType.Ping, Sequence = 2, TimestampUs = 777777 };
        ProtocolPacketCodec.WritePacket(bytes, pingPkt, sessionKey);
        await udp.SendAsync(bytes, targetEp);

        var pongResult = await udp.ReceiveAsync().WaitAsync(TimeSpan.FromSeconds(2));
        Assert.True(ProtocolPacketCodec.TryReadAndVerify(pongResult.Buffer, sessionKey, out var pongDecoded, out _));
        Assert.Equal(PacketType.Pong, pongDecoded.Type);
        Assert.Equal(777777UL, pongDecoded.TimestampUs);

        // 3. Send Disconnect -> neutralizes controller immediately
        var discPkt = inputPkt with { Type = PacketType.Disconnect, Sequence = 3 };
        ProtocolPacketCodec.WritePacket(bytes, discPkt, sessionKey);
        await udp.SendAsync(bytes, targetEp);
        await Task.Delay(50);

        Assert.Equal(XInputGamepadState.Neutral, backend.Pad.LastSubmittedState);
    }

    private static int GetFreeTcpPort()
    {
        var l = new TcpListener(IPAddress.Loopback, 0);
        l.Start();
        int port = ((IPEndPoint)l.LocalEndpoint).Port;
        l.Stop();
        return port;
    }

    private static int GetFreeUdpPort()
    {
        using var u = new UdpClient(0);
        return ((IPEndPoint)u.Client.LocalEndPoint!).Port;
    }

    public void Dispose()
    {
        try { Directory.Delete(_tempDir, true); } catch { }
    }
}
