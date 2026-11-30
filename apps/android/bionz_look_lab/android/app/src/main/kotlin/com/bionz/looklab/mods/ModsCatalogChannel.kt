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

/** The phone's mod catalog, custom mods and planner, shared by both mod channels. */
object PhoneMods {
    @Volatile
    private var instance: PhoneModSync? = null

    fun get(context: Context): PhoneModSync =
        instance ?: synchronized(this) { instance ?: create(context.applicationContext).also { instance = it } }

    private fun create(ctx: Context): PhoneModSync {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(PhoneModCatalog.ASSET)
        val catalog = PhoneModCatalog.parse(ctx.assets.open(key).use { it.readBytes().toString(Charsets.UTF_8) })
        fun assets(dir: String) = ArtifactSource { name ->
            try {
                ctx.assets.open("$dir/$name").use { it.readBytes() }
            } catch (_: IOException) {
                null
            }
        }
        val loader = assets("mlv2")
        return PhoneModSync(
            catalog,
            CustomModStore(File(ctx.filesDir, CustomModStore.DIR_NAME)),
            assets(catalog.assetDir),
        ) { VerifiedArtifacts.problems(loader, listOf(ReleaseBuild5.CORE, ReleaseBuild5.REQUEST, ReleaseBuild5.GUARD)) }
    }

    /** The custom mods' names, for the scan to look for in /tmp_bt/mods. */
    fun customNames(context: Context): List<String> =
        runCatching { get(context).store.list().map { it.filename } }.getOrDefault(emptyList())
}

/**
 * Method channel com.bionz.looklab/mods_catalog: no USB, nothing sent to the
 * camera.
 *
 * - catalogState() -> Map: catalog files this build lacks ("missingFiles",
 *   id -> problem), Mod Loader files that do not match ("loaderProblems"),
 *   the custom mods ("custom", the Mac's catalog entries).
 * - importCustomMod() -> Map: Android's file picker, then the Mac's "+ Add
 *   Custom .mod" checks; {"added": entry}, {"error": the Mac's text} or
 *   {"cancelled": true}, each with the new state.
 * - removeCustomMod({id}) -> Map: {"removed": bool} with the new state.
 * - planMods({mods, camera}) -> Map: plan_install() for these ids on this
 *   camera snapshot (detect_camera() keys), plus "phone_blockers".
 *
 * The install itself is installMods() on com.bionz.looklab/mods (ModsChannel).
 */
class ModsCatalogChannel(private val activity: Activity, messenger: BinaryMessenger) {

    private val channel = MethodChannel(messenger, CHANNEL)
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pendingPick: MethodChannel.Result? = null

    private val mods: PhoneModSync get() = PhoneMods.get(activity)

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "catalogState" -> background(result) { state() }
                "importCustomMod" -> pick(result)
                "removeCustomMod" -> {
                    val id = call.argument<String>("id").orEmpty()
                    background(result) { state() + ("removed" to mods.store.remove(id)) }
                }
                "planMods" -> {
                    val ids = call.argument<List<String>>("mods").orEmpty()
                    val camera = call.argument<Map<String, Any?>>("camera").orEmpty()
                    background(result) { mods.plan(ids, camera) }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun state(): Map<String, Any?> = mapOf(
        "missingFiles" to mods.missingFiles(),
        "loaderProblems" to mods.mlv2Status()["error"]?.let { listOf(it) }.orEmpty(),
        "custom" to mods.store.list().map { it.toMap() - "path" },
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
            result.success(mapOf("error" to "No file picker on this phone."))
        }
    }

    /** False when [requestCode] is not the mod picker's. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_MOD) return false
        val result = pendingPick ?: return true
        pendingPick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(mapOf("cancelled" to true))
            return true
        }
        background(result) { importFrom(uri) }
        return true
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
            mapOf("error" to e.message)
        } catch (e: IOException) {
            mapOf("error" to (e.message ?: "Could not read the file."))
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
    }
}
