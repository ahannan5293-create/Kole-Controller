using System.IO;
using System.Text.Json;
using ControllerHost.Protocol;
using Microsoft.Win32;
using VirtualGamepad.Core;

namespace ControllerHost.App.Services;

public sealed class HostSettings
{
    public int DiscoveryPort { get; set; } = 45120;
    public int ControlPort { get; set; } = 45121;
    public int InputPort { get; set; } = 45122;
    public int TargetUpdateHz { get; set; } = 100;
    public bool DiscoveryBroadcastEnabled { get; set; } = true;
    public bool LaunchAtStartup { get; set; } = false;
    public string ActiveProfile { get; set; } = "forza_horizon";
    public VirtualGamepadBackendKind PreferredBackend { get; set; } = VirtualGamepadBackendKind.HidMaestro;
}

public sealed class HostSettingsService
{
    private const string RunRegistryKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string StartupAppName = "WirelessXboxControllerHost";

    private readonly string _settingsPath;

    public HostSettings Current { get; private set; }

    public HostSettingsService(string? storageDirectory = null)
    {
        var dir = storageDirectory ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "WirelessXboxController");
        Directory.CreateDirectory(dir);
        _settingsPath = Path.Combine(dir, "host_settings.json");
        Current = Load();
    }

    private HostSettings Load()
    {
        if (!File.Exists(_settingsPath))
            return new HostSettings();

        try
        {
            var json = File.ReadAllText(_settingsPath);
            return JsonSerializer.Deserialize<HostSettings>(json) ?? new HostSettings();
        }
        catch
        {
            return new HostSettings();
        }
    }

    public void Save()
    {
        var json = JsonSerializer.Serialize(Current, new JsonSerializerOptions { WriteIndented = true });
        File.WriteAllText(_settingsPath, json);
        ApplyStartupSetting(Current.LaunchAtStartup);
    }

    public ControllerProfileId ActiveProfileId
    {
        get => ControlFraming.ParseProfileId(Current.ActiveProfile);
        set
        {
            Current.ActiveProfile = ControlFraming.EncodeProfileId(value);
            Save();
        }
    }

    private static void ApplyStartupSetting(bool enabled)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunRegistryKey, writable: true);
            if (key == null) return;
            if (enabled)
            {
                var exe = Environment.ProcessPath;
                if (!string.IsNullOrEmpty(exe))
                {
                    key.SetValue(StartupAppName, $"\"{exe}\"");
                }
            }
            else
            {
                key.DeleteValue(StartupAppName, throwOnMissingValue: false);
            }
        }
        catch
        {
            // Ignore registry failure
        }
    }
}
