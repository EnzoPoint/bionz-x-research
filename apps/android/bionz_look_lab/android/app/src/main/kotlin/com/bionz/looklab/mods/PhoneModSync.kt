package com.bionz.looklab.mods

import java.io.File

/**
 * One camera target and build as a [PhoneBundle]: what the Mac Mod
 * Manager's own plan and install (MacPlan, MacSync) get on the phone.
 *
 * - [catalog]: build_catalog()'s shape: the catalog mods pinned in
 *   assets/mods/phone_mods.json for this target and build (available only
 *   when their file is in the APK and matches its pin), then the custom
 *   .mod files, as the Mac lists them.
 * - [modBytes]: the file of one plan entry, read again at install time
 *   (pinned catalog file, or the custom file parsed again); MacSync then
 *   checks its SHA-256 against the plan before any upload, as
 *   execute_install() does.
 * - [build] / [mlv2Status]: Mod Loader v2 from the APK ([Mlv2Release]), or
 *   none when no release exists for this target (the ILCE-6400A).
 *
 * The selection is the owner's, from the catalog screen: CameraScanner.plan()
 * and install() take it ([selectionOf]).
 */
class PhoneModSync(
    val catalog: PhoneModCatalog,
    val store: CustomModStore,
    /** The catalog mod files packaged in the APK ([PhoneModCatalog.assetDir]). */
    private val files: ArtifactSource,
    private val loader: Mlv2Release?,
    private val receipts: File?,
) : PhoneBundle {

    /** Catalog mods published for this target and build whose file this APK lacks or that differs. */
    fun missingFiles(): Map<String, String> = catalog.fileProblems(files)

    override fun catalog(): Map<String, Any?> = catalog.plannerCatalog(store.list(), missingFiles())

    /** validate_mlv2_build() of the APK's build, or resolve_mlv2_build()'s answer when this target has none. */
    override fun mlv2Status(): Map<String, Any?> = loader?.status() ?: linkedMapOf(
        "available" to false,
        "target_id" to catalog.catalogTargetId,
        "error" to (catalog.loaderReason ?: "No Mod Loader v2 build for ${catalog.model} in this app."),
    )

    override fun build(): Mlv2BuildFiles? = loader?.build()

    override fun receiptsDir(): File? = receipts

    /** The camera this catalog is for: "ILCE-6400", firmware "2.00". */
    override fun expectedIdentity(): Pair<String, String> = catalog.model to catalog.firmware

    /** This catalog, for its own camera only (the firmware when it was read). */
    override fun forCamera(model: String, firmware: String, build: String?): PhoneBundle? =
        takeIf { model.trim().equals(catalog.model, ignoreCase = true) && (firmware.isBlank() || firmware.trim() == catalog.firmware) }

    override fun buildProbe(): CameraBuild.Probe? = catalog.probe

    override fun targetId(): String = catalog.catalogTargetId

    override fun modBytes(item: Map<String, Any?>): ByteArray {
        val id = item["id"].toString()
        if (id.startsWith(CustomModStore.ID_PREFIX)) {
            val name = id.removePrefix(CustomModStore.ID_PREFIX)
            return store.read(name)?.second
                ?: throw MacFailure("FileNotFoundError", "$name is no longer in the app's storage, or no longer a valid .mod. Import it again.")
        }
        val pin = catalog.byId(id)?.artifact ?: throw MacFailure("FileNotFoundError", "No file for $id in this build")
        val verified = VerifiedArtifacts.load(files, listOf(pin))
            ?: throw MacFailure("FileNotFoundError", VerifiedArtifacts.problems(files, listOf(pin)).joinToString("; "))
        return verified[pin]
    }

    companion object {
        /** plan_install()'s selection for these ids, all ON, no PMCA tweak. */
        fun selectionOf(ids: List<String>): Map<String, Any?> = linkedMapOf(
            "runtime_mods" to ids.associateWithTo(linkedMapOf<String, Any?>()) { true },
            "pmca_tweaks" to linkedMapOf<String, Any?>(),
        )
    }
}

/**
 * Every target of phone_mods.json as one [PhoneBundle]: [forCamera] gives
 * the target of the camera that was read, with the files of its build (read
 * with [CameraBuild]), as the Mac's plan accepts a camera only for its own
 * target. Its own methods answer for the first target (the Mod Manager's
 * default, ILCE-6400) with no build read, as the Mac's detect_camera()
 * starts from its target.
 */
class PhoneModBundles(
    val library: PhoneModLibrary,
    val store: CustomModStore,
    private val files: ArtifactSource,
    /** Mod Loader v2 per target id, for the targets with a published release. */
    private val loaders: Map<String, Mlv2Release>,
    private val receipts: File?,
) : PhoneBundle {

    /** The bundle of one target, for the camera's [build] (null: not read). */
    fun sync(target: PhoneModTarget, build: String? = null): PhoneModSync =
        PhoneModSync(target.catalog(build), store, files, loaders[target.targetId], receipts)

    private fun first(): PhoneModSync = sync(library.targets.first())

    /** Files this APK lacks or that differ, per target, build and mod. */
    fun missingFiles(): Map<String, Map<String, Map<String, String>>> = library.targets.associate { t ->
        t.targetId to t.builds.associateWith { b -> t.catalog(b).fileProblems(files) }
    }

    /** Why a target has no usable Mod Loader v2 ("ilce_6400a" -> its reason). */
    fun loaderProblems(): Map<String, String> = library.targets.mapNotNull { t ->
        (sync(t).mlv2Status().takeIf { it["available"] != true }?.get("error") as? String)?.let { t.targetId to it }
    }.toMap()

    override fun catalog(): Map<String, Any?> = first().catalog()
    override fun mlv2Status(): Map<String, Any?> = first().mlv2Status()
    override fun build(): Mlv2BuildFiles? = first().build()
    override fun modBytes(item: Map<String, Any?>): ByteArray = first().modBytes(item)
    override fun receiptsDir(): File? = receipts
    override fun expectedIdentity(): Pair<String, String> = first().expectedIdentity()

    override fun forCamera(model: String, firmware: String, build: String?): PhoneBundle? =
        library.forCamera(model, firmware)?.let { sync(it, build) }

    override fun cameras(): List<Pair<String, String>> = library.targets.map { it.model to it.firmware }
}
