package com.bionz.looklab.mods

/**
 * From the mods the owner switched on to the install engine's
 * [ModSyncRequest], the way the Mac goes from its toggles to
 * plan_install() then execute_install():
 *
 * - [plan]: the preview shown before the confirm dialog, from the last
 *   read-only scan (staged files and their SHA-256).
 * - [request]: what the install session runs. Every selected file is read and
 *   checked first (pin, or SMOD parse for a custom mod), before any USB
 *   command, as execute_install() re-hashes each file before upload. In the
 *   session, the plan is made again from the staged copies read there; it
 *   must not push or remove anything the confirmed preview did not list.
 */
class PhoneModSync(
    val catalog: PhoneModCatalog,
    val store: CustomModStore,
    /** The catalog mod files packaged in the APK ([PhoneModCatalog.assetDir]). */
    private val files: ArtifactSource,
    /** Mod Loader v2 release files that are missing or differ; empty when all match. */
    private val loaderProblems: () -> List<String>,
) {
    /** Catalog mods published for this build whose file this APK lacks or that differs. */
    fun missingFiles(): Map<String, String> = catalog.fileProblems(files)

    fun plannerCatalog(): Map<String, Any?> = catalog.plannerCatalog(store.list(), missingFiles())

    /** validate_mlv2_build()'s status, from the APK's pinned release files. */
    fun mlv2Status(): Map<String, Any?> {
        val problems = loaderProblems()
        return if (problems.isEmpty()) {
            mapOf("available" to true, "target_id" to catalog.catalogTargetId, "error" to null)
        } else {
            mapOf("available" to false, "target_id" to null, "error" to "Mod Loader v2 release files: ${problems.joinToString("; ")}")
        }
    }

    /**
     * plan_install() for [ids] (in display order) on [camera] (the Mac's
     * detect_camera() keys), plus "phone_blockers": what the phone cannot do
     * that the Mac would (the one-time debugger setup).
     */
    fun plan(ids: List<String>, camera: Map<String, Any?>): Map<String, Any?> {
        val plan = ModPlanner.plan(selection(ids), plannerCatalog(), camera, mlv2Status())
        val phone = buildList {
            if (plan["needs_debugger_bootstrap"] == true) add(NEEDS_COMPUTER)
        }
        return plan + ("phone_blockers" to phone)
    }

    /**
     * The install session's request. [confirmedPush] and [confirmedRemove]
     * are the file names the confirmed preview listed; [acknowledged] is the
     * explicit confirmation execute_install() requires for risky mods.
     */
    fun request(
        ids: List<String>,
        confirmedPush: Set<String>,
        confirmedRemove: Set<String>,
        acknowledged: Boolean,
    ): ModSyncRequest {
        val planCatalog = plannerCatalog()
        @Suppress("UNCHECKED_CAST")
        val entries = (planCatalog["runtime_mods"] as List<Map<String, Any?>>).associateBy { it["id"] as String }
        // Every selected file before any USB command, with the plan's own refusal texts.
        val uploads = linkedMapOf<String, ModUpload>()
        for (id in ids) {
            if (id.startsWith(CustomModStore.ID_PREFIX)) {
                uploads[id] = upload(id)
                continue
            }
            val entry = entries[id] ?: throw InstallRefused("Unknown mod ID selected: $id")
            if (entry["available"] != true) {
                throw InstallRefused((entry["unavailable_reason"] ?: "${entry["title"]} is unavailable").toString())
            }
            uploads[id] = upload(id)
        }
        val probe = entries.values.mapNotNull { runCatching { ModFileName(it["filename"] as String) }.getOrNull() }
        val mlv2 = mlv2Status()
        return ModSyncRequest(probe) { staged ->
            val camera = linkedMapOf(
                "connected" to true,
                "state" to "debugger_ready",
                "model_name" to catalog.model,
                "firmware_version" to catalog.firmware,
                "debugger_active" to true,
                // The phone does not read the hook bytes (no MEM): never "v2".
                "mlv2_hook_state" to "unknown",
                "staged_mods" to staged.map { (name, sha) ->
                    mapOf("filename" to name, "remote_path" to "/tmp_bt/mods/$name", "sha256" to sha)
                },
            )
            val plan = ModPlanner.plan(selection(ids), planCatalog, camera, mlv2)
            @Suppress("UNCHECKED_CAST")
            fun list(key: String) = plan[key] as List<Map<String, Any?>>
            val blocking = plan["blocking_errors"] as List<*>
            // execute_install(): RuntimeError("; ".join(blocking_errors)).
            if (blocking.isNotEmpty()) throw InstallRefused(blocking.joinToString("; "))
            if (plan["requires_confirmation"] == true && !acknowledged) {
                throw InstallRefused("Explicit user confirmation is required before permanent writes or risky mods.")
            }
            val push = (list("mods_to_add") + list("mods_to_update")).map { it["filename"] as String }
            val remove = list("mods_to_remove").map { it["filename"] as String }
            val surprise = push.filter { it !in confirmedPush } + remove.filter { it !in confirmedRemove }
            if (surprise.isNotEmpty()) {
                throw InstallRefused(
                    "The camera changed since it was read (${surprise.joinToString()}). Nothing was changed in /tmp_bt/mods: read the camera again.",
                )
            }
            ModSyncPlan(
                add = list("mods_to_add").map { uploads.getValue(it["id"] as String) },
                update = list("mods_to_update").map { uploads.getValue(it["id"] as String) },
                remove = remove.map(::ModFileName),
                keep = list("mods_to_keep").map { it["filename"] as String },
            )
        }
    }

    /** One selected file, checked now: its pin, or the SMOD checks of a custom mod. */
    private fun upload(id: String): ModUpload {
        if (id.startsWith(CustomModStore.ID_PREFIX)) {
            val name = id.removePrefix(CustomModStore.ID_PREFIX)
            val (mod, bytes) = store.read(name)
                ?: throw InstallRefused("$name is no longer in the app's storage, or no longer a valid .mod. Import it again.")
            return ModUpload(ModFileName(mod.filename), bytes)
        }
        val mod = catalog.byId(id) ?: throw InstallRefused("Unknown mod ID selected: $id")
        val pin = mod.artifact ?: throw InstallRefused(mod.reason ?: "${mod.title} is unavailable")
        val verified = VerifiedArtifacts.load(files, listOf(pin))
            ?: throw InstallRefused("Mod files: " + VerifiedArtifacts.problems(files, listOf(pin)).joinToString("; "))
        val bytes = verified[pin]
        val info = try {
            Smod.parse(bytes, pin.name)
        } catch (e: SmodError) {
            throw InstallRefused("${pin.name}: ${e.message}")
        }
        if (info.version != 2) throw InstallRefused("${pin.name}: SMOD v${info.version}, the phone installs SMOD v2 catalog mods only")
        return ModUpload(ModFileName(pin.name), bytes)
    }

    private fun selection(ids: List<String>): Map<String, Any?> =
        mapOf("runtime_mods" to ids.associateWithTo(linkedMapOf()) { true })

    companion object {
        const val NEEDS_COMPUTER =
            "The one-time USB debugger setup is done from a computer: Mod Manager, Guided Setup."
    }
}
