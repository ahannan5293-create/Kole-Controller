using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using ControllerHost.Protocol;

namespace ControllerHost.App.Services;

public sealed record PairedDeviceRecord(
    string DeviceId,
    string DeviceName,
    string SessionKeyBase64,
    DateTime PairedAtUtc,
    DateTime LastSeenUtc);

public sealed class PairingService
{
    private readonly string _storagePath;
    private readonly object _sync = new();
    private readonly Dictionary<string, PairedDeviceRecord> _pairedDevices = new();

    private string? _activePin;
    private DateTime _pinExpiresUtc;
    private int _failedPinAttempts;

    public PairingService(string? storageDirectory = null)
    {
        var dir = storageDirectory ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "WirelessXboxController");
        Directory.CreateDirectory(dir);
        _storagePath = Path.Combine(dir, "paired_devices.json");
        LoadPairedDevices();
    }

    public string CurrentPin
    {
        get
        {
            lock (_sync)
            {
                if (_activePin == null || DateTime.UtcNow >= _pinExpiresUtc)
                {
                    RegeneratePinInternal();
                }
                return _activePin!;
            }
        }
    }

    public TimeSpan PinRemainingTime
    {
        get
        {
            lock (_sync)
            {
                var rem = _pinExpiresUtc - DateTime.UtcNow;
                return rem > TimeSpan.Zero ? rem : TimeSpan.Zero;
            }
        }
    }

    public string RegeneratePin()
    {
        lock (_sync)
        {
            return RegeneratePinInternal();
        }
    }

    private string RegeneratePinInternal()
    {
        int code = RandomNumberGenerator.GetInt32(100000, 999999);
        _activePin = code.ToString();
        _pinExpiresUtc = DateTime.UtcNow.AddMinutes(3);
        _failedPinAttempts = 0;
        return _activePin;
    }

    public IReadOnlyList<PairedDeviceRecord> GetPairedDevices()
    {
        lock (_sync)
        {
            return _pairedDevices.Values.OrderByDescending(d => d.LastSeenUtc).ToList();
        }
    }

    public void RevokeDevice(string deviceId)
    {
        lock (_sync)
        {
            if (_pairedDevices.Remove(deviceId))
            {
                SavePairedDevicesInternal();
            }
        }
    }

    public (bool Accepted, string? Error, PairedDeviceRecord? Record) VerifyPinAndPair(
        string? deviceId,
        string? deviceName,
        string? pin)
    {
        if (string.IsNullOrWhiteSpace(deviceId))
            return (false, "Missing deviceId.", null);

        lock (_sync)
        {
            if (_activePin == null || DateTime.UtcNow >= _pinExpiresUtc)
                return (false, "Pairing PIN expired. Refresh PIN on Windows PC.", null);

            if (_failedPinAttempts >= 5)
                return (false, "Too many failed PIN attempts. Regenerate PIN on Windows PC.", null);

            if (!string.Equals(pin?.Trim(), _activePin, StringComparison.Ordinal))
            {
                _failedPinAttempts++;
                return (false, "Invalid pairing PIN.", null);
            }

            var keyBytes = RandomNumberGenerator.GetBytes(32);
            var now = DateTime.UtcNow;
            var record = new PairedDeviceRecord(
                DeviceId: deviceId.Trim(),
                DeviceName: string.IsNullOrWhiteSpace(deviceName) ? "Android Device" : deviceName.Trim(),
                SessionKeyBase64: Convert.ToBase64String(keyBytes),
                PairedAtUtc: now,
                LastSeenUtc: now);

            _pairedDevices[record.DeviceId] = record;
            SavePairedDevicesInternal();
            RegeneratePinInternal(); // Rotate one-time PIN after use
            return (true, null, record);
        }
    }

    public (bool Accepted, string? Error, PairedDeviceRecord? Record) VerifyReconnectHmac(
        string? deviceId,
        string? nonceBase64,
        string? hmacBase64)
    {
        if (string.IsNullOrWhiteSpace(deviceId) ||
            string.IsNullOrWhiteSpace(nonceBase64) ||
            string.IsNullOrWhiteSpace(hmacBase64))
        {
            return (false, "Incomplete AUTH_HELLO payload.", null);
        }

        lock (_sync)
        {
            if (!_pairedDevices.TryGetValue(deviceId.Trim(), out var existing))
                return (false, "Device is not paired with this PC.", null);

            byte[] keyBytes;
            byte[] providedHmac;
            try
            {
                keyBytes = Convert.FromBase64String(existing.SessionKeyBase64);
                providedHmac = Convert.FromBase64String(hmacBase64);
            }
            catch
            {
                return (false, "Malformed authentication encoding.", null);
            }

            var msg = Encoding.UTF8.GetBytes($"{existing.DeviceId}:{nonceBase64}");
            var expected = HMACSHA256.HashData(keyBytes, msg);
            if (providedHmac.Length != expected.Length ||
                !CryptographicOperations.FixedTimeEquals(expected, providedHmac))
            {
                return (false, "Authentication signature mismatch.", null);
            }

            var updated = existing with { LastSeenUtc = DateTime.UtcNow };
            _pairedDevices[updated.DeviceId] = updated;
            SavePairedDevicesInternal();
            return (true, null, updated);
        }
    }

    public static (IPAddress Address, IPAddress Mask)[] GetEligibleLanInterfaces()
    {
        var candidates = new List<(int Score, IPAddress Address, IPAddress Mask)>();

        foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.OperationalStatus != OperationalStatus.Up) continue;
            if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback ||
                ni.NetworkInterfaceType == NetworkInterfaceType.Tunnel)
            {
                continue;
            }

            string label = $"{ni.Name} {ni.Description}";
            if (IsVirtualSwitchOrVpn(label)) continue;

            var props = ni.GetIPProperties();
            bool hasGateway = props.GatewayAddresses.Any(g =>
                g.Address.AddressFamily == AddressFamily.InterNetwork &&
                !IPAddress.Any.Equals(g.Address));

            foreach (var addr in props.UnicastAddresses)
            {
                if (addr.Address.AddressFamily != AddressFamily.InterNetwork ||
                    IPAddress.IsLoopback(addr.Address))
                {
                    continue;
                }

                byte[] ipBytes = addr.Address.GetAddressBytes();
                bool isApipa = ipBytes[0] == 169 && ipBytes[1] == 254;
                if (isApipa) continue;

                int score = 0;
                if (hasGateway) score += 100;
                if (ni.NetworkInterfaceType == NetworkInterfaceType.Wireless80211) score += 30;
                else if (ni.NetworkInterfaceType == NetworkInterfaceType.Ethernet) score += 20;
                if (ipBytes[0] == 192 && ipBytes[1] == 168) score += 10;
                else if (ipBytes[0] == 10) score += 8;

                IPAddress mask = addr.IPv4Mask ?? IPAddress.Parse("255.255.255.0");
                candidates.Add((score, addr.Address, mask));
            }
        }

        return candidates
            .OrderByDescending(c => c.Score)
            .GroupBy(c => c.Address.ToString())
            .Select(g => (g.First().Address, g.First().Mask))
            .ToArray();
    }

    public static string[] GetLocalIpv4Addresses()
    {
        var preferred = GetEligibleLanInterfaces()
            .Select(c => c.Address.ToString())
            .ToArray();
        if (preferred.Length > 0) return preferred;

        var fallback = new List<string>();
        foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.OperationalStatus != OperationalStatus.Up) continue;
            if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
            foreach (var addr in ni.GetIPProperties().UnicastAddresses)
            {
                if (addr.Address.AddressFamily == AddressFamily.InterNetwork &&
                    !IPAddress.IsLoopback(addr.Address))
                {
                    fallback.Add(addr.Address.ToString());
                }
            }
        }
        return fallback.Distinct().ToArray();
    }

    public static bool IsVirtualSwitchOrVpn(string label)
    {
        string[] excluded =
        [
            "vEthernet", "WSL", "Hyper-V", "Default Switch", "Docker",
            "VMware", "VirtualBox", "Tailscale", "ZeroTier", "WireGuard",
            "NordLynx", "OpenVPN", "TAP-Windows", "Loopback"
        ];
        return excluded.Any(token => label.Contains(token, StringComparison.OrdinalIgnoreCase));
    }

    public string BuildQrPayloadJson(int controlPort, int inputPort)
    {
        var payload = new QrPairingPayload(
            Version: 1,
            Ips: GetLocalIpv4Addresses(),
            ControlPort: controlPort,
            InputPort: inputPort,
            Pin: CurrentPin,
            HostName: Environment.MachineName);
        return JsonSerializer.Serialize(payload);
    }

    private void LoadPairedDevices()
    {
        lock (_sync)
        {
            if (!File.Exists(_storagePath)) return;
            try
            {
                var json = File.ReadAllText(_storagePath);
                var items = JsonSerializer.Deserialize<List<PairedDeviceRecord>>(json);
                if (items == null) return;
                foreach (var item in items)
                {
                    _pairedDevices[item.DeviceId] = item;
                }
            }
            catch
            {
                // Ignore corrupt file
            }
        }
    }

    private void SavePairedDevicesInternal()
    {
        var json = JsonSerializer.Serialize(_pairedDevices.Values.ToList(), new JsonSerializerOptions
        {
            WriteIndented = true,
        });
        File.WriteAllText(_storagePath, json);
    }
}
