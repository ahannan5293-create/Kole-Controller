using System.Diagnostics;
using System.Net.Http;
using ControllerHost.Protocol;
using Nefarius.ViGEm.Client;
using Nefarius.ViGEm.Client.Exceptions;
using Nefarius.ViGEm.Client.Targets;
using Nefarius.ViGEm.Client.Targets.Xbox360;

namespace VirtualGamepad.Core;

/// <summary>
/// Legacy-compatible ViGEmBus v1.22.0 backend (WHQL-signed KMDF virtual Xbox 360 bus driver).
/// Upstream nefarius/ViGEmBus is archived/retired; kept behind IVirtualGamepad as a fallback
/// when the user prefers WHQL signing or non-elevated runtime operation after one-time install.
/// </summary>
public sealed class ViGEmVirtualGamepadBackend : IVirtualGamepadBackend
{
    public const string ViGEmBusReleaseUrl =
        "https://github.com/nefarius/ViGEmBus/releases/download/v1.22.0/ViGEmBus_1.22.0_x64_x86_arm64.exe";

    public VirtualGamepadBackendKind Kind => VirtualGamepadBackendKind.ViGEmBus;
    public string DisplayName => "ViGEmBus v1.22.0 (Legacy WHQL Kernel Bus)";
    public bool RequiresElevationAtRuntime => false;

    public DriverStatusInfo ProbeStatus()
    {
        var diag = DriverDiagnostics.ProbeSystem();
        if (!diag.IsViGEmBusInstalled)
        {
            return new DriverStatusInfo(
                Backend: Kind,
                HealthState: VirtualGamepadHealthState.DriverMissing,
                IsDriverInstalled: false,
                IsProcessElevated: diag.IsProcessElevated,
                RequiresElevationToOperate: false,
                DriverVersion: "Not Installed",
                StatusMessage: "ViGEmBus driver is not installed on this system.",
                MaintenanceNotice: "Upstream project (nefarius/ViGEmBus) is retired/archived at v1.22.0 (BSD-3-Clause, WHQL-signed).");
        }

        try
        {
            using var client = new ViGEmClient();
            return new DriverStatusInfo(
                Backend: Kind,
                HealthState: VirtualGamepadHealthState.ReadyDisconnected,
                IsDriverInstalled: true,
                IsProcessElevated: diag.IsProcessElevated,
                RequiresElevationToOperate: false,
                DriverVersion: diag.ViGEmBusVersion ?? "1.22.x",
                StatusMessage: "ViGEmBus driver detected and responsive.",
                MaintenanceNotice: "Upstream project is retired/archived (v1.22.0). Use HIDMaestro for active UMDF2 support.");
        }
        catch (VigemBusNotFoundException ex)
        {
            return new DriverStatusInfo(
                Backend: Kind,
                HealthState: VirtualGamepadHealthState.Error,
                IsDriverInstalled: false,
                IsProcessElevated: diag.IsProcessElevated,
                RequiresElevationToOperate: false,
                DriverVersion: diag.ViGEmBusVersion ?? "Unknown",
                StatusMessage: $"ViGEmBus service detected but bus handle failed: {ex.Message}",
                MaintenanceNotice: "Repair or reinstall ViGEmBus v1.22.0.");
        }
        catch (Exception ex)
        {
            return new DriverStatusInfo(
                Backend: Kind,
                HealthState: VirtualGamepadHealthState.Error,
                IsDriverInstalled: diag.IsViGEmBusInstalled,
                IsProcessElevated: diag.IsProcessElevated,
                RequiresElevationToOperate: false,
                DriverVersion: diag.ViGEmBusVersion ?? "Unknown",
                StatusMessage: $"ViGEmBus probe error: {ex.Message}",
                MaintenanceNotice: "Check Device Manager -> System devices -> Nefarius Virtual Gamepad Emulation Bus.");
        }
    }

    public DriverInstallConsentRequest GetInstallConsentInfo() => new(
        Backend: Kind,
        DriverDisplayName: "Nefarius ViGEmBus v1.22.0 (BSD-3-Clause, WHQL-signed)",
        Summary: "Downloads the official ViGEmBus v1.22.0 installer from GitHub and launches it with an explicit Windows UAC administrator prompt. Once installed, non-elevated apps can emulate Xbox 360 controllers.",
        SecurityAndSigningDisclosure: "Kernel-mode KMDF driver signed by Microsoft WHQL. Upstream project is archived/retired (no future updates). Will never install silently; standard installer UI + UAC will appear.",
        RequiresAdministratorElevation: true);

