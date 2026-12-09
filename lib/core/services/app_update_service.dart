import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../screens/settings_screen.dart';

class AppUpdateInfo {
  final String version;
  final String releaseNotes;
  final String apkDownloadUrl;
  final String htmlUrl;
  final int fileSizeBytes;

  AppUpdateInfo({
    required this.version,
    required this.releaseNotes,
    required this.apkDownloadUrl,
    required this.htmlUrl,
    required this.fileSizeBytes,
  });
}

class AppUpdateService {
  static const String currentAppVersion = '1.0.2';

  static const String _githubOwner = 'alkholani-m';
  static const String _githubRepo = 'kawlani-player-pro';

  static const MethodChannel _updaterChannel =
      MethodChannel('com.alkawlani.kawlani_player/updater');

  static bool _checkedThisSession = false;

  static Future<void> checkForUpdates(
    BuildContext context, {
    bool manual = false,
  }) async {
    if (!manual && _checkedThisSession) return;
    _checkedThisSession = true;

    try {
      final info = await _fetchLatestGitHubRelease();
      if (!context.mounted) return;

      if (info == null) {
        if (manual) {
          _showInfoSnack(context, 'تعذر الاتصال بخادم التحديثات حالياً');
        }
        return;
      }

      if (_isNewerVersion(info.version, currentAppVersion)) {
        await _showUpdateDialog(context, info);
      } else if (manual) {
        _showInfoSnack(
          context,
          'تطبيقك محدث بأحدث إصدار (v$currentAppVersion)',
        );
      }
    } catch (e) {
      if (manual && context.mounted) {
        _showInfoSnack(context, 'فشل التحقق من التحديث: $e');
      }
    }
  }

  static Future<AppUpdateInfo?> _fetchLatestGitHubRelease() async {
    final uri = Uri.parse(
      'https://api.github.com/repos/$_githubOwner/$_githubRepo/releases/latest',
    );
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri);
      request.headers.set('Accept', 'application/vnd.github+json');
      request.headers.set('User-Agent', 'KAWLANI-Player-Android');
      final response = await request.close();
      if (response.statusCode != 200) return null;

      final body = await response.transform(utf8.decoder).join();
      final Map<String, dynamic> data = jsonDecode(body);

      final rawTag = (data['tag_name'] as String?) ?? '';
      final cleanVersion = rawTag.replaceFirst(RegExp(r'^[vV]'), '').trim();
      if (cleanVersion.isEmpty) return null;

      final notes = (data['body'] as String?)?.trim() ??
          'تحسينات في الأداء وسلاسة التشغيل.';
      final htmlUrl = (data['html_url'] as String?) ??
          'https://github.com/$_githubOwner/$_githubRepo/releases';

      String apkUrl = '';
      int apkSize = 0;
      final assets = (data['assets'] as List?) ?? const [];
      for (final asset in assets) {
        if (asset is Map) {
          final name = (asset['name'] as String?) ?? '';
          final url = (asset['browser_download_url'] as String?) ?? '';
          if (name.toLowerCase().endsWith('.apk') && url.isNotEmpty) {
            apkUrl = url;
            apkSize = (asset['size'] as int?) ?? 0;
            if (name.toLowerCase().contains('arm64')) {
              break;
            }
          }
        }
      }

      return AppUpdateInfo(
        version: cleanVersion,
        releaseNotes: notes,
        apkDownloadUrl: apkUrl,
        htmlUrl: htmlUrl,
        fileSizeBytes: apkSize,
      );
    } finally {
      client.close();
    }
  }

  static bool _isNewerVersion(String latest, String current) {
    final latestParts = latest
        .split('+')[0]
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final currentParts = current
        .split('+')[0]
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();

    final maxLen = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;

    for (int i = 0; i < maxLen; i++) {
      final l = i < latestParts.length ? latestParts[i] : 0;
      final c = i < currentParts.length ? currentParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  static void _showInfoSnack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  static Future<void> _showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info,
  ) async {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    final sizeMb = info.fileSizeBytes > 0
        ? '${(info.fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
        : '';

    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: accent.withValues(alpha: 0.45)),
            ),
            title: Row(
              children: [
                Icon(Icons.system_update_rounded, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'يتوفر تحديث جديد (v${info.version})',
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'الإصدار الحالي: v$currentAppVersion ${sizeMb.isNotEmpty ? "• الحجم: $sizeMb" : ""}',
                  style: TextStyle(color: subTextColor, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    info.releaseNotes,
                    style: TextStyle(color: textColor, fontSize: 13),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('لاحقاً', style: TextStyle(color: subTextColor)),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.black,
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  if (info.apkDownloadUrl.isNotEmpty) {
                    _downloadAndInstallApk(context, info);
                  } else {
                    launchUrl(
                      Uri.parse(info.htmlUrl),
                      mode: LaunchMode.externalApplication,
                    );
                  }
                },
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text(
                  'تحديث الآن',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static Future<void> _downloadAndInstallApk(
    BuildContext context,
    AppUpdateInfo info,
  ) async {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;

    final progressNotifier = ValueNotifier<double>(0.0);
    final statusNotifier =
        ValueNotifier<String>('جاري تحميل التحديث v${info.version}...');

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: cardColor,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            'تحديث KAWLANI Player',
            style: TextStyle(color: textColor, fontSize: 16),
          ),
          content: ValueListenableBuilder<double>(
            valueListenable: progressNotifier,
            builder: (context, progress, _) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder<String>(
                    valueListenable: statusNotifier,
                    builder: (_, status, __) => Text(
                      status,
                      style: TextStyle(color: textColor, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 14),
                  LinearProgressIndicator(
                    value: progress > 0 ? progress : null,
                    backgroundColor: Colors.white24,
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                  const SizedBox(height: 8),
                  if (progress > 0)
                    Text(
                      '${(progress * 100).toStringAsFixed(0)}%',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      var installPerm = await Permission.requestInstallPackages.status;
      if (!installPerm.isGranted) {
        installPerm = await Permission.requestInstallPackages.request();
      }

      final request = await client.getUrl(Uri.parse(info.apkDownloadUrl));
      request.headers.set('User-Agent', 'KAWLANI-Player-Android');
      final response = await request.close();

      if (response.statusCode != 200) {
        throw 'HTTP ${response.statusCode}';
      }

      final totalBytes = response.contentLength > 0
          ? response.contentLength
          : info.fileSizeBytes;
      final tempDir = await getTemporaryDirectory();
      final apkFile = File('${tempDir.path}/kawlani_update_${info.version}.apk');
      if (await apkFile.exists()) {
        await apkFile.delete();
      }

      final sink = apkFile.openWrite();
      int received = 0;

      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          progressNotifier.value = (received / totalBytes).clamp(0.0, 1.0);
        }
      }
      await sink.flush();
      await sink.close();

      statusNotifier.value = 'اكتمل التحميل، جاري فتح التثبيت...';
      await Future<void>.delayed(const Duration(milliseconds: 300));

      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }

      final canInstall = await Permission.requestInstallPackages.isGranted;
      if (!canInstall) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'يرجى تفعيل إذن "تثبيت التطبيقات غير المعروفة" لإكمال التحديث',
              ),
              action: SnackBarAction(
                label: 'الإعدادات',
                onPressed: openAppSettings,
              ),
            ),
          );
        }
        return;
      }

      await _updaterChannel.invokeMethod('installApk', {
        'path': apkFile.path,
      });
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _showInfoSnack(context, 'تعذر إكمال التحديث: $e');
      }
    } finally {
      client.close();
      progressNotifier.dispose();
      statusNotifier.dispose();
    }
  }
}