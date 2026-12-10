import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

class SmartGreetingBanner extends StatelessWidget {
  final Color accent;
  final Color cardColor;
  final ValueNotifier<int> motivationTick;

  const SmartGreetingBanner({
    super.key,
    required this.accent,
    required this.cardColor,
    required this.motivationTick,
  });

  bool _isNearPrayerTime(DateTime now) {
    final totalMinutes = now.hour * 60 + now.minute;
    const prayerWindows = <(int, int)>[
      (4 * 60 + 40, 5 * 60 + 25),
      (11 * 60 + 50, 12 * 60 + 35),
      (15 * 60 + 10, 15 * 60 + 50),
      (17 * 60 + 40, 18 * 60 + 20),
      (19 * 60 + 0, 19 * 60 + 45),
    ];
    for (final window in prayerWindows) {
      if (totalMinutes >= window.$1 && totalMinutes <= window.$2) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    return ValueListenableBuilder<String>(
      valueListenable: AppThemeController.userName,
      builder: (context, savedName, _) {
        return ValueListenableBuilder<int>(
          valueListenable: motivationTick,
          builder: (context, tick, _) {
            final now = DateTime.now();
            final hasName = savedName.isNotEmpty;
            final callName = hasName ? ' يا $savedName' : '';
            final directName = hasName ? ' $savedName' : '';

            final quotes = <String>[
              'الإتقان في العمل هو البصمة التي تبقى بعدك',
              'الخطوة التي تبدأها اليوم تصنع الفارق غداً',
              'استثمر وقتك بذكاء، فالنجاح يصنعه الاستمرار',
              'اجعل كل يوم خطوة أقرب نحو طموحك الكبير',
            ];
            final activeQuote = quotes[tick % quotes.length];

            late final String headline;
            late final String subline;
            late final IconData icon;

            final totalMinutes = now.hour * 60 + now.minute;
            final isAfterMidnight =
                totalMinutes >= 0 && totalMinutes < (4 * 60 + 40);
            final isMorning = now.hour >= 5 && now.hour < 12;
            final isFridayDaytime =
                now.weekday == DateTime.friday && now.hour >= 6 && now.hour < 18;

            if (_isNearPrayerTime(now)) {
              headline = 'لا يلهيك المشغل عن الصلاة$callName';
              subline = 'حان الآن موعد الصلاة، بادر إليها في وقتها';
              icon = Icons.mosque_rounded;
            } else if (isAfterMidnight) {
              headline = 'قم نم لتصبح ناجحاً$callName';
              subline = 'الراحة المبكرة سر النشاط والإنجاز غداً';
              icon = Icons.bedtime_rounded;
            } else if (isFridayDaytime) {
              headline = 'جمعة مباركة$callName';
              subline = activeQuote;
              icon = Icons.auto_awesome_rounded;
            } else if (isMorning) {
              headline = 'صباح الهمّة والإنجاز$directName';
              subline = activeQuote;
              icon = Icons.wb_sunny_rounded;
            } else {
              headline = 'مساء الهمّة والإنجاز$directName';
              subline = activeQuote;
              icon = Icons.nights_stay_rounded;
            }

            return Container(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
                gradient: LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: [
                    accent.withValues(alpha: 0.14),
                    cardColor,
                  ],
                ),
              ),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(icon, color: accent, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            headline,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 350),
                            child: Text(
                              subline,
                              key: ValueKey<String>(subline),
                              style: TextStyle(
                                color: subTextColor,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
