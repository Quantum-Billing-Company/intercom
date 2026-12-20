import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'prefs.dart';
import 'screens/home.dart';
import 'screens/onboarding.dart';
import 'strings.dart';
import 'system.dart';
import 'update_check.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await prefs.load();
  System.init();
  runApp(const IntercomApp());
  // Windows looks for a newer release on GitHub; phones update from their stores.
  startupUpdateCheck();
}

class IntercomApp extends StatelessWidget {
  const IntercomApp({super.key});

  static ThemeData theme(Brightness b) {
    final scheme = ColorScheme.fromSeed(seedColor: brand, brightness: b, secondary: coral);
    final light = b == Brightness.light;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Cairo',
      scaffoldBackgroundColor: light ? const Color(0xFFF3F2FB) : null,
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        filled: true,
        fillColor: light ? Colors.white : null,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: light ? Colors.white : scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: scheme.primary.withValues(alpha: 0.08)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: coral, foregroundColor: Colors.white, shape: StadiumBorder()),
      switchTheme: SwitchThemeData(
          thumbIcon: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? const Icon(Icons.check_rounded) : null)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => MaterialApp(
        title: tr('app'),
        navigatorKey: navKey,
        debugShowCheckedModeBanner: false,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        locale: Locale(appLang),
        supportedLocales: [for (final l in S.langs) Locale(l)],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: prefs.onboarded ? const HomeScreen() : const OnboardingScreen(),
      ),
    );
  }
}
