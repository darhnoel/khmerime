package com.khmerime

import android.content.Intent
import com.khmerime.dashboard.DashboardActivity
import com.khmerime.dashboard.SavedWordsActivity
import com.khmerime.layout.AppLaunchPlan
import com.khmerime.layout.IdleToolAction
import com.khmerime.layout.appLaunchPlan
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element

class AppLaunchPlanTest {
    private val freshTask = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK

    @Test fun settings_clearsTheTaskSoNoSecondCopyStacks() {
        val plan = appLaunchPlan(IdleToolAction.OpenSettings) as AppLaunchPlan.Fresh
        assertEquals(DashboardActivity::class.java, plan.screen)
        assertEquals(freshTask, plan.flags)
    }

    @Test fun savedWords_opensOnItsParentStackSoBackReachesTheDashboard() {
        val plan = appLaunchPlan(IdleToolAction.OpenSavedWords) as AppLaunchPlan.WithParentStack
        assertEquals(SavedWordsActivity::class.java, plan.screen)
    }

    @Test fun appearance_opensNothing() =
        assertNull(appLaunchPlan(IdleToolAction.SetAppearance(com.khmerime.input.KeyboardAppearance.Dark)))

    // The parent stack comes from the manifest, so Saved words must declare the Dashboard as its parent.
    @Test fun manifest_savedWordsDeclaresTheDashboardAsParent() {
        val manifest = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(
            listOf(File("src/main/AndroidManifest.xml"), File("app/src/main/AndroidManifest.xml")).first { it.isFile },
        )
        val activities = manifest.getElementsByTagName("activity")
        val saved = (0 until activities.length).map { activities.item(it) as Element }
            .single { it.getAttribute("android:name") == ".dashboard.SavedWordsActivity" }
        assertEquals(".dashboard.DashboardActivity", saved.getAttribute("android:parentActivityName"))
        assertTrue(DashboardActivity::class.java.name.endsWith(".dashboard.DashboardActivity"))
    }
}
