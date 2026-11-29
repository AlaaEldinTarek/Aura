enum DailyContentType { ayah, hadith }

class DailyContent {
  final DailyContentType type;
  final String arabic;
  final String translation;
  final String source; // surah:verse or hadith book
  final String translationAr; // short Arabic meaning, shown in Arabic mode
  final String sourceAr; // Arabic source, Western digits (formatted when shown)

  const DailyContent({
    required this.type,
    required this.arabic,
    required this.translation,
    required this.source,
    required this.translationAr,
    required this.sourceAr,
  });
}
