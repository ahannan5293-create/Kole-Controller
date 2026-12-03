using ControllerHost.Protocol;

namespace VirtualGamepad.Core;

public enum VirtualGamepadBackendKind
{
    None = 0,
    HidMaestro = 1,
    ViGEmBus = 2,
}

public enum VirtualGamepadHealthState
{
    DriverMissing = 0,
    ElevationRequired = 1,
    ReadyDisconnected = 2,
    Connected = 3,
    Error = 4,
}

public sealed record GamepadCapabilities(
    bool SupportsLeftStick,
    bool SupportsRightStick,
    bool SupportsAnalogTriggers,
    bool SupportsFaceButtons,
    bool SupportsBumpers,
    bool SupportsDpad,
    bool SupportsStartAndView,
    bool SupportsStickClicks,
    bool SupportsRumbleFeedback,
    string EmulatedDeviceModel)
{
    public static GamepadCapabilities FullXbox360 { get; } = new(
        SupportsLeftStick: true,
        SupportsRightStick: true,
        SupportsAnalogTriggers: true,
        SupportsFaceButtons: true,
        SupportsBumpers: true,
        SupportsDpad: true,
        SupportsStartAndView: true,
        SupportsStickClicks: true,
        SupportsRumbleFeedback: true,
        EmulatedDeviceModel: "Xbox 360 Wired Controller (XInput)");
}

public sealed record DriverStatusInfo(
    VirtualGamepadBackendKind Backend,
    VirtualGamepadHealthState HealthState,
    bool IsDriverInstalled,
    bool IsProcessElevated,
    bool RequiresElevationToOperate,
    string DriverVersion,
    string StatusMessage,
    string MaintenanceNotice);

public sealed record DriverInstallConsentRequest(
    VirtualGamepadBackendKind Backend,
    string DriverDisplayName,
    string Summary,
    string SecurityAndSigningDisclosure,
    bool RequiresAdministratorElevation);

public sealed record DriverInstallResult(
    bool Succeeded,
    bool UserCancelled,
    string Message);

public readonly record struct RumbleFeedbackEvent(
    byte LargeMotor,
    byte SmallMotor);

/// <summary>
/// Replaceable virtual Xbox 360 gamepad abstraction.
/// Implementations must never fake success if the underlying driver is missing or fails.
/// </summary>
public interface IVirtualGamepad : IDisposable
{
    VirtualGamepadBackendKind BackendKind { get; }
    GamepadCapabilities Capabilities { get; }
    bool IsConnected { get; }
    int? XInputUserIndex { get; }
    XInputGamepadState LastSubmittedState { get; }

    event EventHandler<RumbleFeedbackEvent>? RumbleReceived;

    void Connect();
    void SubmitState(in XInputGamepadState state);
    void ResetToNeutral();
    void Disconnect();
}

/// <summary>
/// Backend provider for driver detection, explicit-consent installation, and gamepad instantiation.
/// </summary>
public interface IVirtualGamepadBackend
{
    VirtualGamepadBackendKind Kind { get; }
    string DisplayName { get; }
    bool RequiresElevationAtRuntime { get; }

    DriverStatusInfo ProbeStatus();
    DriverInstallConsentRequest GetInstallConsentInfo();
    Task<DriverInstallResult> InstallDriverWithConsentAsync(bool userExplicitlyConsented, CancellationToken ct = default);
    IVirtualGamepad CreateGamepad();
}
