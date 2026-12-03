using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using ControllerHost.Protocol;
using Xunit;

namespace ControllerHost.Tests;

public class ControlFramingTests
{
    [Fact]
    public async Task ControlFraming_RoundTripsEnvelopeOverLoopbackTcp()
    {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;

        var serverTask = Task.Run(async () =>
        {
            using var serverClient = await listener.AcceptTcpClientAsync();
            var stream = serverClient.GetStream();
            var received = await ControlFraming.ReadMessageAsync(stream, CancellationToken.None);
            await ControlFraming.WriteMessageAsync(stream, new ControlEnvelope(
                Type: "PAIR_RESPONSE",
                Accepted: true,
                SessionId: 99,
                ActiveProfile: "rocket_league"), CancellationToken.None);
            return received;
        });

        using var client = new TcpClient();
        await client.ConnectAsync(IPAddress.Loopback, port);
        var clientStream = client.GetStream();
        await ControlFraming.WriteMessageAsync(clientStream, new ControlEnvelope(
            Type: "PAIR_REQUEST",
            ProtocolVersion: 1,
            DeviceId: "pixel-test",
            DeviceName: "Pixel",
            Pin: "123456"), CancellationToken.None);

        var reply = await ControlFraming.ReadMessageAsync(clientStream, CancellationToken.None);
        var serverReceived = await serverTask;
        listener.Stop();

        Assert.NotNull(serverReceived);
        Assert.Equal("PAIR_REQUEST", serverReceived!.Type);
        Assert.Equal("123456", serverReceived.Pin);

        Assert.NotNull(reply);
        Assert.True(reply!.Accepted);
        Assert.Equal((uint)99, reply.SessionId);
        Assert.Equal(ControllerProfileId.RocketLeague, ControlFraming.ParseProfileId(reply.ActiveProfile));
    }
}
