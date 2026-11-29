# Fix spec: F43a Arabic meaning and source for the daily content (and F51o item 4c)

Status: Done — P1 merged in PR #166 (merge af4b6f9), P2 in PR #167 (635b0bf). The Arabic wording was approved by the owner on 2026-11-29 and is still UNVERIFIED against a tafsir or hadith commentary. Device checks are in `.project-docs/STATE.md`.

Branch: `fix/f43a` (from main 26799fd). Tag: fix track LOW. Source: `reference/findings.md` F43(a); closes F51o item 4c.

Claims below were checked in source on 2026-11-29 unless labelled. No device check was run.

## Finding

In Arabic mode the verse / hadith of the day shows the Arabic text, then an English translation and an English source badge. The owner decided (2026-11-29) that Arabic mode should show Arabic instead: write an Arabic translation for all 20 items.

| Surface | Where | What it shows today | Result |
| --- | --- | --- | --- |
| Daily screen | `daily_content_screen.dart:94-122` | `content.translation` and `content.source` (English), right-aligned when the UI is Arabic | VERIFIED |
| Home card | `home_screen.dart:612-616, 647-655` | `content.source` badge and `content.translation` (English) | VERIFIED; was not in the original F43a note |
| Daily widget | `DailyContentWidget.kt:104,102` | `item.translation` and `item.source` (English) in both languages; `isArabic` is already read at `:78` | VERIFIED (this is F51o item 4c) |
| Data | `DailyContent` (`lib/core/models/daily_content.dart`) and `DailyContentService._content` (20 items) | only English `translation` and `source` | VERIFIED |

## Fix (one commit per phase)

### P1 — Dart: data model, content, screen and home card

1. Add two required fields to `DailyContent`: `translationAr` and `sourceAr`. `_content` gets all 20 values (table below, once approved).
2. `daily_content_screen.dart` and `home_screen.dart`: when the app language is Arabic show `translationAr` and `sourceAr`, otherwise the current English fields. Layout, alignment and styles unchanged.
3. Digits: `sourceAr` is stored with Western digits (same as `source`, so the native copy can match it exactly) and is shown through `NumberFormatter.withArabicNumerals(...)` in Arabic mode, per CLAUDE.md. `translationAr` contains no digits.
4. Tests (new file under `test/features/daily_content/`): all 20 items have non-empty `translationAr` and `sourceAr`; no item reuses its English text; `sourceAr` contains no Latin letters. This is a test case, covered by the same approval.

### P2 — Kotlin widget + sync test

1. `ContentItem` in `DailyContentWidget.kt` gets `translationAr` and `sourceAr`; the list is copied from the Dart service (same order, same text).
2. `updateAppWidget`: when `isArabic`, set `translationAr` and, for the source, `sourceAr` with digits converted to Arabic-Indic (small private helper, same mapping as `TasksWidget.toEA`). English mode unchanged.
3. Extend `test/features/daily_content/widget_list_sync_test.dart` so the Arabic fields are compared too (Dart vs Kotlin), and assert the widget picks the Arabic fields only when `isArabic`.

No prefs key, channel, notification ID or Firestore change in either phase.

## Arabic text to review

All Arabic below is written by Claude and was accepted by the owner as "wording OK" on 2026-11-29. It is still **UNVERIFIED** against a tafsir or hadith commentary; only the owner has reviewed it. It is a short plain-language meaning, not a quotation. Any later correction is a one-line change in P1.