    public async Task<DriverInstallResult> InstallDriverWithConsentAsync(bool userExplicitlyConsented, CancellationToken ct = default)
    {
        if (!userExplicitlyConsented)
        {
            return new DriverInstallResult(false, true, "Driver installation aborted: explicit user consent not granted.");
        }

        var installerPath = Path.Combine(Path.GetTempPath(), "ViGEmBus_1.22.0_x64_x86_arm64.exe");
        try
        {
            using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(5) };
            http.DefaultRequestHeaders.UserAgent.ParseAdd("WirelessXboxControllerHost/1.0");
            await using (var stream = await http.GetStreamAsync(ViGEmBusReleaseUrl, ct))
            await using (var fs = File.Create(installerPath))
            {
                await stream.CopyToAsync(fs, ct);
            }

            var psi = new ProcessStartInfo(installerPath)
            {
                UseShellExecute = true,
                Verb = "runas",
            };

            using var proc = Process.Start(psi);
            if (proc == null)
            {
                return new DriverInstallResult(false, false, "Failed to launch ViGEmBus installer.");
            }

            await proc.WaitForExitAsync(ct);
            if (proc.ExitCode != 0)
            {
                return new DriverInstallResult(false, proc.ExitCode == 1602, $"ViGEmBus installer exited with code {proc.ExitCode}.");
            }

            var status = ProbeStatus();
            return status.IsDriverInstalled
                ? new DriverInstallResult(true, false, $"ViGEmBus {status.DriverVersion} installed and verified.")
                : new DriverInstallResult(false, false, "Installer completed, but ViGEmBus handle could not be opened yet.");
        }
        catch (System.ComponentModel.Win32Exception ex) when (ex.NativeErrorCode == 1223)
        {
            return new DriverInstallResult(false, true, "Administrator UAC authorization was declined by the user.");
        }
        catch (Exception ex)
        {
            return new DriverInstallResult(false, false, $"ViGEmBus installation failed: {ex.Message}");
        }
    }

    public IVirtualGamepad CreateGamepad() => new ViGEmXbox360Gamepad();
}

internal sealed class ViGEmXbox360Gamepad : IVirtualGamepad
{
    private readonly object _sync = new();
    private ViGEmClient? _client;
    private IXbox360Controller? _controller;
    private bool _disposed;

    public VirtualGamepadBackendKind BackendKind => VirtualGamepadBackendKind.ViGEmBus;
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

            var client = new ViGEmClient();
            var controller = client.CreateXbox360Controller();
            controller.AutoSubmitReport = false;
            controller.FeedbackReceived += OnFeedbackReceived;
            controller.Connect();

            _client = client;
            _controller = controller;
            IsConnected = true;

            try
            {
                XInputUserIndex = controller.UserIndex;
            }
            catch
            {
                XInputUserIndex = null;
            }

            SubmitStateInternal(XInputGamepadState.Neutral);
        }
    }

    private void OnFeedbackReceived(object? sender, Xbox360FeedbackReceivedEventArgs e)
    {
        RumbleReceived?.Invoke(this, new RumbleFeedbackEvent(e.LargeMotor, e.SmallMotor));
    }

    public void SubmitState(in XInputGamepadState state)
    {
        lock (_sync)
        {
            if (_disposed || !IsConnected || _controller == null) return;
            SubmitStateInternal(state);
        }
    }

    private void SubmitStateInternal(in XInputGamepadState state)
    {
        if (_controller == null) return;

        _controller.SetAxisValue(Xbox360Axis.LeftThumbX, state.LeftStickX);
        _controller.SetAxisValue(Xbox360Axis.LeftThumbY, state.LeftStickY);
        _controller.SetAxisValue(Xbox360Axis.RightThumbX, state.RightStickX);
        _controller.SetAxisValue(Xbox360Axis.RightThumbY, state.RightStickY);

        _controller.SetSliderValue(Xbox360Slider.LeftTrigger, state.LeftTrigger);
        _controller.SetSliderValue(Xbox360Slider.RightTrigger, state.RightTrigger);

        var b = state.Buttons;
        _controller.SetButtonState(Xbox360Button.Up, b.HasFlag(XboxButtons.DPadUp));
        _controller.SetButtonState(Xbox360Button.Down, b.HasFlag(XboxButtons.DPadDown));
        _controller.SetButtonState(Xbox360Button.Left, b.HasFlag(XboxButtons.DPadLeft));
        _controller.SetButtonState(Xbox360Button.Right, b.HasFlag(XboxButtons.DPadRight));
        _controller.SetButtonState(Xbox360Button.Start, b.HasFlag(XboxButtons.Start));
        _controller.SetButtonState(Xbox360Button.Back, b.HasFlag(XboxButtons.Back));
        _controller.SetButtonState(Xbox360Button.LeftThumb, b.HasFlag(XboxButtons.LeftThumb));
        _controller.SetButtonState(Xbox360Button.RightThumb, b.HasFlag(XboxButtons.RightThumb));
        _controller.SetButtonState(Xbox360Button.LeftShoulder, b.HasFlag(XboxButtons.LeftShoulder));
        _controller.SetButtonState(Xbox360Button.RightShoulder, b.HasFlag(XboxButtons.RightShoulder));
        _controller.SetButtonState(Xbox360Button.A, b.HasFlag(XboxButtons.A));
        _controller.SetButtonState(Xbox360Button.B, b.HasFlag(XboxButtons.B));
        _controller.SetButtonState(Xbox360Button.X, b.HasFlag(XboxButtons.X));
        _controller.SetButtonState(Xbox360Button.Y, b.HasFlag(XboxButtons.Y));

        _controller.SubmitReport();
        LastSubmittedState = state;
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
                _controller?.Disconnect();
            }
            catch
            {
                // Best effort cleanup
            }
            finally
            {
                if (_controller != null)
                {
                    _controller.FeedbackReceived -= OnFeedbackReceived;
                }
                _client?.Dispose();
                _controller = null;
                _client = null;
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
