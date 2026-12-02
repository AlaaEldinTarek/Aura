import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import '../constants/app_constants.dart';
import '../theme/app_typography.dart';
import 'aura_button.dart';

class TutorialStep {
  final GlobalKey targetKey;
  final String titleKey;
  final String bodyKey;

  const TutorialStep({
    required this.targetKey,
    required this.titleKey,
    required this.bodyKey,
  });
}

class TutorialOverlay extends StatefulWidget {
  final List<TutorialStep> steps;
  final int currentIndex;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  const TutorialOverlay({
    super.key,
    required this.steps,
    required this.currentIndex,
    required this.onNext,
    required this.onSkip,
  });

  @override
  State<TutorialOverlay> createState() => _TutorialOverlayState();
}

class _TutorialOverlayState extends State<TutorialOverlay>
    with TickerProviderStateMixin {
  late AnimationController _fadeController;
  late Animation<double> _fadeAnim;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _fadeAnim = CurvedAnimation(parent: _fadeController, curve: Curves.easeOut);
    _fadeController.forward();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
    _pulseAnim = CurvedAnimation(parent: _pulseController, curve: Curves.easeOut);
  }

  @override
  void didUpdateWidget(TutorialOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      _fadeController.reset();
      _fadeController.forward();
      _pulseController.reset();
      _pulseController.repeat();
    }
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final step = widget.steps[widget.currentIndex];
    final isLast = widget.currentIndex == widget.steps.length - 1;
    // Measure in the overlay the tour is drawn in (F64): on desktop that is
    // the content pane's overlay, right of the sidebar, not the whole window.
    final overlayBox =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final hasOverlayBox = overlayBox != null && overlayBox.hasSize;
    // Copy the size: a RenderBox's own Size object must not be handed to
    // another render object (debug size-ownership check).
    final screenSize = hasOverlayBox
        ? Size(overlayBox.size.width, overlayBox.size.height)
        : MediaQuery.of(context).size;

    final box = step.targetKey.currentContext?.findRenderObject() as RenderBox?;
    Rect targetRect = Rect.zero;
    if (box != null) {
      targetRect = box.localToGlobal(Offset.zero,
              ancestor: hasOverlayBox ? overlayBox : null) &
          box.size;
    }

    final isDesktop = !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
    final tooltipMaxWidth = isDesktop ? 560.0 : double.infinity;
    final tooltipHeight = isDesktop ? 260.0 : 220.0;

    final tooltipTop = targetRect.bottom + 16;
    final tooltipFitsBelow = tooltipTop + tooltipHeight < screenSize.height;
    final tooltipTop2 = tooltipFitsBelow
        ? tooltipTop
        : (targetRect.top - tooltipHeight - 16).clamp(16.0, screenSize.height - tooltipHeight);

    final primary = AppConstants.getPrimary(isDark);

    return FadeTransition(
      opacity: _fadeAnim,
      child: Stack(
        children: [
          // Dark overlay + cutout + pulsing border (all in one animated painter)
          GestureDetector(
            onTap: widget.onSkip,
            child: AnimatedBuilder(
              animation: _pulseAnim,
              builder: (_, __) => CustomPaint(
                painter: _OverlayPainter(
                  targetRect: targetRect,
                  overlayColor: Colors.black.withOpacity(0.75),
                  borderColor: primary,
                  radius: 20,
                  pulse: _pulseAnim.value,
                ),
                size: screenSize,
              ),
            ),
          ),

          // Tooltip bubble — centered with max width on desktop
          Positioned(
            left: 0,
            right: 0,
            top: tooltipTop2,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: tooltipMaxWidth),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: isDesktop ? 0 : 16),
                  child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppConstants.surface(isDark),
                borderRadius: BorderRadius.circular(AppConstants.radiusLarge),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${'tutorial_step'.tr()} ${widget.currentIndex + 1} ${'tutorial_of'.tr()} ${widget.steps.length}',
                    style: AppTypography.labelS.copyWith(
                      fontWeight: FontWeight.w600,
                      color: primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    step.titleKey.tr(),
                    style: AppTypography.headingS.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppConstants.textPrimary(isDark),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    step.bodyKey.tr(),
                    style: AppTypography.label.copyWith(
                      height: 1.5,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      AuraButton.ghost(
                        label: 'tutorial_skip'.tr(),
                        onPressed: widget.onSkip,
                        verticalPadding: 10,
                      ),
                      AuraButton(
                        label: isLast ? 'tutorial_done'.tr() : 'tutorial_next'.tr(),
                        onPressed: widget.onNext,
                        verticalPadding: 10,
                      ),
                    ],
                  ),
                ],
              ),
            ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Paints: dark overlay with cutout + solid border + pulsing expanding ring
