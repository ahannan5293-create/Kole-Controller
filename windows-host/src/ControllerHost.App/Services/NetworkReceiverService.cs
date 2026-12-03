using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using ControllerHost.Protocol;
using VirtualGamepad.Core;

namespace ControllerHost.App.Services;

public sealed record NetworkStatusSnapshot(
    bool IsListening,
    bool IsClientConnected,
    string ConnectedDeviceName,
    string ConnectedDeviceIp,
    double InputUpdateHz,
    double LatencyMs,
    string ConnectionQuality,
    long PacketsAccepted,
    long PacketsRejected);

/// <summary>
/// Hosts local UDP discovery beacons, TCP pairing/profile control plane,
/// and authenticated 60-120 Hz UDP input streaming directly into IVirtualGamepad.
/// </summary>
public sealed class NetworkReceiverService : IDisposable
{
    private readonly PairingService _pairingService;
    private readonly HostSettingsService _settingsService;
    private readonly VirtualGamepadManager _gamepadManager;
    private readonly SequenceTracker _sequenceTracker = new();
    private readonly ConcurrentQueue<string> _logs = new();
    private readonly object _sessionSync = new();

    private CancellationTokenSource? _cts;
    private Task? _tcpTask;
    private Task? _udpInputTask;
    private Task? _discoveryTask;

    private TcpListener? _tcpListener;
    private UdpClient? _udpInputClient;
    private UdpClient? _discoveryClient;

    private uint _activeSessionId;
    private byte[]? _activeSessionKey;
    private string _connectedDeviceName = string.Empty;
    private string _connectedDeviceIp = string.Empty;
    private NetworkStream? _activeControlStream;
    private long _lastPacketTickMs;
    private long _packetsAccepted;
    private long _packetsRejected;
    private double _measuredLatencyMs;
    private readonly Stopwatch _hzWatch = Stopwatch.StartNew();
    private long _hzWindowPackets;
    private double _measuredHz;

    public event Action<ControllerProfileId>? RemoteProfileChanged;
    public event Action<string>? LogAppended;

    public NetworkReceiverService(
        PairingService pairingService,
        HostSettingsService settingsService,
        VirtualGamepadManager gamepadManager)
    {
        _pairingService = pairingService;
        _settingsService = settingsService;
        _gamepadManager = gamepadManager;
    }

    public IReadOnlyList<string> RecentLogs => _logs.ToArray();

    public void Start()
    {
        if (_cts != null) return;
        _cts = new CancellationTokenSource();
        var ct = _cts.Token;

        _tcpTask = Task.Run(() => RunTcpControlListenerAsync(ct), ct);
        _udpInputTask = Task.Run(() => RunUdpInputListenerAsync(ct), ct);
        _discoveryTask = Task.Run(() => RunDiscoveryBeaconAsync(ct), ct);
        Log($"Network receiver started (TCP:{_settingsService.Current.ControlPort}, UDP:{_settingsService.Current.InputPort}).");
    }

    public void Stop()
    {
        _cts?.Cancel();
        _tcpListener?.Stop();
        _udpInputClient?.Close();
        _discoveryClient?.Close();
        _cts?.Dispose();
        _cts = null;
        ClearActiveSession("Receiver stopped");
    }

    public async Task NotifyProfileChangedAsync(ControllerProfileId profile)
    {
        NetworkStream? stream;
        lock (_sessionSync)
        {
            stream = _activeControlStream;
        }
        if (stream == null) return;

        try
        {
            await ControlFraming.WriteMessageAsync(stream, new ControlEnvelope(
                Type: "PROFILE_CHANGE",
                ProfileId: ControlFraming.EncodeProfileId(profile)), CancellationToken.None);
        }
        catch
        {
            // Ignore write failure on closing socket
        }
    }

    private async Task RunTcpControlListenerAsync(CancellationToken ct)
    {
        int port = _settingsService.Current.ControlPort;
        try
        {
            _tcpListener = new TcpListener(IPAddress.Any, port);
            _tcpListener.Start();
            while (!ct.IsCancellationRequested)
            {
                var client = await _tcpListener.AcceptTcpClientAsync(ct);
                _ = Task.Run(() => HandleTcpClientAsync(client, ct), ct);
            }
        }
        catch (OperationCanceledException) { }
        catch (Exception ex)
        {
            Log($"TCP listener error on port {port}: {ex.Message}");
        }
    }

