import 'dart:io';

import 'package:aura_app/core/models/prayer_settings.dart';
import 'package:flutter_test/flutter_test.dart';

// F49f characterization test. Pins every stored value, native name and shown
// string BEFORE the enums are merged, and must stay green after (the import of
// the UI AsrMadhab merged into the core one in P1, the AdhanCalculationMethod one in P2).
// The string snapshots below are copied verbatim from the UI enums on main
// (2026-12-06).
void main() {
  const madhabs = <String, Map<String, String>>{
    'shafi': {
      'value': 'Shafi',
      'nameEn': 'Shafi (Maliki, Shafi, Ja\'fari, Hanbali)',
      'nameAr': 'شافعي (مالكي، شافعي، جعفري، حنبلي)',
      'description': 'Asr prayer time when the shadow of an object is equal to its length',
      'descriptionAr': 'وقت صلاة العصر عندما يكون طول الظل مساوياً لطول الجسم',
    },
    'hanafi': {
      'value': 'Hanafi',
      'nameEn': 'Hanafi',
      'nameAr': 'حنفي',
      'description': 'Asr prayer time when the shadow of an object is twice its length',
      'descriptionAr': 'وقت صلاة العصر عندما يكون طول الظل ضعف طول الجسم',
    },
  };

  const methods = <String, Map<String, String>>{
    'muslimWorldLeague': {
      'value': 'MuslimWorldLeague',
      'nameEn': 'Muslim World League',
      'nameAr': 'رابطة العالم الإسلامي',
      'description': 'Muslim World League (MWL)',
      'descriptionAr': 'رابطة العالم الإسلامي',
    },
    'egyptian': {
      'value': 'Egyptian',
      'nameEn': 'Egyptian General Authority',
      'nameAr': 'المعهد المصري',
      'description': 'Egyptian General Authority of Survey',
      'descriptionAr': 'المعهد المصري للمساحة',
    },
    'karachi': {
      'value': 'Karachi',
      'nameEn': 'University of Islamic Sciences, Karachi',
      'nameAr': 'جامعة كراتشي',
      'description': 'University of Islamic Sciences, Karachi',
      'descriptionAr': 'جامعة العلوم الإسلامية في كراتشي',
    },
    'makkah': {
      'value': 'UmmAlQura',
      'nameEn': 'Umm Al-Qura University, Makkah',
      'nameAr': 'أم القرى',
      'description': 'Umm Al-Qura University, Makkah',
      'descriptionAr': 'جامعة أم القرى بمكة المكرمة',
    },
    'dubai': {
      'value': 'Dubai',
      'nameEn': 'Dubai',
      'nameAr': 'دبي',
      'description': 'Dubai calculation method',
      'descriptionAr': 'طريقة حساب دبي',
    },
    'moonsightingCommittee': {
      'value': 'MoonsightingCommittee',
      'nameEn': 'Moonsighting Committee',
      'nameAr': 'لجنة الرؤية',
      'description': 'Moonsighting Committee (global)',
      'descriptionAr': 'لجنة الرؤية (عالمية)',
    },
    'isna': {
      'value': 'NorthAmerica',
      'nameEn': 'ISNA (North America)',
      'nameAr': 'أمريكا الشمالية',
      'description': 'Islamic Society of North America',
      'descriptionAr': 'الجمعية الإسلامية في أمريكا الشمالية',
    },
    'kuwait': {
      'value': 'Kuwait',
      'nameEn': 'Kuwait',
      'nameAr': 'الكويت',
      'description': 'Kuwait calculation method',
      'descriptionAr': 'طريقة حساب الكويت',
    },
    'qatar': {
      'value': 'Qatar',
      'nameEn': 'Qatar',
      'nameAr': 'قطر',
      'description': 'Qatar calculation method',
      'descriptionAr': 'طريقة حساب قطر',
    },
    'singapore': {
      'value': 'Singapore',
      'nameEn': 'Singapore',
      'nameAr': 'سنغافورة',
      'description': 'Singapore calculation method',
      'descriptionAr': 'طريقة حساب سنغافورة',
    },
    'tehran': {
      'value': 'Tehran',
      'nameEn': 'Tehran',
      'nameAr': 'طهران',
      'description': 'Institute of Geophysics, University of Tehran',
      'descriptionAr': 'معهد الجيوفيزياء، جامعة طهران',
    },
    'turkey': {
      'value': 'Turkey',
      'nameEn': 'Turkey',
      'nameAr': 'تركيا',
      'description': 'Diyanet (Turkey) calculation method',
      'descriptionAr': 'طريقة حساب رئاسة الشؤون الدينية التركية',
    },
  };

  group('Asr madhab (F49f)', () {
    test('T1: the UI strings are unchanged', () {
      expect(AsrMadhab.values.map((m) => m.name).toSet(), madhabs.keys.toSet());
      for (final m in AsrMadhab.values) {
        final e = madhabs[m.name]!;
        expect(m.value, e['value'], reason: m.name);
        expect(m.nameEn, e['nameEn'], reason: m.name);
        expect(m.nameAr, e['nameAr'], reason: m.name);
        expect(m.description, e['description'], reason: m.name);
        expect(m.descriptionAr, e['descriptionAr'], reason: m.name);
      }
    });

    test('T2: stored values map to the core enum, native names stay', () {
      expect(asrMadhabFromPref('Shafi'), AsrMadhab.shafi);
      expect(asrMadhabFromPref('Hanafi'), AsrMadhab.hanafi);
      expect(asrMadhabFromPref('hanafi'), AsrMadhab.hanafi);
      expect(asrMadhabFromPref('HANAFI'), AsrMadhab.hanafi);
      expect(asrMadhabFromPref(null), AsrMadhab.shafi);
      expect(asrMadhabFromPref('nonsense'), AsrMadhab.shafi);
      expect(AsrMadhab.shafi.name, 'shafi');
      expect(AsrMadhab.hanafi.name, 'hanafi');
    });

    test('T3: the stored value of each UI madhab round trips', () {
      for (final m in AsrMadhab.values) {
        expect(AsrMadhab.fromValue(m.value), m);
        expect(asrMadhabFromPref(m.value).name, m.name);
      }
      expect(AsrMadhab.fromValue('unknown'), AsrMadhab.shafi);
    });
  });

  group('Calculation method (F49f)', () {
    test('T4: the 12 UI strings are unchanged', () {
      expect(CalculationMethod.uiMethods.map((m) => m.name).toSet(), methods.keys.toSet());
      for (final m in CalculationMethod.uiMethods) {
        final e = methods[m.name]!;
        expect(m.value, e['value'], reason: m.name);
        expect(m.nameEn, e['nameEn'], reason: m.name);
        expect(m.nameAr, e['nameAr'], reason: m.name);
        expect(m.description, e['description'], reason: m.name);
        expect(m.descriptionAr, e['descriptionAr'], reason: m.name);
      }
    });

    test('T5: every stored value maps to a core method; native names stay', () {
      const expected = <String, String>{
        'MuslimWorldLeague': 'muslimWorldLeague',
        'Egyptian': 'egyptian',
        'Karachi': 'karachi',
        'UmmAlQura': 'makkah',
        'NorthAmerica': 'isna',
        'Kuwait': 'kuwait',
        'Tehran': 'tehran',
        'Qatar': 'qatar',
        'Dubai': 'dubai',
        'Turkey': 'turkey',
        'Singapore': 'singapore',
        'MoonsightingCommittee': 'moonsightingCommittee',
      };
      expect(CalculationMethod.uiMethods.map((m) => m.value).toSet(), expected.keys.toSet());
      expected.forEach((stored, native) {
        expect(calculationMethodFromPref(stored).name, native, reason: stored);
      });
      for (final m in CalculationMethod.values) {
        expect(calculationMethodFromPref(m.name), m, reason: m.name);
      }
      expect(calculationMethodFromPref(null), CalculationMethod.muslimWorldLeague);
      expect(calculationMethodFromPref('nonsense'), CalculationMethod.muslimWorldLeague);
      expect(CalculationMethod.values.length, 14);
    });
  });

  group('One AsrMadhab (F49f P1)', () {
    test('T6: a single enum AsrMadhab; the dead setters and extensions are gone', () {
      final all = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .map((f) => f.readAsStringSync())
          .join('\n');
      expect(RegExp(r'enum AsrMadhab\b').allMatches(all).length, 1);
      expect(all, isNot(contains('setCalculationMethod(')));
      expect(all, isNot(contains('setAsrMadhab(')));
      expect(all, isNot(contains('AsrMadhabExtension')));
      expect(all, isNot(contains('CalculationMethodExtension')));
      expect(File('lib/features/settings/asr_madhab_selection.dart').existsSync(), isFalse);
    });
  });

  group('One calculation method type (F49f P2)', () {
    test('T7: AdhanCalculationMethod is gone; the picker lists the 12 methods', () {
      final all = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .map((f) => f.readAsStringSync())
          .join('\n');
      expect(RegExp(r'enum AdhanCalculationMethod\b').hasMatch(all), isFalse);
      expect(File('lib/features/settings/adhan_calculation_method.dart').existsSync(), isFalse);
      expect(CalculationMethod.uiMethods.length, 12);
      expect(CalculationMethod.uiMethods, isNot(contains(CalculationMethod.fixedAngle)));
      expect(CalculationMethod.uiMethods, isNot(contains(CalculationMethod.proportional)));
    });

    test('T8: fromValue keeps its old behavior', () {
      for (final m in CalculationMethod.uiMethods) {
        expect(CalculationMethod.fromValue(m.value), m, reason: m.name);
      }
      expect(CalculationMethod.fromValue('unknown'), CalculationMethod.muslimWorldLeague);
      // the native name form is not a stored picker value
      expect(CalculationMethod.fromValue('makkah'), CalculationMethod.muslimWorldLeague);
    });
  });
}
