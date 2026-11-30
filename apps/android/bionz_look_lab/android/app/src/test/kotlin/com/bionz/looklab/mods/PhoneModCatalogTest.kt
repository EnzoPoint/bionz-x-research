package com.bionz.looklab.mods

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** assets/mods/phone_mods.json, its pins, and the catalog the planner gets from it. */
class PhoneModCatalogTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val catalog = PhoneModCatalog.parse(ModVectors.phoneManifest())

    @Test
    fun theManifestPinsTheFilesPublishedForBuild8257() {
        assertEquals("ilce_6400_8257", catalog.targetId)
        assertEquals("ilce_6400", catalog.catalogTargetId)
        assertEquals("ILCE-6400" to "8.2.5.7", catalog.model to catalog.build)
        assertEquals(ReleaseBuild5.TAG, catalog.loaderRelease)
        assertEquals(
            listOf("menu_touch_full", "arrivederci", "rear_lcd_60fps", "mods_tab_look", "open_gate_sensor", "open_gate_32"),
            catalog.mods.map { it.id },
        )
        assertEquals(setOf("menu_touch_full", "arrivederci", "open_gate_sensor", "open_gate_32"), catalog.mods.filter { it.available }.map { it.id }.toSet())
        // The touch mod is the engine's own pin.
        assertEquals(ReleaseBuild5.TOUCH_MOD, catalog.byId("menu_touch_full")!!.artifact)
        for (m in catalog.mods.filter { !it.available }) {
            assertNull(m.artifact)
            assertTrue(m.id, m.reason!!.contains("published"))
        }
    }

    @Test
    fun aFileThatDiffersFromItsPinIsRefused() {
        val good = ByteArray(300) { (it * 3).toByte() }
        val text = """{"target_id":"t","mods":[
            {"id":"a","filename":"A.mod","title":"A","available":true,"size":300,"sha256":"${VerifiedArtifacts.sha256(good)}"},
            {"id":"b","filename":"B.mod","title":"B","available":true,"size":300,"sha256":"${VerifiedArtifacts.sha256(good)}"},
            {"id":"c","filename":"C.mod","title":"C","available":true,"size":300,"sha256":"${VerifiedArtifacts.sha256(good)}"},
            {"id":"d","filename":"D.mod","title":"D","available":false,"reason":"none yet"}]}"""
        val small = PhoneModCatalog.parse(text)
        val changed = good.copyOf().also { it[7] = (it[7] + 1).toByte() }
        val files = mapOf("A.mod" to good, "B.mod" to changed, "C.mod" to good.copyOf(299))
        val problems = small.fileProblems { files[it] }
        assertEquals(setOf("b", "c"), problems.keys)
        assertTrue(problems["b"]!!.contains("SHA-256 differs"))
        assertTrue(problems["c"]!!.contains("299 bytes, expected 300"))
        assertEquals("A.mod: not in this build", small.fileProblems { null }["a"])
        @Suppress("UNCHECKED_CAST")
        val planned = small.plannerCatalog(emptyList(), problems)["runtime_mods"] as List<Map<String, Any?>>
        assertEquals(listOf(true, false, false, false), planned.map { it["available"] })
        assertEquals(problems["b"], planned[1]["unavailable_reason"])
        assertEquals("none yet", planned[3]["unavailable_reason"])
    }

    @Test
    fun thePlannerCatalogIsTheOneTheMacVectorsUse() {
        @Suppress("UNCHECKED_CAST")
        val vectors = ModVectors.load("plan_vectors.json")["catalogs"] as Map<String, Any?>
        assertEquals(vectors["phone"], catalog.plannerCatalog(emptyList()))
        val store = CustomModStore(tmp.newFolder())
        store.import("WiFiSyncTest.mod", ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2")))
        store.import("LegacyV1.mod", ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v1")))
        assertEquals(vectors["phone_with_custom"], catalog.plannerCatalog(store.list().sortedBy { it.filename != "WiFiSyncTest.mod" }))
        assertNotNull(catalog.byId("open_gate_32")!!.exclusiveGroup)
    }
}
