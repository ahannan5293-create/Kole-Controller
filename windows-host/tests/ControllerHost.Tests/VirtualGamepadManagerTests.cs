using ControllerHost.Protocol;
using VirtualGamepad.Core;
using Xunit;

namespace ControllerHost.Tests;

public class VirtualGamepadManagerTests
{
    private sealed class FakeBackend : IVirtualGamepadBackend
    {
        public bool Installed { get; set; }
        public bool Elevated { get; set; } = true;
        public bool RequiresElev { get; set; }
        public FakeGamepad? LastCreatedGamepad { get; private set; }

        public VirtualGamepadBackendKind Kind => VirtualGamepadBackendKind.HidMaestro;
        public string DisplayName => "Fake Test Backend";
        public bool RequiresElevationAtRuntime => RequiresElev;

        public DriverStatusInfo ProbeStatus()
        {
            if (!Installed)
            {
                return new DriverStatusInfo(Kind, VirtualGamepadHealthState.DriverMissing, false, Elevated, RequiresElev, "None", "Driver not installed", "");
            }
            if (RequiresElev && !Elevated)
            {
                return new DriverStatusInfo(Kind, VirtualGamepadHealthState.ElevationRequired, true, false, true, "1.0", "Elevation required", "");
            }
            return new DriverStatusInfo(Kind, VirtualGamepadHealthState.ReadyDisconnected, true, Elevated, RequiresElev, "1.0", "Ready", "");
        }

        public DriverInstallConsentRequest GetInstallConsentInfo() =>
            new(Kind, DisplayName, "Summary", "Disclosure", true);

        public Task<DriverInstallResult> InstallDriverWithConsentAsync(bool userExplicitlyConsented, CancellationToken ct = default) =>
            Task.FromResult(new DriverInstallResult(userExplicitlyConsented, !userExplicitlyConsented, userExplicitlyConsented ? "Installed" : "Cancelled"));

        public IVirtualGamepad CreateGamepad()
        {
            LastCreatedGamepad = new FakeGamepad();
            return LastCreatedGamepad;
        }
    }

    private sealed class FakeGamepad : IVirtualGamepad
    {
        public VirtualGamepadBackendKind BackendKind => VirtualGamepadBackendKind.HidMaestro;
        public GamepadCapabilities Capabilities => GamepadCapabilities.FullXbox360;
        public bool IsConnected { get; private set; }
        public int? XInputUserIndex => IsConnected ? 0 : null;
        public XInputGamepadState LastSubmittedState { get; private set; }
        public int ResetCount { get; private set; }

        public event EventHandler<RumbleFeedbackEvent>? RumbleReceived { add { } remove { } }

        public void Connect() => IsConnected = true;

        public void SubmitState(in XInputGamepadState state)
        {
            LastSubmittedState = state;
        }

        public void ResetToNeutral()
        {
            ResetCount++;
            LastSubmittedState = XInputGamepadState.Neutral;
        }

        public void Disconnect()
        {
            ResetToNeutral();
            IsConnected = false;
        }

        public void Dispose() => Disconnect();
    }

    [Fact]
    public void Connect_FailsHonestly_WhenDriverIsMissing()
    {
        var backend = new FakeBackend { Installed = false };
        using var manager = new VirtualGamepadManager([backend]);

        var (ok, msg) = manager.ConnectVirtualController();
        Assert.False(ok);
        Assert.Contains("not installed", msg, StringComparison.OrdinalIgnoreCase);

        var snap = manager.CaptureSnapshot();
        Assert.False(snap.IsControllerConnected);
        Assert.Equal(VirtualGamepadHealthState.DriverMissing, snap.HealthState);
    }

    [Fact]
    public void Connect_FailsHonestly_WhenElevationIsRequired()
    {
        var backend = new FakeBackend { Installed = true, RequiresElev = true, Elevated = false };
        using var manager = new VirtualGamepadManager([backend]);

        var (ok, _) = manager.ConnectVirtualController();
        Assert.False(ok);
        Assert.Equal(VirtualGamepadHealthState.ElevationRequired, manager.CaptureSnapshot().HealthState);
    }

    [Fact]
    public async Task Watchdog_NeutralizesInputs_AfterDisconnectTimeout()
    {
        var backend = new FakeBackend { Installed = true, Elevated = true };
        using var manager = new VirtualGamepadManager([backend]) { WatchdogTimeoutMs = 80 };

        var (ok, _) = manager.ConnectVirtualController();
        Assert.True(ok);

        var activeState = new XInputGamepadState(16000, 0, 8000, 0, 128, 255, XboxButtons.A);
        manager.SubmitState(activeState);
        Assert.Equal((byte)255, backend.LastCreatedGamepad!.LastSubmittedState.RightTrigger);

        for (int i = 0; i < 40 && backend.LastCreatedGamepad.ResetCount == 0; i++)
        {
            await Task.Delay(25);
        }
        Assert.Equal(XInputGamepadState.Neutral, backend.LastCreatedGamepad.LastSubmittedState);
        Assert.True(backend.LastCreatedGamepad.ResetCount >= 1);
    }

    [Fact]
    public async Task InstallDriver_RefusesWithoutExplicitUserConsent()
    {
        var backend = new FakeBackend();
        using var manager = new VirtualGamepadManager([backend]);

        var res = await manager.InstallDriverWithConsentAsync(VirtualGamepadBackendKind.HidMaestro, userExplicitlyConsented: false);
        Assert.False(res.Succeeded);
        Assert.True(res.UserCancelled);
    }

    [Fact]
    public void RealSystemProbe_AndXInputReader_ExecuteCleanlyWithoutFaking()
    {
        var hm = new HidMaestroVirtualGamepadBackend();
        var vigem = new ViGEmVirtualGamepadBackend();
        var hmStatus = hm.ProbeStatus();
        var vigemStatus = vigem.ProbeStatus();
        var xinputSlots = XInputReader.ReadAllSlots();

        Assert.Equal(4, xinputSlots.Count);
        Assert.Equal(VirtualGamepadBackendKind.HidMaestro, hmStatus.Backend);
        Assert.Equal(VirtualGamepadBackendKind.ViGEmBus, vigemStatus.Backend);
    }
}
