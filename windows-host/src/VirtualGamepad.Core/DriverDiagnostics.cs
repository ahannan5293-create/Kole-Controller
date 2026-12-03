using System.Diagnostics;
using System.Security.Principal;
using System.ServiceProcess;
using Microsoft.Win32;

namespace VirtualGamepad.Core;

public sealed record SystemDriverDiagnostics(
    bool IsProcessElevated,
    bool Is64BitOs,
    string OsDescription,
    bool IsViGEmBusInstalled,
    string? ViGEmBusVersion,
    bool IsViGEmServiceRunning,
    bool IsHidMaestroDriverStaged,
    string? HidMaestroInfDetails,
    bool IsHidMaestroCertTrusted,
    string ActiveRecommendation);

/// <summary>
/// Probes Windows 11 PnP devices, services, certificate stores, and elevation status
/// to give honest, verifiable driver diagnostics without modifying system state.
/// </summary>
public static class DriverDiagnostics
{
    public static bool IsCurrentProcessElevated()
    {
        using var identity = WindowsIdentity.GetCurrent();
        var principal = new WindowsPrincipal(identity);
        return principal.IsInRole(WindowsBuiltInRole.Administrator);
    }

    public static SystemDriverDiagnostics ProbeSystem()
    {
        bool elevated = IsCurrentProcessElevated();
        bool is64Bit = Environment.Is64BitOperatingSystem;
        string osDesc = Environment.OSVersion.VersionString;

        var (vigemInstalled, vigemRunning, vigemVer) = ProbeViGEmBus();
        var (hmStaged, hmInf, hmCert) = ProbeHidMaestro();

        string recommendation;
        if (hmStaged && elevated)
        {
            recommendation = "HIDMaestro UMDF2 driver is staged and process is elevated. Ready to emulate Xbox 360 in user mode.";
        }
        else if (vigemInstalled && vigemRunning)
        {
            recommendation = "ViGEmBus kernel driver is installed and running. Ready to emulate Xbox 360 (legacy upstream).";
        }
        else if (hmStaged && !elevated)
        {
            recommendation = "HIDMaestro driver is staged, but Administrator elevation is required to create virtual controllers.";
        }
        else
        {
            recommendation = "No virtual Xbox gamepad driver is installed. Install HIDMaestro (recommended user-mode UMDF2) or ViGEmBus v1.22.0 with explicit consent.";
        }

        return new SystemDriverDiagnostics(
            IsProcessElevated: elevated,
            Is64BitOs: is64Bit,
            OsDescription: osDesc,
            IsViGEmBusInstalled: vigemInstalled,
            ViGEmBusVersion: vigemVer,
            IsViGEmServiceRunning: vigemRunning,
            IsHidMaestroDriverStaged: hmStaged,
            HidMaestroInfDetails: hmInf,
            IsHidMaestroCertTrusted: hmCert,
            ActiveRecommendation: recommendation);
    }

    private static (bool Installed, bool Running, string? Version) ProbeViGEmBus()
    {
        try
        {
            using var sc = new ServiceController("ViGEmBus");
            var status = sc.Status;
            string? ver = ReadViGEmVersionFromRegistry();
            return (true, status == ServiceControllerStatus.Running, ver);
        }
        catch (InvalidOperationException)
        {
            return (false, false, null);
        }
        catch
        {
            return (false, false, null);
        }
    }

    private static string? ReadViGEmVersionFromRegistry()
    {
        string[] uninstallRoots =
        [
            @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
            @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
        ];

        foreach (var rootPath in uninstallRoots)
        {
            using var root = Registry.LocalMachine.OpenSubKey(rootPath);
            if (root == null) continue;
            foreach (var subName in root.GetSubKeyNames())
            {
                using var sub = root.OpenSubKey(subName);
                var name = sub?.GetValue("DisplayName") as string;
                if (name != null && name.Contains("ViGEm Bus Driver", StringComparison.OrdinalIgnoreCase))
                {
                    return sub?.GetValue("DisplayVersion") as string;
                }
            }
        }
        return null;
    }

    private static (bool Staged, string? InfDetails, bool CertTrusted) ProbeHidMaestro()
    {
        bool staged = false;
        string? details = null;
        try
        {
            var driverStoreDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"System32\DriverStore\FileRepository");
            if (Directory.Exists(driverStoreDir))
            {
                var dirs = Directory.GetDirectories(driverStoreDir, "hidmaestro.inf_*");
                if (dirs.Length > 0)
                {
                    staged = true;
                    details = Path.GetFileName(dirs[0]);
                }
            }
        }
        catch
        {
            // Ignore filesystem probe failure
        }

        bool certTrusted = false;
        try
        {
            using var store = new System.Security.Cryptography.X509Certificates.X509Store(
                System.Security.Cryptography.X509Certificates.StoreName.Root,
                System.Security.Cryptography.X509Certificates.StoreLocation.LocalMachine);
            store.Open(System.Security.Cryptography.X509Certificates.OpenFlags.ReadOnly);
            foreach (var cert in store.Certificates)
            {
                if (cert.Subject.Contains("HIDMaestro", StringComparison.OrdinalIgnoreCase))
                {
                    certTrusted = true;
                    break;
                }
            }
        }
        catch
        {
            // Ignore cert probe failure
        }

        return (staged, details, certTrusted);
    }

    public static bool RestartElevated(string? extraArgs = null)
    {
        var exePath = Environment.ProcessPath;
        if (string.IsNullOrEmpty(exePath)) return false;

        var psi = new ProcessStartInfo(exePath)
        {
            UseShellExecute = true,
            Verb = "runas",
            Arguments = extraArgs ?? string.Empty,
        };

        try
        {
            Process.Start(psi);
            return true;
        }
        catch
        {
            return false;
        }
    }
}
