import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'core/services/app_lock_service.dart';
import 'providers/media_provider.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/settings_screen.dart';

final ValueNotifier<String?> globalCrashNotifier = ValueNotifier<String?>(null);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    globalCrashNotifier.value =
        'UI ERROR:\n${details.exceptionAsString()}\n\n${details.stack}';
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    globalCrashNotifier.value = 'RUNTIME ERROR:\n$error\n\n$stack';
    return true;
  };

  try {
    MediaKit.ensureInitialized();
  } catch (e, st) {
    globalCrashNotifier.value = 'MEDIA_KIT INIT ERROR:\n$e\n\n$st';
  }

  await AppThemeController.loadSavedTheme();

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF0E1211),
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  bool isLocked = false;
  try {
    isLocked = await AppLockService.isLockEnabled();
    if (!isLocked) {
      isLocked = await AppThemeController.isPatternEnabled();
    }
  } catch (e, st) {
    globalCrashNotifier.value = 'LOCK SERVICE ERROR:\n$e\n\n$st';
  }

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
    return ValueListenableBuilder<AppThemePreset>(
      valueListenable: AppThemeController.activeTheme,
      builder: (context, activeTheme, _) {
        return MaterialApp(
          title: 'KAWLANI Player',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: activeTheme.backgroundColor,
            primaryColor: activeTheme.primaryColor,
            colorScheme: ColorScheme.dark(
              primary: activeTheme.primaryColor,
              secondary: activeTheme.primaryColor,
              surface: activeTheme.surfaceColor,
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: activeTheme.backgroundColor,
              elevation: 0,
              centerTitle: false,
              titleTextStyle: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
              ),
            ),
            useMaterial3: true,
          ),
          builder: (context, child) {
            return ValueListenableBuilder<String?>(
              valueListenable: globalCrashNotifier,
              builder: (context, crashError, _) {
                if (crashError != null) {
                  return Scaffold(
                    backgroundColor: const Color(0xFF1A0B0B),
                    appBar: AppBar(
                      backgroundColor: Colors.red.shade900,
                      title: const Text('Application Error Detected'),
                      actions: [
                        IconButton(
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: crashError));
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => globalCrashNotifier.value = null,
                        ),
                      ],
                    ),
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: SelectableText(
                        crashError,
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  );
                }
                return child ?? const SizedBox.shrink();
              },
            );
          },
          home: KawlaniSplashScreen(initialLocked: initialLocked),
        );
      },
    );
  }
}

class KawlaniSplashScreen extends StatefulWidget {
  final bool initialLocked;
  const KawlaniSplashScreen({super.key, required this.initialLocked});

  @override
  State<KawlaniSplashScreen> createState() => _KawlaniSplashScreenState();
}

class _KawlaniSplashScreenState extends State<KawlaniSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    Future<void>.delayed(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) =>
              widget.initialLocked ? const LockScreen() : const HomeScreen(),
        ),
      );
    });
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeController.activeTheme.value;
    final accent = theme.primaryColor;

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 132,
              height: 132,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _spinController,
                    builder: (_, __) {
                      return Transform.rotate(
                        angle: _spinController.value * 2 * math.pi,
                        child: Container(
                          width: 126,
                          height: 126,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: SweepGradient(
                              colors: [
                                accent,
                                const Color(0xFFEAB308),
                                accent.withValues(alpha: 0.1),
                                accent,
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  Container(
                    width: 114,
                    height: 114,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: theme.surfaceColor,
                    ),
                    child: ClipOval(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Image.asset(
                          'assets/icon.png',
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Icon(
                            Icons.play_arrow_rounded,
                            color: accent,
                            size: 54,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            const Text(
              'KAWLANI PLAYER',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: 2.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Ultra HD Media Engine • By Mohammed Alkawlani',
              style: TextStyle(
                color: accent.withValues(alpha: 0.9),
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: 140,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  backgroundColor: Colors.white12,
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}