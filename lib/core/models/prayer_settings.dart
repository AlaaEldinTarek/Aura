/// Calculation methods for prayer times
enum CalculationMethod {
  // Muslim World League (default)
  muslimWorldLeague,

  // Islamic Society of North America (ISNA)
  isna,

  // Egyptian General Authority of Survey
  egyptian,

  // Umm Al-Qura University, Makkah
  makkah,

  // University of Islamic Sciences, Karachi
  karachi,

  // Institute of Geophysics, University of Tehran
  tehran,

  // Kuwaiti Ministry of Awqaf and Islamic Affairs
  kuwait,

  // Fixed angle method (12 degrees)
  fixedAngle,

  // Proportional method
  proportional,

  // Qatar (Umm al-Qura variant with an 18° Fajr)
  qatar,

  // Dubai (The Gulf Region)
  dubai,

  // Diyanet, Turkey
  turkey,

  // Singapore
  singapore,

  // Moonsighting Committee (seasonal Fajr/Isha bounds)
  moonsightingCommittee,
}

/// Maps a stored `calculation_method` pref to its internal method.
///
/// Accepts the picker values saved by the settings screens
/// (`AdhanCalculationMethod.value`, e.g. 'UmmAlQura', 'Qatar') and an exact
/// enum name ('makkah'). Each UI value maps to its own method. Null or unknown
/// → [CalculationMethod.muslimWorldLeague]. The enum names are what native
/// receives as `prayer_calc_method` (contract, see contracts/prefs-keys.md).
CalculationMethod calculationMethodFromPref(String? value) {
  switch (value) {
    case 'MuslimWorldLeague':
      return CalculationMethod.muslimWorldLeague;
    case 'Egyptian':
      return CalculationMethod.egyptian;
    case 'Karachi':
      return CalculationMethod.karachi;
    case 'UmmAlQura':
      return CalculationMethod.makkah;
    case 'NorthAmerica':
      return CalculationMethod.isna;
    case 'Kuwait':
      return CalculationMethod.kuwait;
    case 'Tehran':
      return CalculationMethod.tehran;
    case 'Qatar':
      return CalculationMethod.qatar;
    case 'Dubai':
      return CalculationMethod.dubai;
    case 'Turkey':
      return CalculationMethod.turkey;
    case 'Singapore':
      return CalculationMethod.singapore;
    case 'MoonsightingCommittee':
      return CalculationMethod.moonsightingCommittee;
  }
  for (final m in CalculationMethod.values) {
    if (m.name == value) return m;
  }
  return CalculationMethod.muslimWorldLeague;
}

/// Maps a stored `asr_madhab` pref ('Shafi' / 'Hanafi', any case) to its
/// madhab. Null or unknown → [AsrMadhab.shafi].
AsrMadhab asrMadhabFromPref(String? value) {
  final lower = value?.toLowerCase();
  for (final m in AsrMadhab.values) {
    if (m.name == lower) return m;
  }
  return AsrMadhab.shafi;
}

/// Madhab (school of thought) for Asr prayer calculation.
///
/// One type for the whole app (F49f). The case name (`shafi`, `hanafi`) is what
/// native receives as `prayer_asr_madhab`; [value] is what the settings screens
/// store in the `asr_madhab` pref ('Shafi' / 'Hanafi').
enum AsrMadhab {
  shafi(
    value: 'Shafi',
    nameEn: 'Shafi (Maliki, Shafi, Ja\'fari, Hanbali)',
    nameAr: 'شافعي (مالكي، شافعي، جعفري، حنبلي)',
    description: 'Asr prayer time when the shadow of an object is equal to its length',
    descriptionAr: 'وقت صلاة العصر عندما يكون طول الظل مساوياً لطول الجسم',
  ),
  hanafi(
    value: 'Hanafi',
    nameEn: 'Hanafi',
    nameAr: 'حنفي',
    description: 'Asr prayer time when the shadow of an object is twice its length',
    descriptionAr: 'وقت صلاة العصر عندما يكون طول الظل ضعف طول الجسم',
  );

  final String value;
  final String nameEn;
  final String nameAr;
  final String description;
  final String descriptionAr;

  const AsrMadhab({
    required this.value,
    required this.nameEn,
    required this.nameAr,
    required this.description,
    required this.descriptionAr,
  });

  String getLocalizedName(bool isArabic, {bool showDescription = false}) {
    if (showDescription) {
      return isArabic ? descriptionAr : description;
    }
    return isArabic ? nameAr : nameEn;
  }

  static AsrMadhab fromValue(String value) {
    return AsrMadhab.values.firstWhere(
      (madhab) => madhab.value == value,
      orElse: () => AsrMadhab.shafi,
    );
  }
}
