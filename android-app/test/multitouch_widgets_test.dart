import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wireless_controller/input/input_engine.dart';
import 'package:wireless_controller/profiles/controller_profile.dart';
import 'package:wireless_controller/widgets/controller_widgets.dart';

void main() {
  testWidgets('Simultaneous multitouch on Throttle Bar, Brake Bar, and Steering Slider',
      (WidgetTester tester) async {
    final eng = InputStateManager();
    final throttleItem = ControlLayoutItem(
      id: 'throttle',
      kind: ControlKind.throttleBar,
      label: 'THROTTLE',
      x: 0.85,
      y: 0.5,
      width: 0.15,
      height: 0.8,
      vertical: true,
    );
    final brakeItem = ControlLayoutItem(
      id: 'brake',
      kind: ControlKind.brakeBar,
      label: 'BRAKE',
      x: 0.65,
      y: 0.5,
      width: 0.15,
      height: 0.8,
      vertical: true,
    );
    final steerItem = ControlLayoutItem(
      id: 'steer',
      kind: ControlKind.steeringSlider,
      label: 'STEER',
      x: 0.25,
      y: 0.5,
      width: 0.35,
      height: 0.3,
      vertical: false,
      deadzone: 0.0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: 240,
                height: 120,
                child: CenteredAnalogSlider(
                  item: steerItem,
                  onChanged: eng.setSteeringSlider,
                ),
              ),
              SizedBox(
                width: 100,
                height: 200,
                child: AnalogTriggerBar(
                  item: brakeItem,
                  isThrottle: false,
                  onChanged: eng.setBrake,
                ),
              ),
              SizedBox(
                width: 100,
                height: 200,
                child: AnalogTriggerBar(
                  item: throttleItem,
                  isThrottle: true,
                  onChanged: eng.setThrottle,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final steerBox = tester.getRect(find.byType(CenteredAnalogSlider));
    final brakeBox = tester.getRect(find.byWidgetPredicate((w) => w is AnalogTriggerBar && !w.isThrottle));
    final throttleBox = tester.getRect(find.byWidgetPredicate((w) => w is AnalogTriggerBar && w.isThrottle));

    // Finger 1 holds Throttle at 75% (25% down from top)
    final p1 = await tester.startGesture(Offset(throttleBox.center.dx, throttleBox.top + throttleBox.height * 0.25), pointer: 1);
    // Finger 2 holds Brake at 50% (middle)
    final p2 = await tester.startGesture(Offset(brakeBox.center.dx, brakeBox.top + brakeBox.height * 0.50), pointer: 2);
    // Finger 3 steers full left
    final p3 = await tester.startGesture(Offset(steerBox.left, steerBox.center.dy), pointer: 3);
    await tester.pump();

    expect(eng.throttle, closeTo(0.75, 0.05));
    expect(eng.brake, closeTo(0.50, 0.05));
    expect(eng.buildSnapshot().leftStickX, closeTo(-1.0, 0.05));

    // Release throttle only -> brake & steering remain active!
    await p1.up();
    await tester.pump();
    expect(eng.throttle, 0.0);
    expect(eng.brake, closeTo(0.50, 0.05));
    expect(eng.buildSnapshot().leftStickX, closeTo(-1.0, 0.05));

    // Release brake and steering -> everything returns to zero
    await p2.up();
    await p3.up();
    await tester.pump();
    expect(eng.brake, 0.0);
    expect(eng.buildSnapshot().leftStickX, 0.0);

    eng.dispose();
  });
}
