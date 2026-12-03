using System.Diagnostics;
using ControllerHost.Protocol;

namespace VirtualGamepad.Core;

public sealed record VirtualGamepadSnapshot(
    VirtualGamepadBackendKind ActiveBackend,
    VirtualGamepadHealthState HealthState,
    bool IsDriverInstalled,
    bool IsProcessElevated,
    bool IsControllerConnected,
    int? XInputUserIndex,
    string StatusMessage,
    XInputGamepadState LastSubmittedState,
    XInputSlotReading? LiveXInputReading,
    long PacketsAppliedCount,
    double MeasuredUpdateHz);

/// <summary>
/// Coordinates backend selection, virtual controller lifecycle, watchdog auto-neutralization,
/// and independent OS XInput verification.
/// </summary>
public sealed class VirtualGamepadManager : IDisposable
{
    private readonly Dictionary<VirtualGamepadBackendKind, IVirtualGamepadBackend> _backends = new();
    private readonly object _sync = new();
    private readonly Timer _watchdogTimer;
    private readonly Stopwatch _rateWindowWatch = Stopwatch.StartNew();

    private IVirtualGamepadBackend? _selectedBackend;
    private IVirtualGamepad? _activeGamepad;
    private long _lastInputTickMs;
    private long _packetsApplied;
    private long _windowPacketCount;
    private double _measuredHz;
    private bool _watchdogNeutralized;
    private bool _disposed;

    public int WatchdogTimeoutMs { get; set; } = 200;

    public event EventHandler<RumbleFeedbackEvent>? RumbleReceived;

    public VirtualGamepadManager(IEnumerable<IVirtualGamepadBackend> backends)
    {
        foreach (var backend in backends)
        {
            _backends[backend.Kind] = backend;
        }

        _selectedBackend = SelectBestDefaultBackend();
        _watchdogTimer = new Timer(OnWatchdogTick, null, 40, 40);
    }

    public IReadOnlyCollection<IVirtualGamepadBackend> AvailableBackends => _backends.Values;

    public VirtualGamepadBackendKind SelectedBackendKind => _selectedBackend?.Kind ?? VirtualGamepadBackendKind.None;

    private IVirtualGamepadBackend? SelectBestDefaultBackend()
    {
        // Prefer an installed & operational backend first
        foreach (var kind in new[] { VirtualGamepadBackendKind.HidMaestro, VirtualGamepadBackendKind.ViGEmBus })
        {
            if (_backends.TryGetValue(kind, out var b))
            {
                var st = b.ProbeStatus();
                if (st.IsDriverInstalled && (!st.RequiresElevationToOperate || st.IsProcessElevated))
                    return b;
            }
        }

        if (_backends.TryGetValue(VirtualGamepadBackendKind.HidMaestro, out var hm))
            return hm;
        if (_backends.TryGetValue(VirtualGamepadBackendKind.ViGEmBus, out var vigem))
            return vigem;

        return _backends.Values.FirstOrDefault();
    }

    public void SelectBackend(VirtualGamepadBackendKind kind)
    {
        lock (_sync)
        {
            if (!_backends.TryGetValue(kind, out var backend))
                throw new InvalidOperationException($"Backend {kind} is not registered.");

            if (_selectedBackend?.Kind == kind) return;

            DisconnectControllerInternal();
            _selectedBackend = backend;
        }
    }

    public DriverStatusInfo ProbeSelectedBackend()
    {
        lock (_sync)
        {
            if (_selectedBackend == null)
            {
                return new DriverStatusInfo(
                    VirtualGamepadBackendKind.None,
                    VirtualGamepadHealthState.DriverMissing,
                    false,
                    DriverDiagnostics.IsCurrentProcessElevated(),
                    false,
                    "None",
                    "No virtual gamepad backend registered.",
                    string.Empty);
            }
            return _selectedBackend.ProbeStatus();
        }
    }

    public DriverInstallConsentRequest? GetInstallConsentInfo(VirtualGamepadBackendKind kind)
    {
        lock (_sync)
        {
            return _backends.TryGetValue(kind, out var b) ? b.GetInstallConsentInfo() : null;
        }
    }

    public Task<DriverInstallResult> InstallDriverWithConsentAsync(
        VirtualGamepadBackendKind kind,
        bool userExplicitlyConsented,
        CancellationToken ct = default)
    {
        IVirtualGamepadBackend? backend;
        lock (_sync)
        {
            _backends.TryGetValue(kind, out backend);
        }

        if (backend == null)
            return Task.FromResult(new DriverInstallResult(false, false, $"Backend {kind} not available."));

        return backend.InstallDriverWithConsentAsync(userExplicitlyConsented, ct);
    }

