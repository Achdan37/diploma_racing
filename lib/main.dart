import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'screens/login_screen.dart';
import 'screens/mechanic_home_screen.dart';
import 'screens/owner_home_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  await dotenv.load(fileName: ".env");
  runApp(const TelemetriJuken5App());
}

class TelemetriJuken5App extends StatelessWidget {
  const TelemetriJuken5App({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppTheme.mode,
      builder: (context, mode, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Telemetri Juken 5',
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: mode,
        home: const LoginScreen(),
        routes: {
          '/mechanic': (context) => const MechanicHomeScreen(),
          '/owner': (context) => const OwnerHomeScreen(),
        },
      ),
    );
  }
}