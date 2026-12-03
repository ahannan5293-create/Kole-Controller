using System.Runtime.InteropServices;
using ControllerHost.Protocol;

namespace VirtualGamepad.Core;

public readonly record struct XInputSlotReading(
    int SlotIndex,
    bool IsConnected,
    uint PacketNumber,
    XInputGamepadState State);

/// <summary>
/// Reads the real OS XInput state directly from Windows xinput1_4.dll (or xinput9_1_0.dll fallback).
/// Used by the Controller Tester to verify actual virtual controller output visible to PC games.
/// </summary>
public static partial class XInputReader
{
    private const uint ErrorSuccess = 0;
    private const uint ErrorDeviceNotConnected = 1167;

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeXInputGamepad
    {
        public ushort wButtons;
        public byte bLeftTrigger;
        public byte bRightTrigger;
        public short sThumbLX;
        public short sThumbLY;
        public short sThumbRX;
        public short sThumbRY;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeXInputState
    {
        public uint dwPacketNumber;
        public NativeXInputGamepad Gamepad;
    }

    [LibraryImport("xinput1_4.dll", EntryPoint = "XInputGetState")]
    private static partial uint XInputGetState_1_4(uint dwUserIndex, out NativeXInputState pState);

    [LibraryImport("xinput9_1_0.dll", EntryPoint = "XInputGetState")]
    private static partial uint XInputGetState_9_1_0(uint dwUserIndex, out NativeXInputState pState);

    public static XInputSlotReading ReadSlot(int slotIndex)
    {
        if (slotIndex < 0 || slotIndex > 3)
            throw new ArgumentOutOfRangeException(nameof(slotIndex), "XInput supports slots 0..3.");

        uint result;
        NativeXInputState native;
        try
        {
            result = XInputGetState_1_4((uint)slotIndex, out native);
        }
        catch (DllNotFoundException)
        {
            result = XInputGetState_9_1_0((uint)slotIndex, out native);
        }

        if (result != ErrorSuccess)
        {
            return new XInputSlotReading(slotIndex, false, 0, XInputGamepadState.Neutral);
        }

        var state = new XInputGamepadState(
            LeftStickX: native.Gamepad.sThumbLX,
            LeftStickY: native.Gamepad.sThumbLY,
            RightStickX: native.Gamepad.sThumbRX,
            RightStickY: native.Gamepad.sThumbRY,
            LeftTrigger: native.Gamepad.bLeftTrigger,
            RightTrigger: native.Gamepad.bRightTrigger,
            Buttons: (XboxButtons)native.Gamepad.wButtons);

        return new XInputSlotReading(slotIndex, true, native.dwPacketNumber, state);
    }

    public static IReadOnlyList<XInputSlotReading> ReadAllSlots()
    {
        var list = new XInputSlotReading[4];
        for (int i = 0; i < 4; i++)
        {
            list[i] = ReadSlot(i);
        }
        return list;
    }
}
