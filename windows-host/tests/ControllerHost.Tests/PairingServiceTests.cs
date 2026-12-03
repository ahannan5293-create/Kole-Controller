using System.Security.Cryptography;
using System.Text;
using ControllerHost.App.Services;
using Xunit;

namespace ControllerHost.Tests;

public class PairingServiceTests : IDisposable
{
    private readonly string _tempDir;

    public PairingServiceTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), $"wxc_pair_test_{Guid.NewGuid():N}");
        Directory.CreateDirectory(_tempDir);
    }

    [Fact]
    public void PinPairing_SucceedsOnce_RotatesPin_AndAllowsHmacReconnect()
    {
        var svc = new PairingService(_tempDir);
        string pin = svc.CurrentPin;

        // Wrong PIN rejected
        var bad = svc.VerifyPinAndPair("phone-1", "Pixel", "000000");
        Assert.False(bad.Accepted);

        // Valid PIN accepted and generates session key
        var ok = svc.VerifyPinAndPair("phone-1", "Pixel", pin);
        Assert.True(ok.Accepted);
        Assert.NotNull(ok.Record);
        Assert.NotEqual(pin, svc.CurrentPin); // rotated

        // Reconnect using HMAC-SHA256 over deviceId:nonce
        var key = Convert.FromBase64String(ok.Record!.SessionKeyBase64);
        var nonce = Convert.ToBase64String(RandomNumberGenerator.GetBytes(16));
        var hmac = HMACSHA256.HashData(key, Encoding.UTF8.GetBytes($"phone-1:{nonce}"));
        var reconnect = svc.VerifyReconnectHmac("phone-1", nonce, Convert.ToBase64String(hmac));
        Assert.True(reconnect.Accepted);

        // Revoking device blocks reconnect
        svc.RevokeDevice("phone-1");
        var revoked = svc.VerifyReconnectHmac("phone-1", nonce, Convert.ToBase64String(hmac));
        Assert.False(revoked.Accepted);
    }

    [Fact]
    public void PinPairing_LocksOutAfterFiveFailedAttempts()
    {
        var svc = new PairingService(_tempDir);
        string realPin = svc.CurrentPin;
        string badPin = realPin == "111111" ? "222222" : "111111";

        for (int i = 0; i < 5; i++)
        {
            var res = svc.VerifyPinAndPair("phone-x", "Bad", badPin);
            Assert.False(res.Accepted);
        }

        var lockedOut = svc.VerifyPinAndPair("phone-x", "Real", realPin);
        Assert.False(lockedOut.Accepted);
        Assert.Contains("Too many", lockedOut.Error);
    }

    [Fact]
    public void VirtualAdapterFilter_RejectsWslAndHyperV_AllowsPhysicalAdapters()
    {
        Assert.True(PairingService.IsVirtualSwitchOrVpn("vEthernet (WSLCore) Hyper-V Virtual Ethernet Adapter"));
        Assert.True(PairingService.IsVirtualSwitchOrVpn("vEthernet (Default Switch)"));
        Assert.False(PairingService.IsVirtualSwitchOrVpn("Wi-Fi Intel(R) Wi-Fi 6 AX201 160MHz"));
        Assert.False(PairingService.IsVirtualSwitchOrVpn("Remote NDIS based Internet Sharing Device"));

        var ips = PairingService.GetLocalIpv4Addresses();
        Assert.DoesNotContain(ips, ip => ip.StartsWith("127.", StringComparison.Ordinal));
    }

    public void Dispose()
    {
        try { Directory.Delete(_tempDir, true); } catch { }
    }
}
