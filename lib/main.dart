import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'core/services/app_lock_service.dart';
import 'providers/media_provider.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF0E1211),
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  final isLocked = await AppLockService.isLockEnabled();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => MediaProvider()..init()),
      ],
      child: KawlaniPlayerApp(initialLocked: isLocked),
    ),
  );
}

class KawlaniPlayerApp extends StatelessWidget {
  final bool initialLocked;
  const KawlaniPlayerApp({super.key, required this.initialLocked});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KAWLANI Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0E1211),
        primaryColor: const Color(0xFF10B981),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF10B981),
          secondary: Color(0xFF10B981),
          surface: Color(0xFF151B19),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0E1211),
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
        useMaterial3: true,
      ),
      home: initialLocked ? const LockScreen() : const HomeScreen(),
    );
  }
}