class _OverlayPainter extends CustomPainter {
  final Rect targetRect;
  final Color overlayColor;
  final Color borderColor;
  final double radius;
  final double pulse; // 0.0 → 1.0, repeating

  _OverlayPainter({
    required this.targetRect,
    required this.overlayColor,
    required this.borderColor,
    required this.radius,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // The frame sits 4 px outside the target. A target that spans the full
    // width (nav bar, tab bars, stats row) would push the border past the
    // screen edge and clip it, so keep the frame inside the screen.
    var frame = targetRect.inflate(4);
    final clamped = frame.intersect((Offset.zero & size).deflate(3));
    if (clamped.width > 0 && clamped.height > 0) frame = clamped;

    // ── 1. Dark overlay with clear cutout ────────────────────────────────────
    canvas.saveLayer(Rect.fromLTWH(0, 0, size.width, size.height), Paint());
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = overlayColor);
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, Radius.circular(radius)),
      Paint()..blendMode = BlendMode.clear,
    );
    canvas.restore();

    if (targetRect == Rect.zero) return;

    // ── 2. Solid border ───────────────────────────────────────────────────────
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, Radius.circular(radius)),
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    // ── 3. Pulsing expanding ring ─────────────────────────────────────────────
    final expand = pulse * 22.0;
    final opacity = (1.0 - pulse) * 0.65;
    if (pulse > 0.01) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          frame.inflate(expand),
          Radius.circular(radius + expand),
        ),
        Paint()
          ..color = borderColor.withOpacity(opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (3.5 * (1 - pulse)).clamp(0.5, 3.5),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter old) =>
      old.targetRect != targetRect || old.pulse != pulse;
}

/// Shows the tutorial as a full-screen overlay
void showTutorial({
  required BuildContext context,
  required List<TutorialStep> steps,
  required VoidCallback onDone,
}) {
  int currentStep = 0;
  late OverlayEntry entry;

  void removeEntry() {
    entry.remove();
    onDone();
  }

  void nextStep() {
    if (currentStep < steps.length - 1) {
      final newStep = currentStep + 1;
      final nextContext = steps[newStep].targetKey.currentContext;

      Future<void> advance() async {
        if (nextContext != null) {
          try {
            final renderBox =
                nextContext.findRenderObject() as RenderBox?;
            bool alreadyVisible = false;
            if (renderBox != null && renderBox.hasSize) {
              final offset = renderBox.localToGlobal(Offset.zero);
              final mq = MediaQuery.of(nextContext);
              final targetRect = offset & renderBox.size;
              // The bottom nav bar (65 px) and the system navigation inset
              // sit on top of the page, so a target hidden behind them is
              // not visible and the tour must scroll it into view.
              final screenRect = Rect.fromLTRB(
                0,
                mq.viewPadding.top,
                mq.size.width,
                mq.size.height - mq.viewPadding.bottom - 65.0,
              );
              alreadyVisible = targetRect.top >= screenRect.top &&
                  targetRect.bottom <= screenRect.bottom &&
                  targetRect.left >= screenRect.left &&
                  targetRect.right <= screenRect.right;
            }
            if (!alreadyVisible) {
              await Scrollable.ensureVisible(
                nextContext,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeInOut,
                alignment: 0.25,
              );
            }
          } catch (_) {
            // target is not inside a scrollable (e.g. fixed nav bar) — skip scroll
          }
        }
        currentStep = newStep;
        entry.markNeedsBuild();
      }

      advance();
    } else {
      removeEntry();
    }
  }

  entry = OverlayEntry(
    builder: (_) => Material(
      color: Colors.transparent,
      child: TutorialOverlay(
        steps: steps,
        currentIndex: currentStep,
        onNext: nextStep,
        onSkip: removeEntry,
      ),
    ),
  );

  Overlay.of(context).insert(entry);
}
