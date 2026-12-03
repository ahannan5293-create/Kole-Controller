using ControllerHost.Protocol;
using HIDMaestro;

namespace VirtualGamepad.Core;

/// <summary>
/// Primary virtual Xbox 360 backend using HIDMaestro v2.4.2 (MIT License).
/// Runs purely in user mode via Windows UMDF2 (mshidumdf + WUDFRd + XUSB companion)
/// on Windows 11 x64 — zero custom kernel drivers.
/// Requires Administrator elevation at runtime to create devices and explicit
/// user consent before installing its locally signed driver package.
/// </summary>
public sealed class HidMaestroVirtualGamepadBackend : IVirtualGamepadBackend
{
    public const string DefaultXboxProfileId = "xbox-360-wired";

    public VirtualGamepadBackendKind Kind => VirtualGamepadBackendKind.HidMaestro;
    public string DisplayName => "HIDMaestro UMDF2 (Xbox 360 Wired)";
    public bool RequiresElevationAtRuntime => true;

    public DriverStatusInfo ProbeStatus()
    {
        var diag = DriverDiagnostics.ProbeSystem();
        bool installed = diag.IsHidMaestroDriverStaged;
        try
        {
            using var ctx = new HMContext();
            installed = installed || ctx.IsDriverInstalled;
        }
        catch
        {
            // Fall back to DriverStore probe when non-elevated or restricted
        }

        if (!installed)
        {
            return new DriverStatusInfo(
                Backend: Kind,
                HealthState: VirtualGamepadHealthState.DriverMissing,
                IsDriverInstalled: false,
                IsProcessElevated: diag.IsProcessElevated,
                RequiresElevationToOperate: true,
                DriverVersion: "Not Installed",
                StatusMessage: "HIDMaestro UMDF2 driver is not installed. Explicit consent + Administrator UAC required to install.",
                MaintenanceNotice: "Active MIT-licensed user-mode UMDF2 driver (no custom kernel driver on x64).");
        }

        if (!diag.IsProcessElevated)
        {
            return new DriverStatusInfo(
                Backend: Kind,
                HealthState: VirtualGamepadHealthState.ElevationRequired,
                IsDriverInstalled: true,
                IsProcessElevated: false,
                RequiresElevationToOperate: true,
                DriverVersion: diag.HidMaestroInfDetails ?? "Staged",
                StatusMessage: "HIDMaestro UMDF2 driver is installed, but Administrator elevation is required to create virtual Xbox devices.",
                MaintenanceNotice: "Click 'Restart as Admin' or switch to ViGEmBus if you want non-elevated runtime usage.");
        }

        return new DriverStatusInfo(
            Backend: Kind,
            HealthState: VirtualGamepadHealthState.ReadyDisconnected,
            IsDriverInstalled: true,
            IsProcessElevated: true,
            RequiresElevationToOperate: true,
            DriverVersion: diag.HidMaestroInfDetails ?? "UMDF2 Ready",
            StatusMessage: "HIDMaestro UMDF2 driver installed and process elevated. Ready to connect virtual Xbox 360.",
            MaintenanceNotice: "Active MIT-licensed user-mode UMDF2 driver.");
    }

    public DriverInstallConsentRequest GetInstallConsentInfo() => new(
        Backend: Kind,
        DriverDisplayName: "HIDMaestro UMDF2 Virtual Controller Driver (v2.4.2, MIT)",
        Summary: "Installs the pure user-mode UMDF2 HID minidriver and XUSB Xbox 360 companion from the bundled HIDMaestro.Core.dll via Windows pnputil. No custom kernel driver is installed on x64.",
        SecurityAndSigningDisclosure: "Creates a local self-signed code-signing certificate in LocalMachine\\Root and LocalMachine\\TrustedPublisher so Windows 11 loads the UMDF2 catalog without test-signing boot mode. Requires Administrator UAC elevation.",
        RequiresAdministratorElevation: true);

