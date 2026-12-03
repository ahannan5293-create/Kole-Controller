import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'screens/home_screen.dart';
import 'theme/controller_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  final appState = ControllerAppState();
  await appState.initialize();

  runApp(WirelessControllerApp(appState: appState));
}

class WirelessControllerApp extends StatelessWidget {
  const WirelessControllerApp({super.key, required this.appState});

  final ControllerAppState appState;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wireless Xbox Controller',
      debugShowCheckedModeBanner: false,
      theme: ControllerTheme.build(),
      home: HomeScreen(appState: appState),
    );
  }
}
