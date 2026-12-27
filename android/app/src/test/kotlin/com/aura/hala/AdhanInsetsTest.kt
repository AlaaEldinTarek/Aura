package com.aura.hala

import org.junit.Assert.assertEquals
import org.junit.Test

/** A34-5: the adhan screen only adds system-bar insets on Android 15+. */
class AdhanInsetsTest {
    @Test
    fun `below Android 15 nothing is added`() {
        assertEquals(Pair(0, 0), AdhanFullScreenActivity.adhanInsetsToApply(29, 80, 126)) // nova 5T
        assertEquals(Pair(0, 0), AdhanFullScreenActivity.adhanInsetsToApply(34, 80, 126))
    }

    @Test
    fun `Android 15 and newer pass the insets through`() {
        assertEquals(Pair(80, 126), AdhanFullScreenActivity.adhanInsetsToApply(35, 80, 126))
        assertEquals(Pair(80, 126), AdhanFullScreenActivity.adhanInsetsToApply(36, 80, 126)) // Galaxy A34
    }

    @Test
    fun `negative insets never shrink the margins`() {
        assertEquals(Pair(0, 0), AdhanFullScreenActivity.adhanInsetsToApply(36, -5, -1))
    }
}
