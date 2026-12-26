import 'package:flutter/material.dart';

import '../core/localization/app_strings.dart';
import '../core/theme/app_theme.dart';
import '../features/main_menu/presentation/main_menu_page.dart';
import '../game_engine/game_engine.dart';
import '../infrastructure/networking/http_multiplayer_session_factory.dart';
import '../infrastructure/networking/tcp_multiplayer_session_factory.dart';

/// Root widget and composition root of Ashes of the Crown.
///
/// The application is locked to English and always uses the dark medieval
/// fantasy theme. Dependencies between layers (engine, features, and future
/// infrastructure adapters) are wired here as the app grows.
class AshesOfTheCrownApp extends StatelessWidget {
  const AshesOfTheCrownApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Wire the concrete TCP transport at the composition root while allowing
    // tests to register a deterministic fake before pumping the app.
    MultiplayerSessions.registerIfAbsent(
      () => const TcpMultiplayerSessionFactory(),
    );
    OnlineMultiplayerSessions.registerIfAbsent(
      () => HttpOnlineMultiplayerSessionFactory(),
    );
    return MaterialApp(
      title: AppStrings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      locale: AppStrings.english,
      supportedLocales: const [AppStrings.english],
      home: const MainMenuPage(),
    );
  }
}
