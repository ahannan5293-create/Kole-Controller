import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wireless_controller/app_state.dart';
import 'package:wireless_controller/protocol/xbox_buttons.dart';
import 'package:wireless_controller/screens/controller_play_screen.dart';
import 'package:wireless_controller/screens/home_screen.dart';
import 'package:wireless_controller/storage/local_storage.dart';
import 'package:wireless_controller/widgets/controller_widgets.dart';

void main() {
  testWidgets('Home screen shows all 5 required tiles and opens Rocket League full Xbox layout',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ControllerAppState(store: MemoryKeyValueStore());
    await state.initialize();

    await tester.pumpWidget(MaterialApp(home: HomeScreen(appState: state)));
    await tester.pumpAndSettle();

    expect(find.text('FORZA HORIZON'), findsOneWidget);
    expect(find.text('GTA V'), findsOneWidget);
    expect(find.text('ROCKET LEAGUE'), findsOneWidget);
    expect(find.text('CUSTOM LAYOUT'), findsOneWidget);
    expect(find.text('SETTINGS'), findsOneWidget);

    await tester.tap(find.text('ROCKET LEAGUE'));
    await tester.pumpAndSettle();

    expect(find.byType(ControllerPlayScreen), findsOneWidget);
    expect(state.activeProfileId, ControllerProfileId.rocketLeague);
    expect(find.byType(VirtualAnalogJoystick), findsNWidgets(2));
    expect(find.byType(VirtualDpadWidget), findsOneWidget);
    expect(find.text('LB'), findsOneWidget);
    expect(find.text('RB'), findsOneWidget);
    expect(find.text('START'), findsOneWidget);
    expect(find.text('VIEW'), findsOneWidget);

    state.dispose();
  });

  testWidgets('Driving play screen renders Throttle, Brake, Steer Slider, Camera, Shift & Reverse',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ControllerAppState(store: MemoryKeyValueStore());
    await state.initialize();
    await state.selectProfile(ControllerProfileId.forzaHorizon);

    await tester.pumpWidget(MaterialApp(home: ControllerPlayScreen(appState: state)));
    await tester.pumpAndSettle();

    expect(find.text('THROTTLE'), findsOneWidget);
    expect(find.text('BRAKE'), findsOneWidget);
    expect(find.text('STEERING'), findsOneWidget);
    expect(find.text('CAMERA'), findsOneWidget);
    expect(find.text('SHIFT +'), findsOneWidget);
    expect(find.text('SHIFT -'), findsOneWidget);
    expect(find.text('REV'), findsOneWidget);

    // Switch steering mode live to Analog Stick without restarting
    await tester.tap(find.text('Analog Stick'));
    await tester.pumpAndSettle();
    expect(find.text('STEER STICK'), findsOneWidget);

    // Switch steering mode live to Steering Wheel and turn clockwise
    await tester.tap(find.text('Wheel'));
    await tester.pumpAndSettle();
    expect(find.text('WHEEL'), findsOneWidget);
    final wheelRect = tester.getRect(find.text('WHEEL'));
    final g = await tester.startGesture(Offset(wheelRect.center.dx, wheelRect.center.dy - 48));
    await g.moveBy(const Offset(45, 45));
    await tester.pump();
    expect(state.inputEngine.buildSnapshot().leftStickX, greaterThan(0.1));
    await g.up();
    await tester.pump();
    expect(state.inputEngine.buildSnapshot().leftStickX, closeTo(0.0, 0.01));

    // Toggle Layout Editor and verify Reset & Preview buttons appear
    await tester.tap(find.byTooltip('Edit Layout'));
    await tester.pumpAndSettle();
    expect(find.text('LAYOUT EDITOR'), findsOneWidget);
    expect(find.text('Preview / Play'), findsOneWidget);

    state.dispose();
  });
}
