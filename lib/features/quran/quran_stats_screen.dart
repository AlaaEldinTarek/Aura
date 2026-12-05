import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:easy_localization/easy_localization.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_typography.dart';
import '../../core/models/wird.dart';
import '../../core/providers/wird_provider.dart';
import '../../core/utils/number_formatter.dart';

class QuranStatsScreen extends ConsumerWidget {
  const QuranStatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(quranStatsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final primary = AppConstants.getPrimary(isDark);

    return Scaffold(
      appBar: AppBar(title: Text('quran_stats_title'.tr())),
      body: statsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (stats) => _StatsContent(
          stats: stats,
          isDark: isDark,
          isArabic: isArabic,
          primary: primary,
        ),
      ),
    );
  }
}

class _StatsContent extends StatelessWidget {
  final QuranStatsData stats;
  final bool isDark;
  final bool isArabic;
  final Color primary;

  const _StatsContent({
    required this.stats,
    required this.isDark,
    required this.isArabic,
    required this.primary,
  });

  String _n(Object v) => NumberFormatter.withArabicNumeralsByLanguage(
        v.toString(),
        isArabic ? 'ar' : 'en',
      );

  @override
  Widget build(BuildContext context) {
    final ts = MediaQuery.textScalerOf(context);
    final isJuz = stats.wirdUnit == WirdUnit.juz;
    final secondary = AppConstants.textSecondary(isDark);

    return SingleChildScrollView(
      padding: EdgeInsets.all(ts.scale(AppConstants.paddingMedium)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header badges ─────────────────────────────────────────────────
          Row(
            children: [
              Expanded(child: _BadgeCard(
                emoji: '📖',
                value: _n(isJuz ? stats.allCompletedJuz.length : stats.totalPages),
                label: isJuz
                    ? 'quran_stats_juz'.tr()
                    : 'quran_stats_header_pages'.tr(),
                primary: primary,
                isDark: isDark,
              )),
              SizedBox(width: ts.scale(12.0)),
              Expanded(child: _BadgeCard(
                emoji: '🏆',
                value: _n(stats.khatmCount),
                label: 'quran_stats_header_khatm'.tr(),
                primary: primary,
                isDark: isDark,
              )),
            ],
          ),
          SizedBox(height: ts.scale(16.0)),

          // ── Weekly bar chart ──────────────────────────────────────────────
          _SectionCard(
            isDark: isDark,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'quran_stats_weekly_chart'.tr(),
                  style: AppTypography.headingS.copyWith(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: ts.scale(16.0)),
                _BarChart(
                  values: isJuz ? stats.weeklyJuz : stats.weeklyPages,
                  primary: primary,
                  secondary: secondary,
                  isDark: isDark,
                  isArabic: isArabic,
                ),
              ],
            ),
          ),
          SizedBox(height: ts.scale(16.0)),

          // ── Stats grid ────────────────────────────────────────────────────
          _SectionCard(
            isDark: isDark,
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: _StatTile(
                      icon: Icons.local_fire_department,
                      iconColor: const Color(0xFFFF7043),
                      label: 'quran_stats_current_streak'.tr(),
                      value: '${_n(stats.currentStreak)} ${'quran_stats_days'.tr()}',
                      secondary: secondary,
                    )),
                    SizedBox(width: ts.scale(12.0)),
                    Expanded(child: _StatTile(
                      icon: Icons.emoji_events,
                      iconColor: const Color(0xFFFFB300),
                      label: 'quran_stats_best_streak'.tr(),
                      value: '${_n(stats.bestStreak)} ${'quran_stats_days'.tr()}',
                      secondary: secondary,
                    )),
                  ],
                ),
                SizedBox(height: ts.scale(12.0)),
                Row(
                  children: [
                    Expanded(child: _StatTile(
                      icon: Icons.auto_graph,
                      iconColor: primary,
                      label: 'quran_stats_avg_daily'.tr(),
                      value: isJuz
                          ? '${_n(stats.averageDaily.toStringAsFixed(1))} ${'quran_stats_juz'.tr()}'
                          : '${_n(stats.averageDaily.toStringAsFixed(1))} ${'quran_stats_pages'.tr()}',
                      secondary: secondary,
                    )),
                    SizedBox(width: ts.scale(12.0)),
                    Expanded(child: _StatTile(
                      icon: Icons.calendar_today,
                      iconColor: Colors.teal,
                      label: 'quran_stats_days_active'.tr(),
                      value: '${_n(stats.totalDays)} ${'quran_stats_days'.tr()}',
                      secondary: secondary,
                    )),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: ts.scale(16.0)),

          // Decision E: the juz progress circle belongs to juz mode only.
          if (isJuz) ...[
            // ── Khatm progress ────────────────────────────────────────────────
            _SectionCard(
              isDark: isDark,
              child: Column(
                children: [
                  Text(
                    'quran_stats_khatm_progress'.tr(),
                    style: AppTypography.headingS.copyWith(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: ts.scale(20.0)),
                  _KhatmCircle(
                    done: stats.allCompletedJuz.length,
                    total: 30,
                    primary: primary,
                    secondary: secondary,
                    isArabic: isArabic,
                  ),
                ],
              ),
            ),

          ],

          SizedBox(height: ts.scale(32.0).clamp(0.0, 48.0)),
        ],
      ),
    );
  }
}