    public (bool Success, string Message) ConnectVirtualController()
    {
        lock (_sync)
        {
            ObjectDisposedException.ThrowIf(_disposed, this);

            if (_selectedBackend == null)
                return (false, "No virtual gamepad backend selected.");

            if (_activeGamepad?.IsConnected == true)
                return (true, $"Virtual controller already connected via {_selectedBackend.DisplayName}.");

            var status = _selectedBackend.ProbeStatus();
            if (!status.IsDriverInstalled)
                return (false, $"Cannot connect: {status.StatusMessage}");

            if (status.RequiresElevationToOperate && !status.IsProcessElevated)
                return (false, $"Cannot connect: {status.StatusMessage}");

            try
            {
                var pad = _selectedBackend.CreateGamepad();
                pad.RumbleReceived += OnPadRumble;
                pad.Connect();
                _activeGamepad = pad;
                _lastInputTickMs = Environment.TickCount64;
                _watchdogNeutralized = false;

                var slotMsg = pad.XInputUserIndex.HasValue ? $" (XInput Slot {pad.XInputUserIndex.Value})" : string.Empty;
                return (true, $"Virtual Xbox 360 controller connected via {_selectedBackend.DisplayName}{slotMsg}.");
            }
            catch (Exception ex)
            {
                return (false, $"Failed to create virtual controller: {ex.Message}");
            }
        }
    }

    public void DisconnectVirtualController()
    {
        lock (_sync)
        {
            DisconnectControllerInternal();
        }
    }

    private void DisconnectControllerInternal()
    {
        if (_activeGamepad != null)
        {
            _activeGamepad.RumbleReceived -= OnPadRumble;
            _activeGamepad.Dispose();
            _activeGamepad = null;
        }
        _measuredHz = 0;
        _windowPacketCount = 0;
    }

    public void SubmitState(in XInputGamepadState state)
    {
        lock (_sync)
        {
            if (_disposed || _activeGamepad == null || !_activeGamepad.IsConnected)
                return;

            _activeGamepad.SubmitState(state);
            _lastInputTickMs = Environment.TickCount64;
            _watchdogNeutralized = false;
            _packetsApplied++;
            _windowPacketCount++;

            if (_rateWindowWatch.ElapsedMilliseconds >= 500)
            {
                _measuredHz = _windowPacketCount * 1000.0 / _rateWindowWatch.ElapsedMilliseconds;
                _windowPacketCount = 0;
                _rateWindowWatch.Restart();
            }
        }
    }

    public void ResetToNeutral()
    {
        lock (_sync)
        {
            _activeGamepad?.ResetToNeutral();
        }
    }

    private void OnWatchdogTick(object? state)
    {
        lock (_sync)
        {
            if (_disposed || _activeGamepad == null || !_activeGamepad.IsConnected)
                return;

            long elapsed = Environment.TickCount64 - _lastInputTickMs;
            if (elapsed > WatchdogTimeoutMs && !_watchdogNeutralized)
            {
                _activeGamepad.ResetToNeutral();
                _watchdogNeutralized = true;
                _measuredHz = 0;
                _windowPacketCount = 0;
            }
        }
    }

    private void OnPadRumble(object? sender, RumbleFeedbackEvent e)
    {
        RumbleReceived?.Invoke(this, e);
    }

    public VirtualGamepadSnapshot CaptureSnapshot()
    {
        lock (_sync)
        {
            var driverStatus = ProbeSelectedBackend();
            bool connected = _activeGamepad?.IsConnected == true;
            int? slot = _activeGamepad?.XInputUserIndex;

            XInputSlotReading? xinputReading = null;
            if (connected)
            {
                if (slot.HasValue && slot.Value >= 0 && slot.Value <= 3)
                {
                    xinputReading = XInputReader.ReadSlot(slot.Value);
                }
                else
                {
                    var all = XInputReader.ReadAllSlots();
                    xinputReading = all.FirstOrDefault(s => s.IsConnected);
                    if (xinputReading is { IsConnected: true })
                        slot = xinputReading.Value.SlotIndex;
                }
            }

            var effectiveHealth = connected
                ? VirtualGamepadHealthState.Connected
                : driverStatus.HealthState;

            string statusMsg = connected
                ? $"Connected ({_selectedBackend?.DisplayName})" + (slot.HasValue ? $" • XInput #{slot.Value + 1}" : " • Verifying XInput slot...")
                : driverStatus.StatusMessage;

            return new VirtualGamepadSnapshot(
                ActiveBackend: driverStatus.Backend,
                HealthState: effectiveHealth,
                IsDriverInstalled: driverStatus.IsDriverInstalled,
                IsProcessElevated: driverStatus.IsProcessElevated,
                IsControllerConnected: connected,
                XInputUserIndex: slot,
                StatusMessage: statusMsg,
                LastSubmittedState: _activeGamepad?.LastSubmittedState ?? XInputGamepadState.Neutral,
                LiveXInputReading: xinputReading,
                PacketsAppliedCount: _packetsApplied,
                MeasuredUpdateHz: _measuredHz);
        }
    }

    public void Dispose()
    {
        lock (_sync)
        {
            if (_disposed) return;
            _disposed = true;
            _watchdogTimer.Dispose();
            DisconnectControllerInternal();
        }
    }
}