| # | Source (EN → draft `sourceAr`) | Draft `translationAr` |
| --- | --- | --- |
| 1 | Ash-Sharh 94:6 → الشرح 94:6 | إن مع الضيق فرجًا. |
| 2 | At-Talaq 65:3 → الطلاق 65:3 | ومن يعتمد على الله فهو كافيه. |
| 3 | Al-Baqarah 2:152 → البقرة 2:152 | اذكروني بالطاعة والثناء أذكركم بالثناء عليكم في الملأ الأعلى، واشكروا لي ولا تجحدوا نعمتي. |
| 4 | Aal-e-Imran 3:139 → آل عمران 3:139 | ولا تضعفوا ولا تحزنوا، وأنتم الغالبون إن كنتم مؤمنين حقًا. |
| 5 | Al-Baqarah 2:153 → البقرة 2:153 | يا أيها الذين آمنوا استعينوا على أموركم بالصبر والصلاة. |
| 6 | Al-Baqarah 2:186 → البقرة 2:186 | وإذا سألك عبادي عني فإني قريب منهم، أجيب دعوة الداعي إذا دعاني. |
| 7 | Aal-e-Imran 3:173 → آل عمران 3:173 | الله كافينا، ونعم المتولي لأمورنا. |
| 8 | Al-Baqarah 2:153 → البقرة 2:153 | إن الله مع الصابرين بالعون والتأييد. |
| 9 | Ta-Ha 20:114 → طه 20:114 | وقل: ربِّ زدني علمًا. |
| 10 | Al-Baqarah 2:201 → البقرة 2:201 | ربنا أعطنا في الدنيا عافية وخيرًا، وفي الآخرة الجنة. |
| 11 | Bukhari & Muslim → البخاري ومسلم | قبول الأعمال وثوابها يكون بحسب نية صاحبها. |
| 12 | Bukhari → البخاري | أفضل الناس من تعلّم القرآن وعلّمه غيره. |
| 13 | Bukhari & Muslim → البخاري ومسلم | المسلم الكامل من سلم الناس من أذى لسانه ويده. |
| 14 | Bukhari & Muslim → البخاري ومسلم | لا يكتمل إيمان المرء حتى يحب لأخيه من الخير ما يحب لنفسه. |
| 15 | Muslim → مسلم | الدنيا بما فيها من تكاليف وابتلاء كالسجن للمؤمن مقارنة بنعيم الآخرة، وهي جنة الكافر لأنه لا نصيب له في الآخرة. |
| 16 | Muslim → مسلم | من صلى الفجر فهو في حفظ الله ورعايته. |
| 17 | Bukhari & Muslim → البخاري ومسلم | أحب الأعمال إلى الله ما داوم عليه صاحبه ولو كان قليلًا. |
| 18 | Tirmidhi → الترمذي | ابتسامتك في وجه أخيك المسلم صدقة تؤجر عليها. |
| 19 | Bukhari & Muslim → البخاري ومسلم | من كان مؤمنًا بالله واليوم الآخر فليقل خيرًا أو ليسكت. |
| 20 | Muslim → مسلم | الله جميل في ذاته وصفاته، ويحب الجمال. |

Item numbers follow the order of `DailyContentService._content`. Items 11-20 are hadiths: their Arabic text already is the original, so the draft line is a short explanation, not a translation.

Reviewed 2026-11-29 against التفسير الميسر (Tafsir Al-Muyassar, public Quran.com API, tafsir id 16) for the ten verses (rows 1-10): rows 2, 4, 5, 7, 8 and 9 already matched; rows 1, 3, 6 and 10 were reworded to follow it (rows above show the current text). The hadith explanations (rows 11-20) have **not** been checked against a commentary and stay UNVERIFIED.

## Decisions (owner)

**Answered 2026-11-29:** (1) "wording OK", the table above stands. (2) Hadiths (11-20) show the short Arabic explanation as drafted: the owner accepted the table including those lines and did not ask to drop them (taken from "wording OK", not stated separately).

## Files changed

- P1: `lib/core/models/daily_content.dart`, `lib/core/services/daily_content_service.dart`, `lib/features/daily_content/daily_content_screen.dart`, `lib/features/home/home_screen.dart`, new test file.
- P2: `DailyContentWidget.kt`, `test/features/daily_content/widget_list_sync_test.dart`.
- Docs after merge: `STATE.md`, `work-queue.md`, F51o spec note (item 4c closed).

## Verification

- `flutter analyze` and `flutter test`: pass/fail only. `:app:compileDebugKotlin` for P2.
- Device (owner-observed): Arabic app shows Arabic meaning and Arabic source with Arabic-Indic digits on the daily screen, the home card and the daily widget; English app unchanged on all three.

## Risks

- Visible text change for every Arabic user (intended). English mode must stay byte-identical; the tests cover the data, the device check covers the layout.
- Religious wording: a wrong or loose meaning is worse than none. Mitigation: owner review before P1; drafts are plain paraphrases of the verse or hadith text already in the app.
- Longer Arabic lines may wrap differently in the widget (fixed size). UNVERIFIED until seen on a device.
- Dart and Kotlin lists can drift; the sync test (extended in P2) compares the Arabic fields too.
- Out of scope: F43b (inline EN/AR title strings), the Dart `_dayOfYear` DST edge, widget English-mode text.
