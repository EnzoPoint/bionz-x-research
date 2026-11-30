package com.bionz.looklab.mods

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.File

/** Custom mods in the app's storage: import, list, read, remove, as the Mac's catalog.py does. */
class CustomModStoreTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val good = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2"))
    private val v1 = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v1"))

    @Test
    fun listedByLowerCaseNameSkippingInvalidAndBuiltInFiles() {
        val dir = tmp.newFolder()
        val store = CustomModStore(dir)
        store.import("zeta.mod", good)
        store.import("Alpha.mod", v1)
        store.import("beta.mod", good)
        File(dir, "Broken.mod").writeBytes(good.copyOf(100))
        File(dir, "MenuTouchFull.mod").writeBytes(good)
        File(dir, "notes.txt").writeText("x")
        File(dir, ".beta.mod.tmp").writeBytes(good)
        assertEquals(listOf("Alpha.mod", "beta.mod", "zeta.mod"), store.list().map { it.filename })
        assertEquals(listOf("custom:Alpha.mod", "custom:beta.mod", "custom:zeta.mod"), store.list().map { it.id })
        assertEquals(1, store.list().first().info.version)
    }

    @Test
    fun reimportReplacesAndReadParsesAgain() {
        val dir = tmp.newFolder()
        val store = CustomModStore(dir)
        store.import("WiFiSync.mod", good)
        store.import("WiFiSync.mod", v1)
        val (mod, bytes) = store.read("WiFiSync.mod")!!
        assertArrayEquals(v1, bytes)
        assertEquals(1, mod.info.version)
        assertFalse("no temporary file left", File(dir, ".WiFiSync.mod.tmp").exists())
        File(dir, "WiFiSync.mod").writeBytes(v1.copyOf(v1.size - 1))
        assertNull("a file changed on disk is not read for an install", store.read("WiFiSync.mod"))
        assertNull(store.read("Gone.mod"))
    }

    @Test
    fun removeOnlyCustomIds() {
        val store = CustomModStore(tmp.newFolder())
        store.import("WiFiSync.mod", good)
        val e = runCatching { store.remove("menu_touch_full") }.exceptionOrNull()
        assertTrue(e is IllegalArgumentException)
        assertEquals("Only custom mods can be removed", e!!.message)
        assertTrue(store.remove("custom:WiFiSync.mod"))
        assertFalse(store.remove("custom:WiFiSync.mod"))
        assertTrue(store.list().isEmpty())
        assertTrue(runCatching { store.remove("custom:../x.mod") }.exceptionOrNull() is SmodError)
    }

    @Test
    fun thePickerChecksTheExtensionAndReadsAtMostOneMebibytePlusOne() {
        val store = CustomModStore(tmp.newFolder())
        val e = runCatching { store.import("WiFiSync.bin", ByteArrayInputStream(good)) }.exceptionOrNull()
        assertEquals("Ignored WiFiSync.bin: only .mod binaries are supported.", e?.message)
        // ".MOD" passes the drop-zone check, then the name rule refuses it (as on the Mac).
        val upper = runCatching { store.import("WiFiSync.MOD", ByteArrayInputStream(good)) }.exceptionOrNull()
        assertEquals("Mod filename 'WiFiSync.MOD' must be ASCII alphanumeric/._- and end with .mod", upper?.message)
        val huge = object : java.io.InputStream() {
            var read = 0L
            override fun read(): Int = if (read++ < 50L * 1024 * 1024) 0 else -1
        }
        val big = runCatching { store.import("Huge.mod", huge) }.exceptionOrNull()
        assertEquals("SMOD file exceeds 1 MiB loader bound", big?.message)
        assertTrue("stopped reading early", huge.read <= Smod.MAX_TOTAL_BYTES + 1 + 64 * 1024)
        assertEquals("WiFiSync.mod", store.import("WiFiSync.mod", ByteArrayInputStream(good)).filename)
    }

    /**
     * Arrivederci is computer only (it can leave its colour matrix in Backup.bin):
     * a copy under another file name is refused as a custom mod too.
     */
    @Test
    fun arrivederciUnderAnotherNameIsRefused() {
        val dir = tmp.newFolder()
        val store = CustomModStore(dir)
        // The SMOD header's own name (bytes 12..43) is outside the code checksum.
        val renamed = good.copyOf().also {
            it.fill(0, 12, 44)
            "Arrivederci".toByteArray().copyInto(it, 12)
        }
        assertEquals("Arrivederci", Smod.parse(renamed).name)
        val e = runCatching { store.import("MyLook.mod", renamed) }.exceptionOrNull()
        assertTrue("$e", e is SmodError)
        assertTrue(e!!.message, e.message!!.contains("computer only"))
        assertTrue("nothing saved", dir.listFiles()!!.isEmpty())
        // A copy already in the app's storage is neither listed nor read for an install.
        File(dir, "MyLook.mod").writeBytes(renamed)
        assertTrue(store.list().isEmpty())
        assertNull(store.read("MyLook.mod"))
        // By content too: the release's Arrivederci v5, whatever its header says.
        val v5 = "46c41981e7b37231a6cadb0d033f514c5b05a17ecb38c85f68d909d64a0b64b7"
        assertNotNull(CustomModStore.computerOnlyReason("Some Look", v5))
        assertNotNull(CustomModStore.computerOnlyReason("ARRIVEDERCI v5 (hot)", "00"))
        assertNull(CustomModStore.computerOnlyReason("Menu Touch Full", VerifiedArtifacts.sha256(good)))
    }
}
