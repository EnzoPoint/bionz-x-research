package com.bionz.looklab.mods

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.FlutterInjector
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/** The phone's mod catalogs, custom mods and planner, shared by both mod channels. */
object PhoneMods {
    @Volatile
    private var instance: PhoneModBundles? = null

    fun get(context: Context): PhoneModBundles =
        instance ?: synchronized(this) { instance ?: create(context.applicationContext).also { instance = it } }

    private fun create(ctx: Context): PhoneModBundles {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(PhoneModLibrary.ASSET)
        val library = PhoneModLibrary.parse(ctx.assets.open(key).use { it.readBytes().toString(Charsets.UTF_8) })
        fun assets(dir: String) = ArtifactSource { name ->
            try {
                ctx.assets.open("$dir/$name").use { it.readBytes() }
            } catch (_: IOException) {
                null
            }
        }
        return PhoneModBundles(
            library,
            CustomModStore(File(ctx.filesDir, CustomModStore.DIR_NAME)),
            assets(library.targets.first().assetDir),
            // Mod Loader v2 is published for the targets whose catalog names a release (ILCE-6400).
            library.targets.filter { it.loaderRelease == ReleaseBuild5.TAG }.associate { it.targetId to Mlv2Release(assets("mlv2")) },
            File(File(ctx.filesDir, DATA_DIR), "receipts"),
        )
    }

    /** The Mac's data_dir, under the app's files. */
    const val DATA_DIR = "mod-manager"
}

/**
 * Method channel com.bionz.looklab/mods_catalog: no USB, nothing sent to the
 * camera.
 *
 * - catalogState() -> Map: catalog files this build lacks ("missingFiles",
 *   target -> build -> id -> problem), why a target has no usable Mod Loader
 *   ("loaderProblems", target -> reason), the custom mods ("custom", the
 *   Mac's catalog entries).
 * - importCustomMod() -> Map: Android's file picker, then the Mac's "+ Add
 *   Custom .mod" checks; {"added": entry}, {"error": the Mac's text} or
 *   {"cancelled": true}, each with the new state.
 * - removeCustomMod({id}) -> Map: {"removed": bool} with the new state.
 *
 * The plan and the install are planMods() and installMods() on
 * com.bionz.looklab/mods (ModsChannel), on the last camera read.
 */
class ModsCatalogChannel(private val activity: Activity, messenger: BinaryMessenger) {

    private val channel = MethodChannel(messenger, CHANNEL)
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pendingPick: MethodChannel.Result? = null

    private val mods: PhoneModBundles get() = PhoneMods.get(activity)

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "catalogState" -> background(result) { state() }
                "importCustomMod" -> pick(result)
                "removeCustomMod" -> {
                    val id = call.argument<String>("id").orEmpty()
                    background(result) { state() + ("removed" to mods.store.remove(id)) }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun state(): Map<String, Any?> = mapOf(
        "missingFiles" to mods.missingFiles(),
        "loaderProblems" to mods.loaderProblems(),
        "custom" to mods.store.list().map { it.toMap() - "path" },
        // An import that finished while no Dart call was waiting (the activity was recreated
        // while the file picker was open): given once, with the next state.
        "lastImport" to takeLastImport(),
    )

    private fun pick(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.success(mapOf("cancelled" to true))
            return
        }
        // Android cannot filter on ".mod" (no MIME type): the name is checked after.
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            activity.startActivityForResult(intent, REQUEST_PICK_MOD)
            pendingPick = result
        } catch (_: ActivityNotFoundException) {
            result.success(mapOf("error" to ModsErrors.NO_PICKER, "error_code" to "no_picker"))
        }
    }

    /**
     * False when [requestCode] is not the mod picker's. When the activity was
     * recreated while the picker was open (rotation, folding, the system
     * reclaiming it), this is a new channel with no waiting Dart call: the
     * file is imported all the same, the outcome kept for the next
     * catalogState(), and Dart told with customModsChanged().
     */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_MOD) return false
        val result = pendingPick
        pendingPick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result?.success(mapOf("cancelled" to true))
            return true
        }
        if (result != null) {
            background(result) { importFrom(uri) }
            return true
        }
        executor.execute {
            val outcome = try {
                importFrom(uri)
            } catch (t: Throwable) {
                mapOf("error" to (t.message ?: t.javaClass.simpleName), "error_code" to ModsErrors.READ)
            }
            lastImport = outcome - "lastImport"
            main.post { channel.invokeMethod("customModsChanged", null) }
        }
        return true
    }

    private fun takeLastImport(): Map<String, Any?>? = synchronized(PhoneMods) {
        lastImport.also { lastImport = null }
    }

    private fun importFrom(uri: Uri): Map<String, Any?> {
        val resolver = activity.contentResolver
        val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        } ?: uri.lastPathSegment?.substringAfterLast('/') ?: ""
        val outcome = try {
            val input = resolver.openInputStream(uri) ?: throw IOException("Cannot open $name")
            val added = input.use { mods.store.import(name, it) }
            mapOf("added" to added.toMap() - "path")
        } catch (e: SmodError) {
            mapOf("error" to e.message, "error_code" to ModsErrors.importCode(e.message))
        } catch (e: IOException) {
            mapOf("error" to (e.message ?: "Could not read the file."), "error_code" to ModsErrors.READ)
        }
        return state() + outcome
    }

    private fun background(result: MethodChannel.Result, block: () -> Map<String, Any?>) {
        executor.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (t: Throwable) {
                main.post { result.error("MODS_CATALOG", t.message ?: t.javaClass.simpleName, null) }
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }

    companion object {
        const val CHANNEL = "com.bionz.looklab/mods_catalog"
        private const val REQUEST_PICK_MOD = 4341

        /** Survives the activity (and this channel) being recreated, within the process. */
        @Volatile
        private var lastImport: Map<String, Any?>? = null
    }
}
