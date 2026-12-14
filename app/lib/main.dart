import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/app_state.dart';
import 'core/storage.dart';
import 'core/theme.dart';
import 'screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = await AppStorage.create();
  runApp(LudoApp(storage: storage));
}

class LudoApp extends StatefulWidget {
  const LudoApp({super.key, required this.storage});

  final AppStorage storage;

  @override
  State<LudoApp> createState() => _LudoAppState();
}

class _LudoAppState extends State<LudoApp> {
  late final AppState _app = AppState(widget.storage);

  @override
  void dispose() {
    _app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppState>.value(
      value: _app,
      child: Consumer<AppState>(
        builder: (context, app, _) => MaterialApp(
          title: 'Ludo',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: app.themeMode,
          home: const SplashScreen(),
        ),
      ),
    );
  }
}
