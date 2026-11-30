package com.bionz.looklab

import android.content.ContentProvider
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import java.io.File
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * The gallery never replaces a file: a second "DSC00001.JPG" in the same folder
 * is saved as "DSC00001 (1).JPG" (MediaStore, Android 10 and later). The sync
 * must say where the copy really is: that location is recorded, and it is the
 * one deleted when the camera refuses the copy's ack.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class MediaStoreSavedNameTest {

    /** MediaStore as far as the sync uses it, with its rename of a taken name. */
    class FakeMedia : ContentProvider() {
        class Row(val id: Long, val name: String, val relPath: String, val file: File)

        val rows = LinkedHashMap<Long, Row>()
        private var nextId = 1L

        fun names() = rows.values.map { it.name }

        fun textOf(name: String) = rows.values.single { it.name == name }.file.readText()

        override fun onCreate() = true

        override fun insert(uri: Uri, values: ContentValues?): Uri {
            val asked = values!!.getAsString(MediaStore.MediaColumns.DISPLAY_NAME)
            val relPath = values.getAsString(MediaStore.MediaColumns.RELATIVE_PATH)
            var name = asked
            var n = 0
            while (rows.values.any { it.relPath == relPath && it.name == name }) {
                n++
                val dot = asked.lastIndexOf('.')
                name = "${asked.substring(0, dot)} ($n)${asked.substring(dot)}"
            }
            val id = nextId++
            rows[id] = Row(id, name, relPath, File.createTempFile("media", null, context!!.cacheDir))
            return ContentUris.withAppendedId(uri, id)
        }

        override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor =
            ParcelFileDescriptor.open(
                rows.getValue(ContentUris.parseId(uri)).file,
                ParcelFileDescriptor.parseMode(mode)
            )

        override fun update(uri: Uri, values: ContentValues?, selection: String?, args: Array<String>?) = 1

        override fun query(
            uri: Uri,
            projection: Array<String>?,
            selection: String?,
            args: Array<String>?,
            sortOrder: String?
        ): Cursor {
            val columns = projection ?: arrayOf(MediaStore.MediaColumns.DISPLAY_NAME)
            val cursor = MatrixCursor(columns)
            rows[ContentUris.parseId(uri)]?.let { row ->
                cursor.addRow(
                    columns.map {
                        when (it) {
                            MediaStore.MediaColumns.DISPLAY_NAME -> row.name
                            // MediaStore keeps the path with its last slash.
                            MediaStore.MediaColumns.RELATIVE_PATH -> row.relPath + "/"
                            else -> null
                        }
                    }
                )
            }
            return cursor
        }

        /** By id, or as the sync deletes: "RELATIVE_PATH = ? AND DISPLAY_NAME = ?". */
        override fun delete(uri: Uri, selection: String?, args: Array<String>?): Int {
            val doomed = if (args == null) {
                listOfNotNull(rows[ContentUris.parseId(uri)])
            } else {
                rows.values.filter { it.relPath + "/" == args[0] && it.name == args[1] }
            }
            doomed.forEach { rows.remove(it.id) }
            return doomed.size
        }

        override fun getType(uri: Uri): String? = null
    }

    private lateinit var context: Context
    private lateinit var media: FakeMedia
    private lateinit var dir: File

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
        media = Robolectric.setupContentProvider(FakeMedia::class.java, MediaStore.AUTHORITY)
        dir = File(context.cacheDir, "photos").apply { mkdirs() }
    }

    @After
    fun tearDown() {
        dir.deleteRecursively()
    }

    private fun photo(text: String) = File(dir, "verified.jpg").apply { writeText(text) }

    @Test
    fun aSecondPhotoOfTheSameNameIsReportedUnderTheNameItGot() {
        val first = CameraHttpClient.publishToMediaStore(context, photo("first"), "DSC00001.JPG")
        val second = CameraHttpClient.publishToMediaStore(context, photo("second"), "DSC00001.JPG")

        assertEquals("DCIM/BionzLookLab/DSC00001.JPG", first)
        assertEquals("DCIM/BionzLookLab/DSC00001 (1).JPG", second)
        assertEquals("first", media.textOf("DSC00001.JPG"))
        assertEquals("second", media.textOf("DSC00001 (1).JPG"))
    }

    /** The loss itself: the older photo was deleted in place of the refused copy. */
    @Test
    fun aRefusedCopyIsRemovedWithoutTouchingTheOlderPhotoOfThatName() {
        CameraHttpClient.publishToMediaStore(context, photo("the older photo"), "DSC00001.JPG")
        val refused = CameraHttpClient.publishToMediaStore(context, photo("a bad copy"), "DSC00001.JPG")

        CameraHttpClient.deleteFromMediaStore(context, refused)

        assertEquals(listOf("DSC00001.JPG"), media.names())
        assertEquals("the older photo", media.textOf("DSC00001.JPG"))
    }
}