    public Task<DriverInstallResult> InstallDriverWithConsentAsync(bool userExplicitlyConsented, CancellationToken ct = default)
    {
        if (!userExplicitlyConsented)
        {
            return Task.FromResult(new DriverInstallResult(false, true, "Driver installation aborted: explicit user consent not granted."));
        }

        if (!DriverDiagnostics.IsCurrentProcessElevated())
        {
            bool relaunched = DriverDiagnostics.RestartElevated();
            return Task.FromResult(new DriverInstallResult(
                Succeeded: false,
                UserCancelled: !relaunched,
                Message: relaunched
                    ? "Restarting elevated as Administrator to install HIDMaestro UMDF2 driver. Re-open Settings & Drivers after UAC."
                    : "Administrator UAC elevation is required to install HIDMaestro and was declined."));
        }

        return Task.Run(() =>
        {
            try
            {
                using var ctx = new HMContext();
                ctx.InstallDriver();
                var outcome = ctx.LastDriverInstall?.ToString() ?? "Installed";
                var status = ProbeStatus();
                return status.IsDriverInstalled
                    ? new DriverInstallResult(true, false, $"HIDMaestro UMDF2 driver ready ({outcome}).")
                    : new DriverInstallResult(false, false, $"InstallDriver returned '{outcome}', but driver store probe failed.");
            }
            catch (Exception ex)
            {
                return new DriverInstallResult(false, false, $"HIDMaestro driver installation failed: {ex.Message}");
            }
        }, ct);
    }

    public IVirtualGamepad CreateGamepad() => new HidMaestroXbox360Gamepad();
}

internal sealed class HidMaestroXbox360Gamepad : IVirtualGamepad
{
    private readonly object _sync = new();
    private HMContext? _ctx;
    private HMController? _controller;
    private HMProfile? _profile;
    private bool _disposed;

    public VirtualGamepadBackendKind BackendKind => VirtualGamepadBackendKind.HidMaestro;
    public GamepadCapabilities Capabilities => GamepadCapabilities.FullXbox360;
    public bool IsConnected { get; private set; }
    public int? XInputUserIndex { get; private set; }
    public XInputGamepadState LastSubmittedState { get; private set; }

    public event EventHandler<RumbleFeedbackEvent>? RumbleReceived;

    public void Connect()
    {
        lock (_sync)
        {
            ObjectDisposedException.ThrowIf(_disposed, this);
            if (IsConnected) return;

            var ctx = new HMContext();
            try
            {
                ctx.LoadDefaultProfiles();

                if (!ctx.IsDriverInstalled)
                {
                    throw new InvalidOperationException("HIDMaestro driver is not installed. Explicit consent + installation required first.");
                }

                // Clean up any orphaned devnodes from prior crashed/killed runs without disturbing live owners
                try
                {
                    HMContext.RemoveAllVirtualControllers(preserveInstall: true);
                }
                catch
                {
                    // Best-effort cleanup
                }

                string[] candidateProfiles =
                [
                    HidMaestroVirtualGamepadBackend.DefaultXboxProfileId,
                    "xbox-series-xs-bt",
                ];

                HMController? controller = null;
                HMProfile? selectedProfile = null;
                Exception? lastError = null;

                foreach (var profileId in candidateProfiles)
                {
                    var candidate = ctx.GetProfile(profileId);
                    if (candidate == null) continue;

                    try
                    {
                        // Let HIDMaestro pick a clean transport index automatically so wedged SWD devnodes don't block slot 0
                        controller = ctx.CreateController(candidate);
                        selectedProfile = candidate;
                        break;
                    }
                    catch (Exception ex)
                    {
                        lastError = ex;
                    }
                }

                if (controller == null || selectedProfile == null)
                {
                    throw lastError ?? new InvalidOperationException("Failed to create HIDMaestro Xbox controller.");
                }

                controller.OutputReceived += OnOutputReceived;

                _ctx = ctx;
                _profile = selectedProfile;
                _controller = controller;
                IsConnected = true;

                // Give Windows PnP/XUSB a brief moment to bind XInput slot
                for (int attempt = 0; attempt < 15; attempt++)
                {
                    var active = XInputReader.ReadAllSlots().FirstOrDefault(s => s.IsConnected);
                    if (active.IsConnected)
                    {
                        XInputUserIndex = active.SlotIndex;
                        break;
                    }
                    Thread.Sleep(40);
                }

                SubmitStateInternal(XInputGamepadState.Neutral);
            }
            catch
            {
                ctx.Dispose();
                throw;
            }
        }
    }

    private void OnOutputReceived(HMController sender, HMOutputPacket packet)
    {
        if (packet.Source == HMOutputSource.XInput && packet.Data.Length >= 4)
        {
            var span = packet.Data.Span;
            RumbleReceived?.Invoke(this, new RumbleFeedbackEvent(span[2], span[3]));
        }
    }

    public void SubmitState(in XInputGamepadState state)
    {
        lock (_sync)
        {
            if (_disposed || !IsConnected || _controller == null || _profile == null) return;
            SubmitStateInternal(state);
        }
    }

