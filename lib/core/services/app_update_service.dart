import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../../screens/settings_screen.dart';

class AppReleaseInfo {
  final String versionTag;
  final String releaseNotes;
  final String apkDownloadUrl;

  const AppReleaseInfo({
    required this.versionTag,
    required this.releaseNotes,
    required this.apkDownloadUrl,
  });
}

class AppUpdateService {
  static const String currentAppVersion = '1.0.0';
  static const String _latestReleaseApi =
      'https://api.github.com/repos/alkholani-m/kawlani-player-pro/releases/latest';
  static const _updaterChannel =
      MethodChannel('com.alkawlani.kawlani_player/updater');

  static bool _checkedThisSession = false;

  static List<int> _parseVersionParts(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'^[^0-9]+'), '');
    final base = cleaned.split('+').first.split('-').first;
    return base
        .split('.')
        .map((part) => int.tryParse(part.trim()) ?? 0)
        .toList();
  }

  static bool _isNewerVersion(String remoteTag, String localVersion) {
    final remote = _parseVersionParts(remoteTag);
    final local = _parseVersionParts(localVersion);
    final maxLen = remote.length > local.length ? remote.length : local.length;
    for (int i = 0; i < maxLen; i++) {
      final r = i < remote.length ? remote[i] : 0;
      final l = i < local.length ? local[i] : 0;
      if (r > l) return true;
      if (r < l) return false;
    }
    return false;
  }

  static Future<AppReleaseInfo?> fetchLatestRelease() async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(Uri.parse(_latestReleaseApi));
      request.headers.set('Accept', 'application/vnd.github+json');
      request.headers.set('User-Agent', 'KAWLANI-Player-Updater');
      final response = await request.close();
      if (response.statusCode != 200) return null;

      final body = await response.transform(utf8.decoder).join();
      final Map<String, dynamic> data = jsonDecode(body);

      final tag = (data['tag_name'] as String? ?? '').trim();
      if (tag.isEmpty || !_isNewerVersion(tag, currentAppVersion)) {
        return null;
      }

      final assets = (data['assets'] as List<dynamic>? ?? []);
      String apkUrl = '';
      for (final asset in assets) {
        if (asset is Map<String, dynamic>) {
          final name = (asset['name'] as String? ?? '').toLowerCase();
          final url = asset['browser_download_url'] as String? ?? '';
          if (name.endsWith('.apk') && url.isNotEmpty) {
            apkUrl = url;
            break;
          }
        }
      }

      if (apkUrl.isEmpty) return null;

      final notes = (data['body'] as String? ?? '').trim();
      return AppReleaseInfo(
        versionTag: tag,
        releaseNotes: notes.isEmpty
            ? 'تحسينات في الأداء وإضافة ميزات جديدة لمشغل KAWLANI Player.'
            : notes,
        apkDownloadUrl: apkUrl,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> checkForUpdates(
    BuildContext context, {
    bool manual = false,
  }) async {
    if (!manual && _checkedThisSession) return;
    _checkedThisSession = true;

    final release = await fetchLatestRelease();
    if (!context.mounted) return;

    if (release == null) {
      if (manual) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('أنت تستخدم أحدث إصدار من KAWLANI Player'),
          ),
        );
      }
      return;
    }

    _showUpdateDialog(context, release);
  }

  static void _showUpdateDialog(BuildContext context, AppReleaseInfo release) {
    bool isDownloading = false;
    double downloadProgress = 0.0;
    String statusMessage = '';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final accent = AppThemeController.activeTheme.value.primaryColor;
            final cardColor = AppThemeController.effectiveSurface;
            final textColor = AppThemeController.effectiveText;
            final subTextColor = AppThemeController.effectiveSubText;

            return AlertDialog(
              backgroundColor: cardColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: accent.withValues(alpha: 0.45)),
              ),
              title: Directionality(
                textDirection: TextDirection.rtl,
                child: Row(
                  children: [
                    Icon(Icons.system_update_rounded, color: accent, size: 26),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'يتوفر تحديث جديد (${release.versionTag})',
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              content: Directionality(
                textDirection: TextDirection.rtl,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ما الجديد في هذا الإصدار:',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 160),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SingleChildScrollView(
                        child: Text(
                          release.releaseNotes,
                          style: TextStyle(
                            color: subTextColor,
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ),
                    if (isDownloading) ...[
                      const SizedBox(height: 16),
                      LinearProgressIndicator(
                        value: downloadProgress > 0 ? downloadProgress : null,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(6),
                        backgroundColor: Colors.grey.withValues(alpha: 0.25),
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        statusMessage,
                        style: TextStyle(color: textColor, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                if (!isDownloading)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('لاحقاً'),
                  ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: isDownloading
                      ? null
                      : () async {
                          setDialogState(() {
                            isDownloading = true;
                            downloadProgress = 0.0;
                            statusMessage = 'جاري بدء تحميل التحديث...';
                          });
                          await _downloadAndInstallApk(
                            release.apkDownloadUrl,
                            onProgress: (progress, label) {
                              if (ctx.mounted) {
                                setDialogState(() {
                                  downloadProgress = progress;
                                  statusMessage = label;
                                });
                              }
                            },
                            onError: (err) {
                              if (ctx.mounted) {
                                setDialogState(() {
                                  isDownloading = false;
                                  statusMessage = err;
                                });
                              }
                            },
                          );
                        },
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: Text(
                    isDownloading ? 'جاري التحميل...' : 'تحديث الآن',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  static Future<void> _downloadAndInstallApk(
    String url, {
    required void Function(double progress, String label) onProgress,
    required void Function(String error) onError,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set('User-Agent', 'KAWLANI-Player-Updater');
      final response = await request.close();
      if (response.statusCode != 200) {
        onError('فشل تحميل ملف التحديث (رمز: ${response.statusCode})');
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final apkFile = File('${tempDir.path}/kawlani_player_update.apk');
      if (await apkFile.exists()) {
        await apkFile.delete();
      }

      final sink = apkFile.openWrite();
      final totalBytes = response.contentLength;
      int receivedBytes = 0;

      await for (final chunk in response) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes > 0) {
          final ratio = (receivedBytes / totalBytes).clamp(0.0, 1.0);
          final pct = (ratio * 100).round();
          final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          final mbTotal = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
          onProgress(ratio, 'تم تحميل $mbDone MB من $mbTotal MB ($pct%)');
        } else {
          final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          onProgress(0.0, 'تم تحميل $mbDone MB...');
        }
      }

      await sink.flush();
      await sink.close();

      onProgress(1.0, 'اكتمل التحميل، جاري فتح التثبيت...');
      await _updaterChannel.invokeMethod('installApk', {'path': apkFile.path});
    } catch (e) {
      onError('حدث خطأ أثناء التحديث: $e');
    } finally {
      client.close(force: true);
    }
  }
}