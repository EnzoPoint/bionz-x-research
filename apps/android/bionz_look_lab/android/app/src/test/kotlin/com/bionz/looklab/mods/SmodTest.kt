package com.bionz.looklab.mods

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * The phone's "+ Add Custom .mod" against the Mac's: every file of
 * smod_vectors.json goes through CustomModStore.import() and must get the
 * verdict import_custom_mod_bytes() gave (same SmodInfo, or the same text).
 */
class SmodTest {
    @get:Rule
    val tmp = TemporaryFolder()

    @Test
    fun everyVectorGetsTheMacsVerdict() {
        val cases = ModVectors.cases("smod_vectors.json")
        assertTrue(cases.size >= 50)
        for (case in cases) {
            val name = case["case"] as String
            val filename = case["filename"] as String
            val data = ModVectors.bytes(case)
            assertEquals(name, case["size"], data.size.toLong())

            @Suppress("UNCHECKED_CAST")
            val mac = case["mac"] as Map<String, Any?>
            val store = CustomModStore(tmp.newFolder())
            val outcome = runCatching { store.import(filename, data) }
            if (name == "name_trailing_newline") {
                // The one deliberate difference (see Smod): the Mac accepts it.
                assertEquals(name, true, mac["ok"])
                assertEquals(name, "Mod filename 'Trail.mod\\n' must be ASCII alphanumeric/._- and end with .mod", outcome.exceptionOrNull()?.message)
                continue
            }
            if (mac["ok"] == true) {
                val mod = outcome.getOrElse { fail("$name: refused with ${it.message}, the Mac accepts it"); return }
                assertEquals(name, mac["info"], mod.info.toMap())
                @Suppress("UNCHECKED_CAST")
                val entry = mac["entry"] as Map<String, Any?>
                val ours = mod.toMap()
                for ((k, v) in entry) assertEquals("$name $k", v, ours[k])
                assertEquals(name, listOf(filename), store.list().map { it.filename })
            } else {
                val e = outcome.exceptionOrNull()
                assertTrue("$name: accepted, the Mac says ${mac["error"]}", e is SmodError)
                assertEquals(name, mac["error"], e!!.message)
                assertTrue("$name: nothing saved", store.list().isEmpty())
            }
        }
    }

    @Test
    fun builtInNamesAreCatalogPys() {
        @Suppress("UNCHECKED_CAST")
        val mac = ModVectors.load("smod_vectors.json")["builtin_filenames"] as List<String>
        assertEquals(mac.toSet(), CustomModStore.BUILTIN_MOD_FILENAMES)
    }

    @Test
    fun theWrongTargetCasesAreHonest() {
        // SMOD has no target field: a mod built for another body under a free
        // name is accepted (the camera's loader checks the hook bytes and fails
        // closed); under a built-in name it is refused, any target.
        val free = ModVectors.case("smod_vectors.json", "other_target_free_name")
        val store = CustomModStore(tmp.newFolder())
        val mod = store.import(free["filename"] as String, ModVectors.bytes(free))
        assertEquals("Custom .mod · Verify target firmware before enabling", mod.toMap()["target_note"])
        val reserved = ModVectors.case("smod_vectors.json", "other_target_reserved_name")
        val e = runCatching { store.import(reserved["filename"] as String, ModVectors.bytes(reserved)) }.exceptionOrNull()
        assertEquals("Filename 'MenuTouchFull.mod' is reserved by a built-in mod", e?.message)
    }

    @Test
    fun fnvAndReprMatchPython() {
        assertEquals(0x811C9DC5L, Smod.fnv1a32(ByteArray(0)))
        assertEquals(0xE40C292CL, Smod.fnv1a32("a".toByteArray()))
        assertEquals("'abc'", Smod.pyRepr("abc"))
        assertEquals("\"it's\"", Smod.pyRepr("it's"))
        assertEquals("'a\\'b\"c'", Smod.pyRepr("a'b\"c"))
        assertEquals("'tab\\there\\x00'", Smod.pyRepr("tab\there\u0000"))
        assertEquals("'Café'", Smod.pyRepr("Café"))
    }
}
