package com.bionz.looklab.mods

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * MacPlan against CameraService.plan_install() run on the catalog-line
 * vectors (plan_vectors.json, tool/gen_mod_vectors.py): the phone catalog,
 * custom mods, exclusive groups, risky mods. MacParityTest has the other set.
 */
class ModPlannerTest {
    private val keys = listOf(
        "has_changes", "blocking_errors", "warnings", "requires_confirmation", "confirmation_items",
        "needs_debugger_bootstrap", "needs_runtime_sync", "mods_to_add", "mods_to_update", "mods_to_keep",
        "mods_to_remove", "camera_model", "camera_state",
    )

    @Suppress("UNCHECKED_CAST")
    @Test
    fun everyCaseMatchesTheMacsPlan() {
        val root = ModVectors.load("plan_vectors.json")
        val catalogs = root["catalogs"] as Map<String, Map<String, Any?>>
        val cases = root["cases"] as List<Map<String, Any?>>
        assertTrue(cases.size >= 25)
        for (case in cases) {
            val name = case["case"] as String
            val plan = MacPlan.plan(
                case["selection"] as Map<String, Any?>,
                catalogs.getValue(case["catalog"] as String),
                case["camera"] as Map<String, Any?>,
                case["mlv2_status"] as Map<String, Any?>,
            )
            val mac = case["mac_plan"] as Map<String, Any?>
            for (k in keys) assertEquals("$name: $k", ParityFixtures.canon(mac[k]), ParityFixtures.canon(plan[k]))
        }
    }
}
