package com.bionz.looklab.mods

/**
 * Port of the runtime-mod half of the Mac's CameraService.plan_install()
 * (src/a6400/mod_manager/camera_service.py): from the mods switched on, the
 * catalog, the camera snapshot and the Mod Loader v2 status, the fail-closed
 * plan of what to add, update, keep and remove in /tmp_bt/mods. Inputs and
 * output use the Mac's dict keys (Map/List/String/Boolean), so the tests
 * compare it with what the Python function answers for the same inputs
 * (src/test/resources/mods/plan_vectors.json). PMCA tweaks stay on the
 * computer: none are planned here.
 */
object ModPlanner {

    /** usb_debugger_compat.USB_DEBUGGER_TARGETS: model name -> target id. */
    private val DEBUGGER_TARGETS = linkedMapOf(
        "ILCE-6400" to "ilce_6400",
        "ILCE-7C" to "ilce_7c",
        "ILCE-6400A" to "ilce_6400a",
        "ZV-E10" to "zv_e10",
    )

    /** camera_service.TARGET_MLV2_LAYOUTS keys: the bodies Mod Loader v2 has a layout for. */
    private val MLV2_LAYOUT_TARGETS = setOf("ilce_6400", "ilce_6400a")

    @Suppress("UNCHECKED_CAST")
    fun plan(
        selection: Map<String, Any?>,
        catalog: Map<String, Any?>,
        camera: Map<String, Any?>,
        mlv2Status: Map<String, Any?>,
    ): Map<String, Any?> {
        val runtimeSel = linkedMapOf<String, Boolean>()
        (selection["runtime_mods"] as? Map<String, Any?>)?.forEach { (k, v) -> runtimeSel[k] = truthy(v) }

        val catalogMods = linkedMapOf<String, Map<String, Any?>>()
        for (m in catalog["runtime_mods"] as? List<Map<String, Any?>> ?: emptyList()) catalogMods[m["id"].toString()] = m

        val blocking = mutableListOf<String>()
        val warnings = mutableListOf<String>()
        val confirmation = mutableListOf<Map<String, Any?>>()

        val connected = truthy(camera["connected"])
        val state = camera["state"]
        when {
            !connected -> blocking += "No Sony camera detected in USB Mass Storage mode."
            state == "msc_blocked" -> blocking += strOr(camera["detail"], "Target model blocked from Senser install.")
            state == "msc_unsupported" -> blocking +=
                "${py(camera["model_name"])} is not yet qualified for automated installation. " +
                "Export a read-only Onboarding Bundle from Tools & Setup instead."
        }

        val enabled = mutableListOf<Map<String, Any?>>()
        val exclusiveSeen = linkedMapOf<String, String>()
        for ((modId, on) in runtimeSel) {
            if (!on) continue
            val mod = catalogMods[modId]
            if (mod == null) {
                blocking += "Unknown mod ID selected: $modId"
                continue
            }
            if (!truthy(mod["available"])) {
                blocking += strOr(mod["unavailable_reason"], "${py(mod["title"])} is unavailable")
                continue
            }
            val group = mod["exclusive_group"]
            if (truthy(group)) {
                val key = group.toString()
                val seen = exclusiveSeen[key]
                if (seen != null) {
                    blocking += "Mutually exclusive mods cannot both be ON: $seen and ${py(mod["title"])}"
                } else {
                    exclusiveSeen[key] = py(mod["title"])
                }
            }
            enabled += mod
            if (truthy(mod["warning"])) {
                warnings += "${py(mod["title"])}: ${py(mod["warning"])}"
                confirmation += linkedMapOf("kind" to "mod_warning", "title" to py(mod["title"]), "message" to py(mod["warning"]))
            }
        }

        val maxMods = (catalog["max_active_runtime_mods"] as? Number)?.toInt() ?: 12
        if (enabled.size > maxMods) blocking += "Too many runtime mods enabled (${enabled.size} > $maxMods)."

        val stagedByName = linkedMapOf<String, Map<String, Any?>>()
        for (item in camera["staged_mods"] as? List<Map<String, Any?>> ?: emptyList()) {
            stagedByName[item["filename"].toString().lowercase()] = item
        }
        val managed = catalogMods.values.map { it["filename"].toString().lowercase() }.toSet()

        val toAdd = mutableListOf<Map<String, Any?>>()
        val toUpdate = mutableListOf<Map<String, Any?>>()
        val toKeep = mutableListOf<Map<String, Any?>>()
        for (mod in enabled) {
            val fname = mod["filename"].toString()
            val sha = (mod["smod"] as? Map<String, Any?>)?.get("sha256")
            val existing = stagedByName[fname.lowercase()]
            val entry = linkedMapOf(
                "id" to mod["id"],
                "title" to mod["title"],
                "filename" to fname,
                "path" to mod["path"],
                "sha256" to sha,
            )
            when {
                existing == null -> toAdd += entry
                truthy(existing["sha256"]) && existing["sha256"] == sha -> toKeep += entry
                else -> toUpdate += entry
            }
        }

        val enabledLower = enabled.map { it["filename"].toString().lowercase() }.toSet()
        val toRemove = stagedByName.filter { (lower, _) -> lower !in enabledLower && lower in managed }
            .map { (_, item) -> linkedMapOf("filename" to item["filename"], "remote_path" to item["remote_path"]) }

        val wantsRuntimeOps = toAdd.isNotEmpty() || toUpdate.isNotEmpty() || toRemove.isNotEmpty() || enabled.isNotEmpty()
        val hookState = camera["mlv2_hook_state"]
        val loaderNotRunning = enabled.isNotEmpty() && hookState != "v2"
        val needsRuntimeSync = toAdd.isNotEmpty() || toUpdate.isNotEmpty() || toRemove.isNotEmpty() || loaderNotRunning
        val needsBootstrap = wantsRuntimeOps && connected && !truthy(camera["debugger_active"])

        if (connected && state != "msc_blocked" && state != "msc_unsupported" && (wantsRuntimeOps || needsRuntimeSync)) {
            val camTarget = DEBUGGER_TARGETS[camera["model_name"]?.toString().orEmpty().trim().uppercase()]
            val catTarget = strOr(catalog["target_id"], "ilce_6400")
            if (camTarget != null && camTarget != catTarget) {
                val modelName = DEBUGGER_TARGETS.entries.first { it.value == camTarget }.key
                blocking += if (camTarget in MLV2_LAYOUT_TARGETS) {
                    "Catalog target ${Smod.pyRepr(catTarget)} does not match connected camera $modelName " +
                        "(${Smod.pyRepr(camTarget)}). Switch target profile first."
                } else {
                    "Mod Loader v2 runtime mods are not qualified for $modelName " +
                        "(${Smod.pyRepr(camTarget)}); disable runtime mods to apply PMCA tweaks only."
                }
            }
        }

        if (needsBootstrap) {
            confirmation += linkedMapOf(
                "kind" to "debugger_bootstrap",
                "title" to "One-Time Native USB Debugger Setup (/setting)",
                "message" to "Verifies usb_extcmd.ko & libusbcmd.so via Senser, writes debugger binaries to " +
                    "/setting and /etc/ld.so.preload, then asks you to power-cycle the camera once.",
            )
        }

        if (needsRuntimeSync && !truthy(mlv2Status["available"])) {
            blocking += strOr(mlv2Status["error"], "No verified Mod Loader v2 build (core.bin, mlv2.req, mlv2_guard_arm) available.")
        } else if (needsRuntimeSync) {
            val mlv2Target = strOr(mlv2Status["target_id"], "ilce_6400")
            val catTarget = strOr(catalog["target_id"], "ilce_6400")
            if (mlv2Target != catTarget) {
                blocking += "Mod Loader v2 build target ${Smod.pyRepr(mlv2Target)} does not match catalog target ${Smod.pyRepr(catTarget)}."
            }
        }

        val hasChanges = needsBootstrap || toAdd.isNotEmpty() || toUpdate.isNotEmpty() || toRemove.isNotEmpty() || loaderNotRunning

        return linkedMapOf(
            "has_changes" to hasChanges,
            "blocking_errors" to blocking,
            "warnings" to warnings,
            "requires_confirmation" to confirmation.isNotEmpty(),
            "confirmation_items" to confirmation,
            "needs_debugger_bootstrap" to needsBootstrap,
            "needs_runtime_sync" to needsRuntimeSync,
            "mods_to_add" to toAdd,
            "mods_to_update" to toUpdate,
            "mods_to_keep" to toKeep,
            "mods_to_remove" to toRemove,
            "tweak_changes" to emptyList<Any?>(),
            "camera_model" to camera["model_name"],
            "camera_state" to camera["state"],
        )
    }

    /** Python truthiness for JSON values. */
    fun truthy(v: Any?): Boolean = when (v) {
        null -> false
        is Boolean -> v
        is Number -> v.toDouble() != 0.0
        is String -> v.isNotEmpty()
        is Collection<*> -> v.isNotEmpty()
        is Map<*, *> -> v.isNotEmpty()
        else -> true
    }

    /** str(value or default). */
    private fun strOr(v: Any?, default: String): String = if (truthy(v)) py(v) else default

    /** str() of a JSON value as Python prints it inside an f-string. */
    private fun py(v: Any?): String = when (v) {
        null -> "None"
        is Boolean -> if (v) "True" else "False"
        else -> v.toString()
    }
}
