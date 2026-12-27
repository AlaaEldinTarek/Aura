/// Calculation methods for prayer times
enum CalculationMethod {
  // Muslim World League (default)
  muslimWorldLeague(
    value: 'MuslimWorldLeague',
    nameEn: 'Muslim World League',
    nameAr: 'رابطة العالم الإسلامي',
    description: 'Muslim World League (MWL)',
    descriptionAr: 'رابطة العالم الإسلامي',
  ),

  // Islamic Society of North America (ISNA)
  isna(
    value: 'NorthAmerica',
    nameEn: 'ISNA (North America)',
    nameAr: 'أمريكا الشمالية',
    description: 'Islamic Society of North America',
    descriptionAr: 'الجمعية الإسلامية في أمريكا الشمالية',
  ),

  // Egyptian General Authority of Survey
  egyptian(
    value: 'Egyptian',
    nameEn: 'Egyptian General Authority',
    nameAr: 'المعهد المصري',
    description: 'Egyptian General Authority of Survey',
    descriptionAr: 'المعهد المصري للمساحة',
  ),

  // Umm Al-Qura University, Makkah
  makkah(
    value: 'UmmAlQura',
    nameEn: 'Umm Al-Qura University, Makkah',
    nameAr: 'أم القرى',
    description: 'Umm Al-Qura University, Makkah',
    descriptionAr: 'جامعة أم القرى بمكة المكرمة',
  ),

  // University of Islamic Sciences, Karachi
  karachi(
    value: 'Karachi',
    nameEn: 'University of Islamic Sciences, Karachi',
    nameAr: 'جامعة كراتشي',
    description: 'University of Islamic Sciences, Karachi',
    descriptionAr: 'جامعة العلوم الإسلامية في كراتشي',
  ),

  // Institute of Geophysics, University of Tehran
  tehran(
    value: 'Tehran',
    nameEn: 'Tehran',
    nameAr: 'طهران',
    description: 'Institute of Geophysics, University of Tehran',
    descriptionAr: 'معهد الجيوفيزياء، جامعة طهران',
  ),

  // Kuwaiti Ministry of Awqaf and Islamic Affairs
  kuwait(
    value: 'Kuwait',
    nameEn: 'Kuwait',
    nameAr: 'الكويت',
    description: 'Kuwait calculation method',
    descriptionAr: 'طريقة حساب الكويت',
  ),

  // Fixed angle method (12 degrees)
  fixedAngle(
    value: 'fixedAngle',
    nameEn: 'fixedAngle',
    nameAr: 'fixedAngle',
    description: 'fixedAngle',
    descriptionAr: 'fixedAngle',
  ),

  // Proportional method
  proportional(
    value: 'proportional',
    nameEn: 'proportional',
    nameAr: 'proportional',
    description: 'proportional',
    descriptionAr: 'proportional',
  ),

  // Qatar (Umm al-Qura variant with an 18° Fajr)
  qatar(
    value: 'Qatar',
    nameEn: 'Qatar',
    nameAr: 'قطر',
    description: 'Qatar calculation method',
    descriptionAr: 'طريقة حساب قطر',
  ),

  // Dubai (The Gulf Region)
  dubai(
    value: 'Dubai',
    nameEn: 'Dubai',
    nameAr: 'دبي',
    description: 'Dubai calculation method',
    descriptionAr: 'طريقة حساب دبي',
  ),

  // Diyanet, Turkey
  turkey(
    value: 'Turkey',
    nameEn: 'Turkey',
    nameAr: 'تركيا',
    description: 'Diyanet (Turkey) calculation method',
    descriptionAr: 'طريقة حساب رئاسة الشؤون الدينية التركية',
  ),

  // Singapore
  singapore(
    value: 'Singapore',
    nameEn: 'Singapore',
    nameAr: 'سنغافورة',
    description: 'Singapore calculation method',
    descriptionAr: 'طريقة حساب سنغافورة',
  ),

  // Moonsighting Committee (seasonal Fajr/Isha bounds)
  moonsightingCommittee(
    value: 'MoonsightingCommittee',
    nameEn: 'Moonsighting Committee',
    nameAr: 'لجنة الرؤية',
    description: 'Moonsighting Committee (global)',
    descriptionAr: 'لجنة الرؤية (عالمية)',
  );

  /// The string the settings screens store in the `calculation_method` pref
  /// ('UmmAlQura', 'NorthAmerica' ...). Native receives [name] instead. The two
  /// methods outside the picker ([fixedAngle], [proportional]) carry their name
  /// here and in every text field; none of it is ever shown.
  final String value;
  final String nameEn;
  final String nameAr;
  final String description;
  final String descriptionAr;

  const CalculationMethod({
    required this.value,
    required this.nameEn,
    required this.nameAr,
    required this.description,
    required this.descriptionAr,
  });

  /// The 12 methods the picker offers (every method except [fixedAngle] and
  /// [proportional]), in enum order.
  static const List<CalculationMethod> uiMethods = [
    muslimWorldLeague,
    isna,
    egyptian,
    makkah,
    karachi,
    tehran,
    kuwait,
    qatar,
    dubai,
    turkey,
    singapore,
    moonsightingCommittee,
  ];

  String getLocalizedName(bool isArabic, {bool showDescription = false}) {
    if (showDescription) {
      return isArabic ? descriptionAr : description;
    }
    return isArabic ? nameAr : nameEn;
  }

  /// The picker method stored as [value]; unknown → [muslimWorldLeague].
  static CalculationMethod fromValue(String value) {
    return uiMethods.firstWhere(
      (method) => method.value == value,
      orElse: () => muslimWorldLeague,
    );
  }
}

/// Maps a stored `calculation_method` pref to its internal method.
///
/// Accepts the picker values saved by the settings screens
/// (`CalculationMethod.value`, e.g. 'UmmAlQura', 'Qatar') and an exact
/// enum name ('makkah'). Each UI value maps to its own method. Null or unknown
/// → [CalculationMethod.muslimWorldLeague]. The enum names are what native
/// receives as `prayer_calc_method` (contract, see contracts/prefs-keys.md).
CalculationMethod calculationMethodFromPref(String? value) {
  for (final m in CalculationMethod.uiMethods) {
    if (m.value == value) return m;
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