    private void SubmitStateInternal(in XInputGamepadState state)
    {
        if (_controller == null || _profile == null) return;

        // HIDMaestro axes use [0.0 .. 1.0] with 0.5 center for sticks, 0.0 released for triggers.
        // Note: Standard HID Y axis maps 0.0 = top (Up), 1.0 = bottom (Down); XInput +32767 is Up.
        float lx = NormalizeXInputAxis(state.LeftStickX);
        float ly = 1.0f - NormalizeXInputAxis(state.LeftStickY);
        float rx = NormalizeXInputAxis(state.RightStickX);
        float ry = 1.0f - NormalizeXInputAxis(state.RightStickY);
        float lt = state.LeftTrigger / 255.0f;
        float rt = state.RightTrigger / 255.0f;

        var hmState = new HMGamepadState
        {
            Axes = HMGamepadStateHelpers.StandardAxes(
                _profile,
                leftStickX: lx,
                leftStickY: ly,
                rightStickX: rx,
                rightStickY: ry,
                leftTrigger: lt,
                rightTrigger: rt),
            Buttons = MapButtons(state.Buttons),
            Hat = MapHat(state.Buttons),
        };

        _controller.SubmitState(in hmState);
        LastSubmittedState = state;
    }

    private static float NormalizeXInputAxis(short value)
    {
        float signed = value >= 0 ? value / 32767.0f : value / 32768.0f;
        return Math.Clamp((signed + 1.0f) * 0.5f, 0.0f, 1.0f);
    }

    private static HMButton MapButtons(XboxButtons b)
    {
        HMButton result = HMButton.None;
        if (b.HasFlag(XboxButtons.A)) result |= HMButton.A;
        if (b.HasFlag(XboxButtons.B)) result |= HMButton.B;
        if (b.HasFlag(XboxButtons.X)) result |= HMButton.X;
        if (b.HasFlag(XboxButtons.Y)) result |= HMButton.Y;
        if (b.HasFlag(XboxButtons.LeftShoulder)) result |= HMButton.LeftBumper;
        if (b.HasFlag(XboxButtons.RightShoulder)) result |= HMButton.RightBumper;
        if (b.HasFlag(XboxButtons.Back)) result |= HMButton.Back;
        if (b.HasFlag(XboxButtons.Start)) result |= HMButton.Start;
        if (b.HasFlag(XboxButtons.LeftThumb)) result |= HMButton.LeftStick;
        if (b.HasFlag(XboxButtons.RightThumb)) result |= HMButton.RightStick;
        return result;
    }

    private static HMHat MapHat(XboxButtons b)
    {
        bool up = b.HasFlag(XboxButtons.DPadUp);
        bool down = b.HasFlag(XboxButtons.DPadDown);
        bool left = b.HasFlag(XboxButtons.DPadLeft);
        bool right = b.HasFlag(XboxButtons.DPadRight);

        return (up, right, down, left) switch
        {
            (true, false, false, false) => HMHat.North,
            (true, true, false, false) => HMHat.NorthEast,
            (false, true, false, false) => HMHat.East,
            (false, true, true, false) => HMHat.SouthEast,
            (false, false, true, false) => HMHat.South,
            (false, false, true, true) => HMHat.SouthWest,
            (false, false, false, true) => HMHat.West,
            (true, false, false, true) => HMHat.NorthWest,
            _ => HMHat.None,
        };
    }

    public void ResetToNeutral()
    {
        lock (_sync)
        {
            if (_disposed || !IsConnected) return;
            SubmitStateInternal(XInputGamepadState.Neutral);
        }
    }

    public void Disconnect()
    {
        lock (_sync)
        {
            if (!IsConnected) return;
            try
            {
                SubmitStateInternal(XInputGamepadState.Neutral);
                if (_controller != null)
                {
                    _controller.OutputReceived -= OnOutputReceived;
                    _controller.Dispose();
                }
            }
            catch
            {
                // Best effort cleanup
            }
            finally
            {
                _ctx?.Dispose();
                _controller = null;
                _ctx = null;
                _profile = null;
                IsConnected = false;
                XInputUserIndex = null;
                LastSubmittedState = XInputGamepadState.Neutral;
            }
        }
    }

    public void Dispose()
    {
        lock (_sync)
        {
            if (_disposed) return;
            Disconnect();
            _disposed = true;
        }
    }
}