    private async Task HandleTcpClientAsync(TcpClient client, CancellationToken ct)
    {
        var remoteIp = (client.Client.RemoteEndPoint as IPEndPoint)?.Address.ToString() ?? "unknown";
        using (client)
        {
            client.NoDelay = true;
            var stream = client.GetStream();
            bool authenticated = false;

            try
            {
                while (!ct.IsCancellationRequested)
                {
                    var msg = await ControlFraming.ReadMessageAsync(stream, ct);
                    if (msg == null) break;

                    if (msg.Type == "PAIR_REQUEST")
                    {
                        var (ok, err, record) = _pairingService.VerifyPinAndPair(msg.DeviceId, msg.DeviceName, msg.Pin);
                        if (!ok || record == null)
                        {
                            Log($"Pairing rejected from {remoteIp}: {err}");
                            await ControlFraming.WriteMessageAsync(stream, new ControlEnvelope(
                                Type: "PAIR_RESPONSE",
                                Accepted: false,
                                Error: err), ct);
                            break;
                        }

                        var sessionId = ActivateSession(record, remoteIp, stream);
                        authenticated = true;
                        Log($"Paired & connected: {record.DeviceName} ({remoteIp}).");
                        await ControlFraming.WriteMessageAsync(stream, new ControlEnvelope(
                            Type: "PAIR_RESPONSE",
                            Accepted: true,
                            SessionId: sessionId,
                            SessionKeyBase64: record.SessionKeyBase64,
                            ActiveProfile: _settingsService.Current.ActiveProfile,
                            TargetHz: _settingsService.Current.TargetUpdateHz), ct);
                    }
                    else if (msg.Type == "AUTH_HELLO")
                    {
                        var (ok, err, record) = _pairingService.VerifyReconnectHmac(msg.DeviceId, msg.NonceBase64, msg.HmacBase64);
                        if (!ok || record == null)
                        {
                            Log($"Auth rejected from {remoteIp}: {err}");
                            await ControlFraming.WriteMessageAsync(stream, new ControlEnvelope(
                                Type: "AUTH_RESPONSE",
                                Accepted: false,
                                Error: err), ct);
                            break;
                        }

                        var sessionId = ActivateSession(record, remoteIp, stream);
                        authenticated = true;
                        Log($"Reconnected: {record.DeviceName} ({remoteIp}).");
                        await ControlFraming.WriteMessageAsync(stream, new ControlEnvelope(
                            Type: "AUTH_RESPONSE",
                            Accepted: true,
                            SessionId: sessionId,
                            ActiveProfile: _settingsService.Current.ActiveProfile,
                            TargetHz: _settingsService.Current.TargetUpdateHz), ct);
                    }
                    else if (authenticated && msg.Type == "PROFILE_CHANGE" && !string.IsNullOrWhiteSpace(msg.ProfileId))
                    {
                        var profile = ControlFraming.ParseProfileId(msg.ProfileId);
                        _settingsService.ActiveProfileId = profile;
                        Log($"Profile switched to {profile} by phone.");
                        RemoteProfileChanged?.Invoke(profile);
                    }
                }
            }
            catch (OperationCanceledException) { }
            catch (Exception ex)
            {
                if (authenticated)
                {
                    Log($"Control connection closed ({remoteIp}): {ex.Message}");
                }
            }
            finally
            {
                if (authenticated)
                {
                    ClearActiveSession($"Phone {remoteIp} disconnected");
                }
            }
        }
    }

    private uint ActivateSession(PairedDeviceRecord record, string remoteIp, NetworkStream controlStream)
    {
        lock (_sessionSync)
        {
            uint sessionId = (uint)RandomNumberGenerator.GetInt32(1, int.MaxValue);
            _activeSessionId = sessionId;
            _activeSessionKey = Convert.FromBase64String(record.SessionKeyBase64);
            _connectedDeviceName = record.DeviceName;
            _connectedDeviceIp = remoteIp;
            _activeControlStream = controlStream;
            _sequenceTracker.Reset();
            _lastPacketTickMs = Environment.TickCount64;
            _packetsAccepted = 0;
            _packetsRejected = 0;
            _hzWindowPackets = 0;
            _hzWatch.Restart();
            return sessionId;
        }
    }

    private void ClearActiveSession(string reason)
    {
        lock (_sessionSync)
        {
            if (_activeSessionKey != null)
            {
                Log($"Session ended: {reason}. Neutralizing virtual controller.");
            }
            _activeSessionKey = null;
            _activeSessionId = 0;
            _connectedDeviceName = string.Empty;
            _connectedDeviceIp = string.Empty;
            _activeControlStream = null;
            _measuredHz = 0;
            _measuredLatencyMs = 0;
        }
        _gamepadManager.ResetToNeutral();
    }

