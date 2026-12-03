using ControllerHost.Protocol;
using Xunit;

namespace ControllerHost.Tests;

public class GamepadStateScalingTests
{
    [Theory]
    [InlineData(0.0f, (byte)0)]
    [InlineData(0.25f, (byte)64)]
    [InlineData(0.50f, (byte)128)]
    [InlineData(0.75f, (byte)191)]
    [InlineData(1.0f, (byte)255)]
    [InlineData(-0.5f, (byte)0)]
    [InlineData(1.5f, (byte)255)]
    [InlineData(float.NaN, (byte)0)]
    public void ScaleTrigger_MapsNormalizedToByteRange(float input, byte expected)
    {
        Assert.Equal(expected, NormalizedGamepadState.ScaleTrigger(input));
    }

    [Theory]
    [InlineData(0.0f, (short)0)]
    [InlineData(1.0f, short.MaxValue)]
    [InlineData(-1.0f, short.MinValue)]
    [InlineData(0.5f, (short)16384)]
    [InlineData(-0.5f, (short)-16384)]
    [InlineData(2.0f, short.MaxValue)]
    [InlineData(-2.0f, short.MinValue)]
    [InlineData(float.NaN, (short)0)]
    public void ScaleAxis_MapsNormalizedToInt16Range(float input, short expected)
    {
        Assert.Equal(expected, NormalizedGamepadState.ScaleAxis(input));
    }

    [Fact]
    public void ToXInputState_PreservesSimultaneousThrottleAndBrake()
    {
        var normalized = new NormalizedGamepadState(
            LeftStickX: -0.5f,
            LeftStickY: 0.0f,
            RightStickX: 0.25f,
            RightStickY: -0.25f,
            LeftTrigger: 0.5f,
            RightTrigger: 1.0f,
            Buttons: XboxButtons.A | XboxButtons.RightShoulder);

        var xinput = normalized.ToXInputState();
        Assert.Equal((short)-16384, xinput.LeftStickX);
        Assert.Equal((short)0, xinput.LeftStickY);
        Assert.Equal((short)8192, xinput.RightStickX);
        Assert.Equal((short)-8192, xinput.RightStickY);
        Assert.Equal((byte)128, xinput.LeftTrigger);
        Assert.Equal((byte)255, xinput.RightTrigger);
        Assert.Equal(XboxButtons.A | XboxButtons.RightShoulder, xinput.Buttons);
    }
}
