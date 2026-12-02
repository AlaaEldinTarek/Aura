import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/haptic_feedback.dart' as app_haptic;
import '../../core/constants/app_constants.dart';
import '../../core/models/dhikr.dart';
import '../../core/models/prayer_record.dart';
import '../../core/services/dhikr_service.dart';
import 'custom_zikr_form_screen.dart';
import 'package:easy_localization/easy_localization.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/number_formatter.dart';
import '../../core/widgets/aura_button.dart';

/// Dhikr Counter (Tasbeeh) Screen
/// Digital tasbeeh with haptic feedback and progress tracking
class DhikrScreen extends ConsumerStatefulWidget {
  const DhikrScreen({super.key});

  @override
  ConsumerState<DhikrScreen> createState() => _DhikrScreenState();
}

class _DhikrScreenState extends ConsumerState<DhikrScreen>
    with TickerProviderStateMixin {
  int _currentCount = 0;
  int _currentTarget = 33;
  DhikrPreset? _selectedPreset;
  bool _isCompleted = false;

  // Custom presets
  List<DhikrPreset> _customPresets = [];
  static const String _customPresetsKey = 'custom_dhikr_presets';

  late AnimationController _pulseController;
  late AnimationController _progressController;
  late Animation<double> _pulseAnimation;
  late Animation<double> _progressAnimation;

  @override
  void initState() {
    super.initState();
    _selectedPreset = DhikrPresets.builtIn[0];
    _loadCustomPresets();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );

    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    _pulseAnimation = Tween<double>(begin: 1.0, end: 0.9).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _progressAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _progressController, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _progressController.dispose();
    super.dispose();
  }

  // ==================== Custom Presets Persistence ====================

  Future<void> _loadCustomPresets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_customPresetsKey);
      if (jsonStr != null) {
        final List<dynamic> jsonList = jsonDecode(jsonStr);
        setState(() {
          _customPresets = jsonList.map((e) => DhikrPreset.fromJson(e as Map<String, dynamic>)).toList();
        });
      }
    } catch (e) {
      debugPrint('Error loading custom presets: $e');
    }
  }

  Future<void> _saveCustomPresets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = jsonEncode(_customPresets.map((e) => e.toJson()).toList());
      await prefs.setString(_customPresetsKey, jsonStr);
    } catch (e) {
      debugPrint('Error saving custom presets: $e');
    }
  }

  List<DhikrPreset> get _allPresets => [...DhikrPresets.builtIn, ..._customPresets];

  // ==================== Counter Logic ====================

  void _incrementCounter() {
    if (_isCompleted) {
      _resetCounter();
      return;
    }

    unawaited(app_haptic.HapticFeedback.medium());

    setState(() {
      _currentCount++;
      if (_currentCount >= _currentTarget) {
        _isCompleted = true;
        _onComplete();
      }
    });

    _pulseController.forward().then((_) => _pulseController.reverse());
    _updateProgressAnimation();

  }

  void _resetCounter() {
    unawaited(app_haptic.HapticFeedback.light());
    setState(() {
      _currentCount = 0;
      _isCompleted = false;
    });
    _updateProgressAnimation();
  }

  void _updateProgressAnimation() {
    _progressController.animateTo(_currentCount / _currentTarget);
  }

  void _onComplete() {
    unawaited(app_haptic.HapticFeedback.heavy());

    // Persist session to Firestore
    final userId = getCurrentUserId();
    DhikrService.instance.recordSession(
      userId: userId,
      dhikrText: _selectedPreset?.displayName ?? '',
      count: _currentCount,
      target: _currentTarget,
    );


    // Show completion dialog
    _showCompletionDialog();
  }

  // ==================== Dialogs ====================

  void _showCompletionDialog() {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.radiusLarge),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle, color: Colors.green, size: 64),
            const SizedBox(height: 16),
            Text(
              'dhikr_complete_heading'.tr(),
              style: AppTypography.headingL.copyWith(
                fontWeight: FontWeight.bold,
                color: AppConstants.getPrimary(isDark),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'dhikr_complete_body'.tr(),
              style: AppTypography.bodyL.copyWith(color: Colors.grey.shade600),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: AuraButton.secondary(
                    label: 'dhikr_start_new'.tr(),
                    onPressed: () {
                      Navigator.pop(context);
                      _resetCounter();
                    },
                    expanded: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AuraButton(
                    label: 'dhikr_continue'.tr(),
                    onPressed: () {
                      Navigator.pop(context);
                      setState(() => _isCompleted = false);
                      _updateProgressAnimation();
                    },
                    expanded: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ==================== Preset Selector ====================

  void _showPresetSelector() {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final allPresets = _allPresets;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppConstants.paddingLarge),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'dhikr_select_zikr'.tr(),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: AppConstants.paddingMedium),

                // Built-in presets
                ...DhikrPresets.builtIn.map((preset) {
                  final isSelected = _selectedPreset?.id == preset.id && _selectedPreset?.name == preset.name;
                  return _buildPresetTile(preset, isSelected, isCustom: false);
                }),

                // Custom presets with edit/delete
                if (_customPresets.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                    child: Text(
                      'dhikr_custom_section'.tr(),
                      style: AppTypography.caption.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  ),
                  ..._customPresets.map((preset) {
                    final isSelected = _selectedPreset?.id == preset.id;
                    return _buildPresetTile(preset, isSelected, isCustom: true);
                  }),
                ],

                const SizedBox(height: AppConstants.paddingSmall),

                // Add Custom Zikr button
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  leading: CircleAvatar(
                    radius: 18,
                    backgroundColor: AppConstants.getPrimary(isDark).withOpacity(0.1),
                    child: Icon(Icons.add, color: AppConstants.getPrimary(isDark), size: 20),
                  ),
                  title: Text(
                    'dhikr_add_custom'.tr(),
                    style: AppTypography.label.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppConstants.getPrimary(isDark),
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    _openCustomZikrScreen();
                  },
                ),

                SizedBox(
                  height: (MediaQuery.of(context).viewInsets.bottom >
                              MediaQuery.of(context).viewPadding.bottom
                          ? MediaQuery.of(context).viewInsets.bottom
                          : MediaQuery.of(context).viewPadding.bottom) +
                      16,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildPresetTile(DhikrPreset preset, bool isSelected, {required bool isCustom}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: isSelected
            ? AppConstants.getPrimary(isDark)
            : Colors.grey.shade300,
        child: preset.arabicText.isNotEmpty
            ? Text(
                preset.arabicText[0],
                style: AppTypography.bodyL.copyWith(
                  color: isSelected ? Colors.white : Colors.black87,
                ),
              )
            : Icon(Icons.edit_note, size: 18, color: isSelected ? Colors.white : Colors.black87),
      ),
      title: Text(
        preset.arabicText.isNotEmpty ? preset.arabicText : preset.name,
        style: AppTypography.headingM.copyWith(
          fontWeight: FontWeight.bold,
          fontSize: preset.arabicText.isNotEmpty ? 20 : 16,
        ),
      ),
      subtitle: preset.translation.isNotEmpty
          ? Text(preset.translation, style: AppTypography.caption)
          : null,
      trailing: isCustom
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isSelected) Icon(Icons.check_circle, color: AppConstants.getPrimary(isDark), size: 20),
                IconButton(
                  icon: Icon(Icons.edit_outlined, size: 18, color: Colors.grey.shade500),
                  onPressed: () {
                    Navigator.pop(context);
                    _openCustomZikrScreen(existing: preset);
                  },
                ),
                IconButton(
                  icon: Icon(Icons.delete_outline, size: 18, color: Colors.red.shade400),
                  onPressed: () {
                    Navigator.pop(context);
                    _deleteCustomZikr(preset);
                  },
                ),
              ],
            )
          : isSelected
              ? Icon(Icons.check_circle, color: AppConstants.getPrimary(isDark))
              : null,
      onTap: () {
        setState(() {
          _selectedPreset = preset;
          _currentTarget = preset.defaultTarget;
        });
        Navigator.pop(context);
        _resetCounter();
      },
    );
  }

  // ==================== Custom Zikr Form Screen ====================

  Future<void> _openCustomZikrScreen({DhikrPreset? existing}) async {
    final result = await Navigator.of(context).push<DhikrPreset>(
      MaterialPageRoute(
        builder: (_) => CustomZikrFormScreen(existingPreset: existing),
      ),
    );

    if (result == null || !mounted) return;

    final isEditing = existing != null;

    if (isEditing) {
      final index = _customPresets.indexWhere((p) => p.id == existing!.id);
      if (index != -1) {
        setState(() {
          _customPresets[index] = result;
          if (_selectedPreset?.id == existing.id) {
            _selectedPreset = result;
            _currentTarget = result.defaultTarget;
          }
        });
      }
    } else {
      setState(() {
        _customPresets.add(result);
      });
    }

    _saveCustomPresets();
  }

  void _deleteCustomZikr(DhikrPreset preset) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.radiusLarge),
        ),
        title: Text('dhikr_delete_title'.tr()),
        content: Text(
          isArabic
              ? 'هل تريد حذف "${preset.displayName}"؟'
              : 'Delete "${preset.displayName}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('cancel'.tr()),
          ),
          TextButton(
            onPressed: () {
              setState(() {
                _customPresets.removeWhere((p) => p.id == preset.id);
                // Reset selection if deleted preset was selected
                if (_selectedPreset?.id == preset.id) {
                  _selectedPreset = DhikrPresets.builtIn[0];
                  _currentTarget = _selectedPreset!.defaultTarget;
                  _currentCount = 0;
                  _isCompleted = false;
                }
              });
              _saveCustomPresets();
              Navigator.pop(context);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text('dhikr_delete_confirm'.tr()),
          ),
        ],
      ),
    );
  }

  // ==================== Target Selector ====================

  void _showTargetSelector() {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final lang = isArabic ? 'ar' : 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: EdgeInsets.fromLTRB(
          AppConstants.paddingLarge,
          AppConstants.paddingLarge,
          AppConstants.paddingLarge,
          AppConstants.paddingLarge + MediaQuery.of(context).viewPadding.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'dhikr_select_target'.tr(),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: AppConstants.paddingLarge),
            ...[33, 99, 100, 333, 1000].map((target) {
              return ListTile(
                title: Text(
                  NumberFormatter.withArabicNumeralsByLanguage('$target', lang),
                  style: AppTypography.headingL.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                trailing: _currentTarget == target
                    ? Icon(Icons.check_circle, color: AppConstants.getPrimary(isDark))
                    : null,
                onTap: () {
                  setState(() {
                    _currentTarget = target;
                  });
                  Navigator.pop(context);
                  _resetCounter();
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  // ==================== Build ====================

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final ts = MediaQuery.textScalerOf(context);

    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

    final scaffold = Scaffold(
      appBar: AppBar(
        title: Text('dhikr_title'.tr()),
        actions: [
          IconButton(
            icon: const Icon(Icons.bar_chart_rounded),
            onPressed: () {
              Navigator.of(context).pushNamed('/dhikr_stats');
            },
            tooltip: 'dhikr_statistics_tooltip'.tr(),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: _showPresetSelector,
            tooltip: 'dhikr_settings_tooltip'.tr(),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(ts.scale(AppConstants.paddingLarge)),
        child: Column(
          children: [
            // Preset selector
            GestureDetector(
              onTap: _showPresetSelector,
              child: Container(
                padding: EdgeInsets.all(ts.scale(AppConstants.paddingMedium)),
                decoration: BoxDecoration(
                  color: AppConstants.card(isDark),
                  borderRadius: BorderRadius.circular(AppConstants.radiusMedium),
                  border: Border.all(
                    color: AppConstants.border(isDark),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _selectedPreset?.isCustom == true ? Icons.edit_note : Icons.dashboard,
                      color: AppConstants.getPrimary(isDark),
                    ),
                    SizedBox(width: ts.scale(12.0)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selectedPreset?.displayName ?? 'Custom',
                            style: AppTypography.headingM.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppConstants.textPrimary(isDark),
                            ),
                          ),
                          if (_selectedPreset?.translation != null &&
                              _selectedPreset!.translation.isNotEmpty)
                            Text(
                              _selectedPreset!.translation,
                              style: AppTypography.label.copyWith(
                                color: AppConstants.textMuted(isDark),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right,
                        color: AppConstants.textMuted(isDark)),
                  ],
                ),
              ),
            ),

            SizedBox(height: ts.scale(AppConstants.paddingLarge)),

            // Counter display
            _buildCounterDisplay(context, isDark, isArabic),

            SizedBox(height: ts.scale(AppConstants.paddingLarge)),

            // Progress bar
            _buildProgressBar(context, isDark),

            SizedBox(height: ts.scale(AppConstants.paddingMedium)),

            // Target selector
            GestureDetector(
              onTap: _showTargetSelector,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: ts.scale(AppConstants.paddingMedium),
                  vertical: ts.scale(AppConstants.paddingSmall),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'dhikr_target_label'.tr(),
                      style: AppTypography.bodyM.copyWith(
                        color: AppConstants.textMuted(isDark),
                      ),
                    ),
                    Text(
                      NumberFormatter.withArabicNumeralsByLanguage('$_currentTarget', isArabic ? 'ar' : 'en'),
                      style: AppTypography.bodyM.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppConstants.getPrimary(isDark),
                      ),
                    ),
                    Icon(Icons.chevron_right, size: ts.scale(18.0), color: AppConstants.getPrimary(isDark)),
                  ],
                ),
              ),
            ),

            SizedBox(height: ts.scale(AppConstants.paddingLarge)),

            // Control buttons
            Row(
              children: [
                Expanded(
                  child: AuraButton.secondary(
                    label: 'dhikr_reset'.tr(),
                    onPressed: _resetCounter,
                    icon: const Icon(Icons.refresh),
                    expanded: true,
                  ),
                ),
                SizedBox(width: ts.scale(AppConstants.paddingMedium)),
                Expanded(
                  flex: 2,
                  child: AuraButton(
                    label: 'dhikr_count'.tr(),
                    onPressed: _incrementCounter,
                    expanded: true,
                  ),
                ),
              ],
            ),

            // Bottom padding
            const SizedBox(height: 32),
          ],
        ),
      ),
    );

    if (!isDesktop) return scaffold;

    // On desktop, Space bar increments the counter
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.space) {
          _incrementCounter();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: scaffold,
    );
  }

  Widget _buildCounterDisplay(BuildContext context, bool isDark, bool isArabic) {
    final ts = MediaQuery.textScalerOf(context);
    final lang = isArabic ? 'ar' : 'en';
    final countStr = NumberFormatter.withArabicNumeralsByLanguage('$_currentCount', lang);
    final targetStr = NumberFormatter.withArabicNumeralsByLanguage('$_currentTarget', lang);
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Transform.scale(
          scale: _pulseAnimation.value,
          child: GestureDetector(
            onTap: _incrementCounter,
            child: Semantics(
              button: true,
              label: '${'dhikr_counter_label'.tr()}: $countStr / $targetStr',
              child: Container(
              width: ts.scale(190.0),
              height: ts.scale(190.0),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: _isCompleted
                      ? [Colors.green.shade400, Colors.green.shade600]
                      : [
                          AppConstants.getPrimary(isDark),
                          AppConstants.getPrimary(isDark).withOpacity(0.7),
                        ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: (_isCompleted ? Colors.green : AppConstants.getPrimary(isDark))
                        .withOpacity(0.4),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    countStr,
                    style: AppTypography.displayL.copyWith(
                      fontSize: ts.scale(56.0),
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      height: 1,
                    ),
                    textScaler: TextScaler.noScaling,
                  ),
                  Text(
                    '/ $targetStr',
                    style: AppTypography.headingM.copyWith(
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withOpacity(0.8),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
        );
      },
    );
  }

  Widget _buildProgressBar(BuildContext context, bool isDark) {
    return AnimatedBuilder(
      animation: _progressAnimation,
      builder: (context, child) {
        return Container(
          height: 8,
          decoration: BoxDecoration(
            color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
            borderRadius: BorderRadius.circular(4),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: _progressAnimation.value,
            child: Container(
              decoration: BoxDecoration(
                color: _isCompleted ? Colors.green : AppConstants.getPrimary(isDark),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        );
      },
    );
  }
}
