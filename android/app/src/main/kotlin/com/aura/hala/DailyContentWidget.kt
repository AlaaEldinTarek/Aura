package com.aura.hala

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.util.Log
import android.widget.RemoteViews
import java.util.Calendar

class DailyContentWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) updateAppWidget(context, appWidgetManager, id)
        scheduleWidgetUpdate(context)
        PrayerRescheduler.rearmIfMissingAsync(context, goAsync(), "widget_daily") // F58: EMUI sends no boot broadcast
    }

    override fun onEnabled(context: Context) {
        Log.d(TAG, "DailyContentWidget enabled")
        scheduleWidgetUpdate(context)
    }

    override fun onDisabled(context: Context) {
        Log.d(TAG, "DailyContentWidget disabled")
        cancelWidgetUpdate(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == AppWidgetManager.ACTION_APPWIDGET_UPDATE ||
            intent.action == ACTION_DAILY_UPDATE) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, DailyContentWidget::class.java))
            for (id in ids) updateAppWidget(context, manager, id)
        }
    }

    companion object {
        private const val TAG = "DailyContentWidget"
        private const val ACTION_DAILY_UPDATE = "com.aura.hala.DAILY_CONTENT_UPDATE"

        data class ContentItem(
            val type: String,
            val arabic: String,
            val translation: String,
            val source: String,
            val translationAr: String,
            val sourceAr: String
        )

        // Same items, same order and same text as DailyContentService._content
        // (lib/core/services/daily_content_service.dart); test/features/daily_content/
        // widget_list_sync_test.dart keeps the two in step. Arabic mode shows translationAr and
        // sourceAr (F43a); sourceAr is stored with Western digits and converted when shown.
        private val CONTENT = listOf(
            ContentItem("ayah", "إِنَّ مَعَ الْعُسْرِ يُسْرًا", "Indeed, with hardship comes ease.", "Ash-Sharh 94:6", "إن مع الضيق فرجًا.", "الشرح 94:6"),
            ContentItem("ayah", "وَمَن يَتَوَكَّلْ عَلَى اللَّهِ فَهُوَ حَسْبُهُ", "And whoever relies upon Allah — then He is sufficient for him.", "At-Talaq 65:3", "ومن يعتمد على الله فهو كافيه.", "الطلاق 65:3"),
            ContentItem("ayah", "فَاذْكُرُونِي أَذْكُرْكُمْ وَاشْكُرُوا لِي وَلَا تَكْفُرُونِ", "So remember Me; I will remember you. And be grateful to Me and do not deny Me.", "Al-Baqarah 2:152", "اذكروني بالطاعة والثناء أذكركم بالثناء عليكم في الملأ الأعلى، واشكروا لي ولا تجحدوا نعمتي.", "البقرة 2:152"),
            ContentItem("ayah", "وَلَا تَهِنُوا وَلَا تَحْزَنُوا وَأَنتُمُ الْأَعْلَوْنَ إِن كُنتُم مُّؤْمِنِينَ", "Do not weaken and do not grieve, and you will be superior if you are true believers.", "Aal-e-Imran 3:139", "ولا تضعفوا ولا تحزنوا، وأنتم الغالبون إن كنتم مؤمنين حقًا.", "آل عمران 3:139"),
            ContentItem("ayah", "يَا أَيُّهَا الَّذِينَ آمَنُوا اسْتَعِينُوا بِالصَّبْرِ وَالصَّلَاةِ", "O you who have believed, seek help through patience and prayer.", "Al-Baqarah 2:153", "يا أيها الذين آمنوا استعينوا على أموركم بالصبر والصلاة.", "البقرة 2:153"),
            ContentItem("ayah", "وَإِذَا سَأَلَكَ عِبَادِي عَنِّي فَإِنِّي قَرِيبٌ", "And when My servants ask you about Me — indeed I am near.", "Al-Baqarah 2:186", "وإذا سألك عبادي عني فإني قريب منهم، أجيب دعوة الداعي إذا دعاني.", "البقرة 2:186"),
            ContentItem("ayah", "حَسْبُنَا اللَّهُ وَنِعْمَ الْوَكِيلُ", "Allah is sufficient for us, and He is the best Disposer of affairs.", "Aal-e-Imran 3:173", "الله كافينا، ونعم المتولي لأمورنا.", "آل عمران 3:173"),
            ContentItem("ayah", "إِنَّ اللَّهَ مَعَ الصَّابِرِينَ", "Indeed, Allah is with the patient.", "Al-Baqarah 2:153", "إن الله مع الصابرين بالعون والتأييد.", "البقرة 2:153"),
            ContentItem("ayah", "وَقُل رَّبِّ زِدْنِي عِلْمًا", "And say: My Lord, increase me in knowledge.", "Ta-Ha 20:114", "وقل: ربِّ زدني علمًا.", "طه 20:114"),
            ContentItem("ayah", "رَبَّنَا آتِنَا فِي الدُّنْيَا حَسَنَةً وَفِي الْآخِرَةِ حَسَنَةً", "Our Lord, give us in this world good and in the Hereafter good.", "Al-Baqarah 2:201", "ربنا أعطنا في الدنيا عافية وخيرًا، وفي الآخرة الجنة.", "البقرة 2:201"),
            ContentItem("hadith", "إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ", "Actions are judged by intentions.", "Bukhari & Muslim", "قبول الأعمال وثوابها يكون بحسب نية صاحبها.", "البخاري ومسلم"),
            ContentItem("hadith", "خَيْرُكُمْ مَنْ تَعَلَّمَ الْقُرْآنَ وَعَلَّمَهُ", "The best of you are those who learn the Quran and teach it.", "Bukhari", "أفضل الناس من تعلّم القرآن وعلّمه غيره.", "البخاري"),
            ContentItem("hadith", "الْمُسْلِمُ مَنْ سَلِمَ الْمُسْلِمُونَ مِنْ لِسَانِهِ وَيَدِهِ", "A Muslim is one from whose tongue and hand other Muslims are safe.", "Bukhari & Muslim", "المسلم الكامل من سلم الناس من أذى لسانه ويده.", "البخاري ومسلم"),
            ContentItem("hadith", "لَا يُؤْمِنُ أَحَدُكُمْ حَتَّى يُحِبَّ لِأَخِيهِ مَا يُحِبُّ لِنَفْسِهِ", "None of you truly believes until he loves for his brother what he loves for himself.", "Bukhari & Muslim", "لا يكتمل إيمان المرء حتى يحب لأخيه من الخير ما يحب لنفسه.", "البخاري ومسلم"),
            ContentItem("hadith", "الدُّنْيَا سِجْنُ الْمُؤْمِنِ وَجَنَّةُ الْكَافِرِ", "The world is a prison for the believer and a paradise for the disbeliever.", "Muslim", "الدنيا بما فيها من تكاليف وابتلاء كالسجن للمؤمن مقارنة بنعيم الآخرة، وهي جنة الكافر لأنه لا نصيب له في الآخرة.", "مسلم"),
            ContentItem("hadith", "مَنْ صَلَّى الصُّبْحَ فَهُوَ فِي ذِمَّةِ اللَّهِ", "Whoever prays Fajr is under the protection of Allah.", "Muslim", "من صلى الفجر فهو في حفظ الله ورعايته.", "مسلم"),
            ContentItem("hadith", "أَحَبُّ الأَعْمَالِ إِلَى اللَّهِ أَدْوَمُهَا وَإِنْ قَلَّ", "The most beloved deeds to Allah are those done consistently, even if small.", "Bukhari & Muslim", "أحب الأعمال إلى الله ما داوم عليه صاحبه ولو كان قليلًا.", "البخاري ومسلم"),
            ContentItem("hadith", "تَبَسُّمُكَ فِي وَجْهِ أَخِيكَ صَدَقَةٌ", "Your smile in the face of your brother is charity.", "Tirmidhi", "ابتسامتك في وجه أخيك المسلم صدقة تؤجر عليها.", "الترمذي"),
            ContentItem("hadith", "مَنْ كَانَ يُؤْمِنُ بِاللَّهِ وَالْيَوْمِ الآخِرِ فَلْيَقُلْ خَيْرًا أَوْ لِيَصْمُتْ", "Whoever believes in Allah and the Last Day, let him speak good or remain silent.", "Bukhari & Muslim", "من كان مؤمنًا بالله واليوم الآخر فليقل خيرًا أو ليسكت.", "البخاري ومسلم"),
            ContentItem("hadith", "إِنَّ اللَّهَ جَمِيلٌ يُحِبُّ الْجَمَالَ", "Indeed Allah is beautiful and loves beauty.", "Muslim", "الله جميل في ذاته وصفاته، ويحب الجمال.", "مسلم")
        )

        fun updateAppWidget(context: Context, appWidgetManager: AppWidgetManager, id: Int) {
            val prefs = context.getSharedPreferences("aura_prayer_times", Context.MODE_PRIVATE)
            val language = prefs.getString("language", "en") ?: "en"
            val isArabic = language == "ar"

            val themeMode = prefs.getString("themeMode", "system") ?: "system"
            val isDark = when (themeMode) {
                "dark", "amoled" -> true
                "light" -> false
                else -> isSystemDarkTheme(context)
            }

            val layoutId = if (isDark) R.layout.daily_content_widget_dark else R.layout.daily_content_widget
            val views = RemoteViews(context.packageName, layoutId)

            // Calendar.DAY_OF_YEAR is 1-based; the Dart service is 0-based.
            val dayOfYear = Calendar.getInstance().get(Calendar.DAY_OF_YEAR) - 1
            val item = CONTENT[dayOfYear % CONTENT.size]

            val typeEmoji = if (item.type == "ayah") "📖" else "📜"
            val typeLabel = if (item.type == "ayah") {
                if (isArabic) "آية اليوم" else "Verse of the Day"
            } else {
                if (isArabic) "حديث اليوم" else "Hadith of the Day"
            }

            views.setTextViewText(R.id.widget_type_emoji, typeEmoji)
            views.setTextViewText(R.id.widget_type_label, typeLabel)
            views.setTextViewText(R.id.widget_source, if (isArabic) toArabicDigits(item.sourceAr) else item.source)
            views.setTextViewText(R.id.widget_arabic, item.arabic)
            views.setTextViewText(R.id.widget_translation, if (isArabic) item.translationAr else item.translation)

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            if (launchIntent != null) {
                val pi = PendingIntent.getActivity(
                    context, id, launchIntent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                )
                views.setOnClickPendingIntent(R.id.widget_root, pi)
            }

            appWidgetManager.updateAppWidget(id, views)
            Log.d(TAG, "Updated: ${item.type} | day=$dayOfYear | ${item.source}")
        }

        private fun toArabicDigits(text: String): String =
            text.map { val i = "0123456789".indexOf(it); if (i >= 0) "٠١٢٣٤٥٦٧٨٩"[i] else it }.joinToString("")

        private fun isSystemDarkTheme(context: Context): Boolean {
            val nightMode = context.resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK
            return nightMode == android.content.res.Configuration.UI_MODE_NIGHT_YES
        }

        fun scheduleWidgetUpdate(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, DailyContentWidgetReceiver::class.java)
            val pendingIntent = PendingIntent.getBroadcast(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            // Update once daily at midnight
            val calendar = Calendar.getInstance().apply {
                add(Calendar.DAY_OF_YEAR, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 1)
                set(Calendar.SECOND, 0)
            }
            // RTC (not RTC_WAKEUP): no need to wake the phone at midnight —
            // the held alarm delivers on first wake-up after the day change.
            alarmManager.setRepeating(
                AlarmManager.RTC,
                calendar.timeInMillis,
                AlarmManager.INTERVAL_DAY,
                pendingIntent
            )
            Log.d(TAG, "Scheduled daily widget update")
        }

        private fun cancelWidgetUpdate(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, DailyContentWidgetReceiver::class.java)
            val pendingIntent = PendingIntent.getBroadcast(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager.cancel(pendingIntent)
        }
    }
}

class DailyContentWidgetReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.d("DailyContentWidget", "Broadcast received, updating widget")
        val appWidgetManager = AppWidgetManager.getInstance(context)
        val componentName = ComponentName(context, DailyContentWidget::class.java)
        val appWidgetIds = appWidgetManager.getAppWidgetIds(componentName)
        for (id in appWidgetIds) {
            DailyContentWidget.updateAppWidget(context, appWidgetManager, id)
        }
    }
}
