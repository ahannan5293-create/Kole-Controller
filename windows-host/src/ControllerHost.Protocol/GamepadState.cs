namespace ControllerHost.Protocol;

/// <summary>
/// Standard XInput button bitmask values matching XINPUT_GAMEPAD.wButtons.
/// </summary>
[Flags]
public enum XboxButtons : ushort
{
    None = 0,
    DPadUp = 0x0001,
    DPadDown = 0x0002,
    DPadLeft = 0x0004,
    DPadRight = 0x0008,
    Start = 0x0010,
    Back = 0x0020,
    LeftThumb = 0x0040,
    RightThumb = 0x0080,
    LeftShoulder = 0x0100,
    RightShoulder = 0x0200,
    A = 0x1000,
    B = 0x2000,
    X = 0x4000,
    Y = 0x8000,
}

public enum ControllerProfileId : byte
{
    Custom = 0,
    ForzaHorizon = 1,
    GtaV = 2,
    RocketLeague = 3,
}

/// <summary>
/// Normalized controller state (-1.0..+1.0 sticks, 0.0..1.0 triggers)
/// and conversion helpers to exact XInput integer ranges.
/// </summary>
public readonly record struct NormalizedGamepadState(
    float LeftStickX,
    float LeftStickY,
    float RightStickX,
    float RightStickY,
    float LeftTrigger,
    float RightTrigger,
    XboxButtons Buttons)
{
    public static NormalizedGamepadState Neutral => default;

    public XInputGamepadState ToXInputState() => new(
        ScaleAxis(LeftStickX),
        ScaleAxis(LeftStickY),
        ScaleAxis(RightStickX),
        ScaleAxis(RightStickY),
        ScaleTrigger(LeftTrigger),
        ScaleTrigger(RightTrigger),
        Buttons);

    public static short ScaleAxis(float value)
    {
        if (float.IsNaN(value) || float.IsInfinity(value)) return 0;
        var clamped = Math.Clamp(value, -1.0f, 1.0f);
        if (clamped >= 0.0f)
        {
            return (short)Math.Clamp((int)MathF.Round(clamped * 32767.0f), 0, short.MaxValue);
        }

        return (short)Math.Clamp((int)MathF.Round(clamped * 32768.0f), short.MinValue, 0);
    }

    public static byte ScaleTrigger(float value)
    {
        if (float.IsNaN(value) || float.IsInfinity(value)) return 0;
        var clamped = Math.Clamp(value, 0.0f, 1.0f);
        return (byte)Math.Clamp((int)MathF.Round(clamped * 255.0f), 0, byte.MaxValue);
    }
}

/// <summary>
/// Wire-exact XInput gamepad snapshot.
/// </summary>
public readonly record struct XInputGamepadState(
    short LeftStickX,
    short LeftStickY,
    short RightStickX,
    short RightStickY,
    byte LeftTrigger,
    byte RightTrigger,
    XboxButtons Buttons)
{
    public static XInputGamepadState Neutral => default;
}
