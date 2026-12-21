import 'package:flutter/material.dart';
import 'core/api_client.dart';
import 'features/auth/login_screen.dart';
import 'features/home/home_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiClient.instance.init();
  runApp(const Pk24App());
}

class Pk24App extends StatefulWidget {
  const Pk24App({super.key});

  @override
  State<Pk24App> createState() => _Pk24AppState();
}

class _Pk24AppState extends State<Pk24App> {
  void _refreshAuth() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFE11D48),
      brightness: Brightness.dark,
      surface: const Color(0xFF0F172A),
    );

    return MaterialApp(
      title: 'PK24 SMM Auto',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFF090F1D),
        cardTheme: CardThemeData(
          color: const Color(0xFF111B33),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0B132B),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
          ),
        ),
      ),
      home: ApiClient.instance.isAuthenticated
          ? HomeShell(onLogout: _refreshAuth)
          : LoginScreen(onLoggedIn: _refreshAuth),
    );
  }
}
