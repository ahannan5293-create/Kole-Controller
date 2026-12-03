using System.IO;
using System.Windows;
using ControllerHost.Protocol;
using VirtualGamepad.Core;

namespace ControllerHost.App;

public partial class App : Application
{
    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        if (e.Args.Contains("--install-hidmaestro", StringComparer.OrdinalIgnoreCase))
        {
            int code = await RunElevatedHidMaestroInstallAndVerifyAsync();
            Shutdown(code);
            return;
        }

        var main = new MainWindow();
        MainWindow = main;
        main.Show();
    }

    private static async Task<int> RunElevatedHidMaestroInstallAndVerifyAsync()
    {
        var dir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "WirelessXboxController");
        Directory.CreateDirectory(dir);
        var reportPath = Path.Combine(dir, "hidmaestro_verify.txt");

        try
        {
            if (!DriverDiagnostics.IsCurrentProcessElevated())
            {
                await File.WriteAllTextAsync(reportPath, "FAILED: Not running elevated as Administrator.");
                return 2;
            }

            var backend = new HidMaestroVirtualGamepadBackend();
            var installRes = await backend.InstallDriverWithConsentAsync(userExplicitlyConsented: true);
            if (!installRes.Succeeded)
            {
                await File.WriteAllTextAsync(reportPath, $"FAILED_INSTALL: {installRes.Message}");
                return 3;
            }

            using var pad = backend.CreateGamepad();
            pad.Connect();
            var testState = new XInputGamepadState(
                LeftStickX: 16384,
                LeftStickY: 0,
                RightStickX: -8192,
                RightStickY: 0,
                LeftTrigger: 64,
                RightTrigger: 200,
                Buttons: XboxButtons.A | XboxButtons.RightShoulder);
            pad.SubmitState(testState);
            await Task.Delay(120);

            var slots = XInputReader.ReadAllSlots();
            var active = slots.FirstOrDefault(s => s.IsConnected);
            pad.ResetToNeutral();
            pad.Disconnect();

            var lines = new List<string>
            {
                $"INSTALL: {installRes.Message}",
                $"DRIVER_DIAG: {DriverDiagnostics.ProbeSystem()}",
                $"XINPUT_CONNECTED: {active.IsConnected}",
                $"XINPUT_SLOT: {active.SlotIndex}",
                $"XINPUT_READBACK: LX={active.State.LeftStickX} RX={active.State.RightStickX} LT={active.State.LeftTrigger} RT={active.State.RightTrigger} Btns=0x{(ushort)active.State.Buttons:X4}",
            };
            await File.WriteAllLinesAsync(reportPath, lines);
            return active.IsConnected ? 0 : 4;
        }
        catch (Exception ex)
        {
            await File.WriteAllTextAsync(reportPath, $"EXCEPTION: {ex}");
            return 5;
        }
    }
}