    private async Task RunUdpInputListenerAsync(CancellationToken ct)
    {
        int port = _settingsService.Current.InputPort;
        try
        {
            _udpInputClient = new UdpClient(port);
            Span<byte> pongBuf = stackalloc byte[ProtocolPacketCodec.PacketSize];

            while (!ct.IsCancellationRequested)
            {
                var res = await _udpInputClient.ReceiveAsync(ct);
                byte[]? key;
                uint expectedSession;
                lock (_sessionSync)
                {
                    key = _activeSessionKey;
                    expectedSession = _activeSessionId;
                }

                if (key == null)
                {
                    Interlocked.Increment(ref _packetsRejected);
                    continue;
                }

                if (!ProtocolPacketCodec.TryReadAndVerify(res.Buffer, key, out var packet, out _))
                {
                    Interlocked.Increment(ref _packetsRejected);
                    continue;
                }

                if (packet.SessionId != expectedSession || !_sequenceTracker.TryAccept(packet.Sequence))
                {
                    Interlocked.Increment(ref _packetsRejected);
                    continue;
                }

                _lastPacketTickMs = Environment.TickCount64;
                Interlocked.Increment(ref _packetsAccepted);

                switch (packet.Type)
                {
                    case PacketType.InputSnapshot:
                        _gamepadManager.SubmitState(packet.State);
                        TrackInputRate();
                        break;
                    case PacketType.Heartbeat:
                        break;
                    case PacketType.Ping:
                        var pong = packet with { Type = PacketType.Pong };
                        var outBytes = new byte[ProtocolPacketCodec.PacketSize];
                        ProtocolPacketCodec.WritePacket(outBytes, pong, key);
                        await _udpInputClient.SendAsync(outBytes, res.RemoteEndPoint, ct);
                        break;
                    case PacketType.Disconnect:
                        ClearActiveSession("Client sent Disconnect packet");
                        break;
                }
            }
        }
        catch (OperationCanceledException) { }
        catch (Exception ex)
        {
            Log($"UDP input listener error on port {port}: {ex.Message}");
        }
    }

    private void TrackInputRate()
    {
        _hzWindowPackets++;
        if (_hzWatch.ElapsedMilliseconds >= 500)
        {
            _measuredHz = _hzWindowPackets * 1000.0 / _hzWatch.ElapsedMilliseconds;
            _hzWindowPackets = 0;
            _hzWatch.Restart();
        }
    }

    private async Task RunDiscoveryBeaconAsync(CancellationToken ct)
    {
        int port = _settingsService.Current.DiscoveryPort;
        try
        {
            _discoveryClient = new UdpClient { EnableBroadcast = true };
            var endpoint = new IPEndPoint(IPAddress.Broadcast, port);

            while (!ct.IsCancellationRequested)
            {
                if (_settingsService.Current.DiscoveryBroadcastEnabled)
                {
                    var beacon = new DiscoveryBeacon(
                        Type: "PC_BEACON",
                        ProtocolVersion: 1,
                        HostName: Environment.MachineName,
                        ControlPort: _settingsService.Current.ControlPort,
                        InputPort: _settingsService.Current.InputPort,
                        ActiveProfile: _settingsService.Current.ActiveProfile);
                    var bytes = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(beacon));
                    var targets = new List<IPEndPoint>();
                    foreach (var (ip, mask) in PairingService.GetEligibleLanInterfaces())
                    {
                        byte[] ipBytes = ip.GetAddressBytes();
                        byte[] maskBytes = mask.GetAddressBytes();
                        if (ipBytes.Length == 4 && maskBytes.Length == 4)
                        {
                            var bcastBytes = new byte[4];
                            for (int i = 0; i < 4; i++)
                            {
                                bcastBytes[i] = (byte)(ipBytes[i] | ~maskBytes[i]);
                            }
                            targets.Add(new IPEndPoint(new IPAddress(bcastBytes), port));
                        }
                    }
                    targets.Add(endpoint);

                    foreach (var target in targets.DistinctBy(t => t.Address.ToString()))
                    {
                        try
                        {
                            await _discoveryClient.SendAsync(bytes, target, ct);
                        }
                        catch
                        {
                            // Ignore transient broadcast error on an interface
                        }
                    }
                }
                await Task.Delay(1200, ct);
            }
        }
        catch (OperationCanceledException) { }
        catch (Exception ex)
        {
            Log($"Discovery beacon stopped: {ex.Message}");
        }
    }

    public NetworkStatusSnapshot CaptureSnapshot()
    {
        lock (_sessionSync)
        {
            bool connected = _activeSessionKey != null &&
                             (Environment.TickCount64 - _lastPacketTickMs) < 2500;
            string quality = !connected
                ? "Offline"
                : (_measuredHz >= 55 ? "Excellent" : (_measuredHz >= 30 ? "Fair" : "Degraded"));

            return new NetworkStatusSnapshot(
                IsListening: _cts != null,
                IsClientConnected: connected,
                ConnectedDeviceName: connected ? _connectedDeviceName : "None",
                ConnectedDeviceIp: connected ? _connectedDeviceIp : "--",
                InputUpdateHz: connected ? _measuredHz : 0,
                LatencyMs: _measuredLatencyMs,
                ConnectionQuality: quality,
                PacketsAccepted: _packetsAccepted,
                PacketsRejected: _packetsRejected);
        }
    }

    public void Log(string message)
    {
        var line = $"[{DateTime.Now:HH:mm:ss}] {message}";
        _logs.Enqueue(line);
        while (_logs.Count > 150) _logs.TryDequeue(out _);
        LogAppended?.Invoke(line);
    }

    public void Dispose()
    {
        Stop();
    }
}
