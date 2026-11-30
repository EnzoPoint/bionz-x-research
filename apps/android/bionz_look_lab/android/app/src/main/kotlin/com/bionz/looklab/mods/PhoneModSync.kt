package com.bionz.looklab.mods

import java.io.File

/**
 * The phone's [PhoneBundle]: what the Mac Mod Manager's own plan and install
 * (MacPlan, MacSync) get on the phone.
 *
 * - [catalog]: build_catalog()'s shape: the catalog mods pinned in
 *   assets/mods/phone_mods.json (available only when their file is in the APK
 *   and matches its pin), then the custom .mod files, as the Mac lists them.
 * - [modBytes]: the file of one plan entry, read again at install time
 *   (pinned catalog file, or the custom file parsed again); MacSync then
 *   checks its SHA-256 against the plan before any upload, as
 *   execute_install() does.
 * - [build] / [mlv2Status]: Mod Loader v2 from the APK ([Mlv2Release]).
 *
 * The selection is the owner's, from the catalog screen: CameraScanner.plan()
 * and install() take it ([selectionOf]).
 */
class PhoneModSync(
    val catalog: PhoneModCatalog,
    val store: CustomModStore,
    /** The catalog mod files packaged in the APK ([PhoneModCatalog.assetDir]). */
    private val files: ArtifactSource,
    private val loader: Mlv2Release,
    private val receipts: File?,
) : PhoneBundle {

    /** Catalog mods published for this build whose file this APK lacks or that differs. */
    fun missingFiles(): Map<String, String> = catalog.fileProblems(files)

    override fun catalog(): Map<String, Any?> = catalog.plannerCatalog(store.list(), missingFiles())

    override fun mlv2Status(): Map<String, Any?> = loader.status()

    override fun build(): Mlv2BuildFiles? = loader.build()

    override fun receiptsDir(): File? = receipts

    /** phone_mods.json's camera: "ILCE-6400", firmware "2.00". */
    override fun expectedIdentity(): Pair<String, String> = catalog.model to catalog.firmware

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
