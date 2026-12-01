package com.aura.hala

import org.junit.Assert.*
import org.junit.Test

/** A34-1: the collapsed notification uses its own compact layout, one per theme x direction. */
class CollapsedLayoutTest {
    @Test
    fun `each theme and direction gets its own collapsed layout`() {
        val ids = listOf(
            PrayerForegroundService.collapsedLayoutId(isDark = false, isArabic = false),
            PrayerForegroundService.collapsedLayoutId(isDark = false, isArabic = true),
            PrayerForegroundService.collapsedLayoutId(isDark = true, isArabic = false),
            PrayerForegroundService.collapsedLayoutId(isDark = true, isArabic = true),
        )
        assertEquals(4, ids.toSet().size)
    }

    @Test
    fun `collapsed layouts are never the tall expanded layouts`() {
        val expanded = setOf(
            R.layout.notification_large, R.layout.notification_large_rtl,
            R.layout.notification_large_dark, R.layout.notification_large_dark_rtl,
            R.layout.notification_actions, R.layout.notification_actions_rtl,
            R.layout.notification_actions_dark, R.layout.notification_actions_dark_rtl,
        )
        for (dark in listOf(false, true)) for (ar in listOf(false, true)) {
            assertFalse(PrayerForegroundService.collapsedLayoutId(dark, ar) in expanded)
        }
    }

    @Test
    fun `mapping matches the layout names`() {
        assertEquals(R.layout.notification_collapsed, PrayerForegroundService.collapsedLayoutId(false, false))
        assertEquals(R.layout.notification_collapsed_rtl, PrayerForegroundService.collapsedLayoutId(false, true))
        assertEquals(R.layout.notification_collapsed_dark, PrayerForegroundService.collapsedLayoutId(true, false))
        assertEquals(R.layout.notification_collapsed_dark_rtl, PrayerForegroundService.collapsedLayoutId(true, true))
    }

    @Test
    fun `compact collapsed card is Android 12 and newer only`() {
        assertFalse(PrayerForegroundService.useCompactCollapsed(24))
        assertFalse(PrayerForegroundService.useCompactCollapsed(29)) // nova 5T
        assertFalse(PrayerForegroundService.useCompactCollapsed(30))
        assertTrue(PrayerForegroundService.useCompactCollapsed(31))
        assertTrue(PrayerForegroundService.useCompactCollapsed(36)) // Galaxy A34
    }
}