// ── Reusable widgets ──────────────────────────────────────────────────────────

class _BadgeCard extends StatelessWidget {
  final String emoji;
  final String value;
  final String label;
  final Color primary;
  final bool isDark;

  const _BadgeCard({
    required this.emoji,
    required this.value,
    required this.label,
    required this.primary,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final ts = MediaQuery.textScalerOf(context);
    return Container(
      padding: EdgeInsets.symmetric(vertical: ts.scale(20.0), horizontal: ts.scale(12.0)),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [primary.withValues(alpha: 0.15), primary.withValues(alpha: 0.05)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppConstants.radiusMedium),
        border: Border.all(color: primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          Text(emoji, style: TextStyle(fontSize: ts.scale(28.0))),
          SizedBox(height: ts.scale(6.0)),
          Text(
            value,
            style: AppTypography.headingM.copyWith(fontWeight: FontWeight.bold, color: primary),
          ),
          SizedBox(height: ts.scale(2.0)),
          Text(
            label,
            style: AppTypography.labelS.copyWith(
              color: AppConstants.textSecondary(isDark),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final Widget child;
  final bool isDark;

  const _SectionCard({required this.child, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final ts = MediaQuery.textScalerOf(context);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppConstants.radiusMedium),
      ),
      child: Padding(
        padding: EdgeInsets.all(ts.scale(AppConstants.paddingMedium)),
        child: child,
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color secondary;

  const _StatTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.secondary,
  });

  @override
  Widget build(BuildContext context) {
    final ts = MediaQuery.textScalerOf(context);
    return Container(
      padding: EdgeInsets.all(ts.scale(12.0)),
      decoration: BoxDecoration(
        color: iconColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppConstants.radiusSmall),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: iconColor, size: ts.scale(20.0)),
          SizedBox(height: ts.scale(8.0)),
          Text(
            value,
            style: AppTypography.headingS.copyWith(fontWeight: FontWeight.bold),
          ),
          SizedBox(height: ts.scale(2.0)),
          Text(label, style: AppTypography.labelS.copyWith(color: secondary)),
        ],
      ),
    );
  }
}

class _KhatmCircle extends StatelessWidget {
  final int done;
  final int total;
  final Color primary;
  final Color secondary;
  final bool isArabic;

  const _KhatmCircle({
    required this.done,
    required this.total,
    required this.primary,
    required this.secondary,
    required this.isArabic,
  });

  String _n(int v) => NumberFormatter.withArabicNumeralsByLanguage(
        v.toString(),
        isArabic ? 'ar' : 'en',
      );

  @override
  Widget build(BuildContext context) {
    final ts = MediaQuery.textScalerOf(context);
    final ratio = total > 0 ? done / total : 0.0;
    final isComplete = done >= total;
    final sz = ts.scale(130.0);
    return SizedBox(
      width: sz,
      height: sz,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CircularProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            strokeWidth: 10,
            backgroundColor: secondary.withValues(alpha: 0.2),
            valueColor: AlwaysStoppedAnimation<Color>(isComplete ? Colors.green : primary),
          ),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_n(done)}/${'${_n(total)}'}',
                    style: AppTypography.headingM.copyWith(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'wird_unit_juz'.tr(),
                    style: AppTypography.caption.copyWith(color: secondary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Bar chart ─────────────────────────────────────────────────────────────────

class _BarChart extends StatelessWidget {
  final List<int> values;
  final Color primary;
  final Color secondary;
  final bool isDark;
  final bool isArabic;

  const _BarChart({
    required this.values,
    required this.primary,
    required this.secondary,
    required this.isDark,
    required this.isArabic,
  });

  String _dayLabel(int dayOffset) {
    final day = DateTime.now().subtract(Duration(days: 6 - dayOffset));
    if (isArabic) {
      const arDays = ['أح', 'إث', 'ثل', 'أر', 'خم', 'جم', 'سب'];
      return arDays[day.weekday % 7];
    }
    const enDays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
    return enDays[day.weekday - 1];
  }

  @override
  Widget build(BuildContext context) {
    final ts = MediaQuery.textScalerOf(context);
    final maxVal = values.isEmpty ? 0 : values.reduce(max);
    final hasData = maxVal > 0;

    if (!hasData) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: ts.scale(24.0)),
        child: Center(
          child: Text(
            'quran_stats_no_data'.tr(),
            style: AppTypography.bodyS.copyWith(color: secondary),
          ),
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: ts.scale(100.0),
          child: CustomPaint(
            size: Size.infinite,
            painter: _BarChartPainter(
              values: values,
              maxVal: maxVal,
              barColor: primary,
              todayColor: primary,
              bgColor: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.06),
            ),
          ),
        ),
        SizedBox(height: ts.scale(6.0)),
        Row(
          children: List.generate(7, (i) {
            final isToday = i == 6;
            return Expanded(
              child: Text(
                _dayLabel(i),
                textAlign: TextAlign.center,
                style: AppTypography.labelS.copyWith(
                  fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
                  color: isToday ? primary : secondary,
                ),
              ),
            );
          }),
        ),
      ],
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<int> values;
  final int maxVal;
  final Color barColor;
  final Color todayColor;
  final Color bgColor;

  const _BarChartPainter({
    required this.values,
    required this.maxVal,
    required this.barColor,
    required this.todayColor,
    required this.bgColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final effectiveMax = maxVal == 0 ? 1 : maxVal;
    final slotW = size.width / 7;
    final barW = slotW * 0.55;
    const radius = Radius.circular(5);

    final bgPaint = Paint()..color = bgColor;

    for (int i = 0; i < 7; i++) {
      final x = slotW * i + slotW / 2;
      final fillH = (values[i] / effectiveMax) * size.height;
      final isToday = i == 6;

      // Background track
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - barW / 2, 0, barW, size.height),
          radius,
        ),
        bgPaint,
      );

      // Filled portion
      if (fillH > 0) {
        final fillPaint = Paint()
          ..color = isToday ? todayColor : barColor.withValues(alpha: 0.75);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - barW / 2, size.height - fillH, barW, fillH),
            radius,
          ),
          fillPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BarChartPainter old) =>
      old.values.toString() != values.toString() ||
      old.barColor != barColor ||
      old.bgColor != bgColor;
}
