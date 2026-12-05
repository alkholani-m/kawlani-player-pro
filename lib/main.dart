import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'core/services/app_lock_service.dart';
import 'providers/media_provider.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';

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

  if (!kIsWeb) {
    try {
      MediaKit.ensureInitialized();
    } catch (e, st) {
      globalCrashNotifier.value = 'MEDIA_KIT INIT ERROR:\n$e\n\n$st';
    }
  }

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF0E1211),
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  bool isLocked = false;
  try {
    isLocked = await AppLockService.isLockEnabled();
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
      home: initialLocked ? const LockScreen() : const HomeScreen(),
    );
  }
}
