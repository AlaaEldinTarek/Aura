package com.aura.hala

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * F51t. Spec: docs/designs/fix-focus-done-task-card.md, Option A. "Done" in Focus Mode removes the task's reminder card
 * by finding it through its own extras. JVM only: the notification scan needs a device (device check D1).
 */
class TaskCardCancelTest {

    private fun source(name: String): String {
        val f = File("src/main/kotlin/com/aura/hala/$name")
        assertTrue("source not found: ${f.absolutePath}", f.exists())
        return f.readText().replace("\r\n", "\n") // checkout may use CRLF
    }

    // --- T1: which notification counts as the card of a task ---

    @Test
    fun `a marked card with the same task id matches`() {
        assertTrue(TaskReminderCard.isCardOfTask(true, "task-1", "task-1"))
    }

    @Test
    fun `another task id does not match`() {
        assertFalse(TaskReminderCard.isCardOfTask(true, "task-2", "task-1"))
    }

    @Test
    fun `a notification without the card mark does not match`() {
        assertFalse(TaskReminderCard.isCardOfTask(false, "task-1", "task-1"))
    }

    @Test
    fun `a card without a task id does not match`() {
        assertFalse(TaskReminderCard.isCardOfTask(true, null, "task-1"))
    }

    @Test
    fun `a blank task id never matches, even a card stored with a blank id`() {
        assertFalse(TaskReminderCard.isCardOfTask(true, "", ""))
        assertFalse(TaskReminderCard.isCardOfTask(true, " ", " "))
        assertFalse(TaskReminderCard.isCardOfTask(true, null, ""))
    }

    // --- T2: both Done paths cancel the card and keep the existing writes ---

    @Test
    fun `the Done button of the Focus screen cancels the card after saving the completion`() {
        val src = source("FocusModeActivity.kt")
        val start = src.indexOf("private fun markTaskDone()")
        assertTrue("markTaskDone not found", start >= 0)
        val body = src.substring(start, src.indexOf("// --- Restart Options ---", start))
        val save = body.indexOf(".putString(\"focus_completed_task_id\", taskId)")
        val cancel = body.indexOf("TaskReminderCard.cancelForTask(this, taskId)")
        assertTrue("the existing save is gone", save >= 0)
        assertTrue("the card cancel is missing", cancel >= 0)
        assertTrue("the save must stay first", save < cancel)
    }

    @Test
    fun `the service Done action cancels the card after saving the completion and before stopping`() {
        val src = source("FocusModeService.kt")
        val start = src.indexOf("ACTION_TASK_DONE ->")
        assertTrue("ACTION_TASK_DONE branch not found", start >= 0)
        val body = src.substring(start, src.indexOf("START_NOT_STICKY", start))
        val save = body.indexOf(".putString(\"focus_completed_task_id\", taskId)")
        val cancel = body.indexOf("TaskReminderCard.cancelForTask(this, taskId)")
        val stop = body.indexOf("stopFocusMode()")
        assertTrue("the existing save is gone", save >= 0)
        assertTrue("the card cancel is missing", cancel >= 0)
        assertTrue("the save must come first", save < cancel)
        assertTrue("stopFocusMode must still run after", cancel < stop)
    }

    // --- T3: cancelForTask is limited to this app's marked cards and uses the card's own cancel ---

    @Test
    fun `cancelForTask checks the package and cancels through the receiver`() {
        val src = source("TaskReminderCard.kt")
        val start = src.indexOf("fun cancelForTask(context: Context, taskId: String)")
        assertTrue("cancelForTask not found", start >= 0)
        val body = src.substring(start, src.indexOf("fun layoutId(", start))
        assertTrue(body.contains("sbn.packageName != context.packageName"))
        assertTrue(body.contains("isCardOfTask("))
        assertTrue(body.contains("TaskReminderReceiver.cancel(context, sbn.id)"))
        assertTrue("must be guarded", body.contains("try {") && body.contains("catch (e: Exception)"))
    }
}
