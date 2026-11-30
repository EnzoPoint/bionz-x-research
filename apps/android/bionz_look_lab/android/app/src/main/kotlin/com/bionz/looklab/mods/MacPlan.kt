package com.bionz.looklab.mods

/**
 * Port of CameraService.plan_install() (camera_service.py:714-921) for the
 * runtime-mod half: the phone never selects PMCA tweaks (persistent, Senser),
 * so "pmca_tweaks" is always empty and tweak_changes always []. Same rules,
 * same order, same messages, same dict.
 */
object MacPlan {

    fun plan(
        selection: Map<String, Any?>,
        catalog: Map<String, Any?>,
        camera: Map<String, Any?>,
        mlv2Status: Map<String, Any?>,
    ): Map<String, Any?> {
        val runtimeSel = LinkedHashMap<String, Boolean>()
        ((selection["runtime_mods"] as? Map<*, *>) ?: emptyMap<String, Any?>()).forEach { (k, v) -> runtimeSel[k.toString()] = v == true }
        val catalogMods = LinkedHashMap<String, Map<String, Any?>>()
        (catalog["runtime_mods"] as? List<*>).orEmpty().forEach { m -> catalogMods[m.asMap()["id"].toString()] = m.asMap() }

        val blocking = mutableListOf<String>()
        val warnings = mutableListOf<String>()
        val confirmations = mutableListOf<Map<String, Any?>>()

        val connected = camera["connected"] == true
        if (!connected) {
            blocking += "No Sony camera detected in USB Mass Storage mode."
        } else if (camera["state"] == "msc_blocked") {
            blocking += (camera["detail"] as? String)?.ifEmpty { null } ?: "Target model blocked from Senser install."
        } else if (camera["state"] == "msc_unsupported") {
            blocking += "${pyStr(camera["model_name"])} is not yet qualified for automated installation. " +
                "Export a read-only Onboarding Bundle from Tools & Setup instead."
        }

        val enabled = mutableListOf<Map<String, Any?>>()
        val exclusiveSeen = LinkedHashMap<String, String>()
        for ((modId, on) in runtimeSel) {
            if (!on) continue
            val mod = catalogMods[modId]
            if (mod == null) {
                blocking += "Unknown mod ID selected: $modId"
                continue
            }
            if (mod["available"] != true) {
                blocking += (mod["unavailable_reason"] as? String)?.ifEmpty { null } ?: "${mod["title"]} is unavailable"
                continue
            }
            val group = mod["exclusive_group"] as? String
            if (!group.isNullOrEmpty()) {
                val seen = exclusiveSeen[group]
                if (seen != null) {
                    blocking += "Mutually exclusive mods cannot both be ON: $seen and ${mod["title"]}"
                } else {
                    exclusiveSeen[group] = mod["title"].toString()
                }
            }
            enabled += mod
            val warning = mod["warning"] as? String
            if (!warning.isNullOrEmpty()) {
                warnings += "${mod["title"]}: $warning"
                confirmations += linkedMapOf("kind" to "mod_warning", "title" to mod["title"].toString(), "message" to warning)
            }
        }

        val maxMods = (catalog["max_active_runtime_mods"] as? Number)?.toInt() ?: 12
        if (enabled.size > maxMods) blocking += "Too many runtime mods enabled (${enabled.size} > $maxMods)."

        val stagedByName = LinkedHashMap<String, Map<String, Any?>>()
        (camera["staged_mods"] as? List<*>).orEmpty().forEach { item -> stagedByName[item.asMap()["filename"].toString().lowercase()] = item.asMap() }
        val managed = catalogMods.values.map { it["filename"].toString().lowercase() }.toSet()

        val toAdd = mutableListOf<Map<String, Any?>>()
        val toUpdate = mutableListOf<Map<String, Any?>>()
        val toKeep = mutableListOf<Map<String, Any?>>()
        for (mod in enabled) {
            val fname = mod["filename"].toString()
            val sha = (mod["smod"] as? Map<*, *>)?.get("sha256")
            val existing = stagedByName[fname.lowercase()]
            val entry = linkedMapOf("id" to mod["id"], "title" to mod["title"], "filename" to fname, "path" to mod["path"], "sha256" to sha)
            val existingSha = existing?.get("sha256")
            when {
                existing == null -> toAdd += entry
                existingSha != null && existingSha != "" && existingSha == sha -> toKeep += entry
                else -> toUpdate += entry
            }
        }
        val enabledLower = enabled.map { it["filename"].toString().lowercase() }.toSet()
        val toRemove = stagedByName.filter { (lower, _) -> lower !in enabledLower && lower in managed }
            .map { (_, item) -> linkedMapOf("filename" to item["filename"], "remote_path" to item["remote_path"]) }

        val wantsRuntime = toAdd.isNotEmpty() || toUpdate.isNotEmpty() || toRemove.isNotEmpty() || enabled.isNotEmpty()
        val hookState = camera["mlv2_hook_state"]
        val needsSync = toAdd.isNotEmpty() || toUpdate.isNotEmpty() || toRemove.isNotEmpty() || (enabled.isNotEmpty() && hookState != "v2")
        val needsBootstrap = wantsRuntime && connected && camera["debugger_active"] != true

        if (connected && camera["state"] !in setOf("msc_blocked", "msc_unsupported") && (wantsRuntime || needsSync)) {
            val camSpec = DebuggerTargets.find(
                (camera["model_name"] as? String).orEmpty(),
                (camera["firmware_version"] as? String)?.ifEmpty { null },
            )
            val catTarget = (catalog["target_id"] as? String)?.ifEmpty { null } ?: "ilce_6400"
            if (camSpec != null && camSpec.targetId != catTarget) {
                blocking += if (camSpec.targetId in Mlv2Layouts.ALL) {
                    "Catalog target ${Smod.pyRepr(catTarget)} does not match connected camera ${camSpec.modelName} " +
                        "(${Smod.pyRepr(camSpec.targetId)}). Switch target profile first."
                } else {
                    "Mod Loader v2 runtime mods are not qualified for ${camSpec.modelName} " +
                        "(${Smod.pyRepr(camSpec.targetId)}); disable runtime mods to apply PMCA tweaks only."
                }
            }
        }

        if (needsBootstrap) {
            confirmations += linkedMapOf(
                "kind" to "debugger_bootstrap",
                "title" to "One-Time Native USB Debugger Setup (/setting)",
                "message" to "Verifies usb_extcmd.ko & libusbcmd.so via Senser, writes debugger binaries to " +
                    "/setting and /etc/ld.so.preload, then asks you to power-cycle the camera once.",
            )
        }

        if (needsSync && mlv2Status["available"] != true) {
            blocking += (mlv2Status["error"] as? String)?.ifEmpty { null }
                ?: "No verified Mod Loader v2 build (core.bin, mlv2.req, mlv2_guard_arm) available."
        } else if (needsSync) {
            val mlv2Target = (mlv2Status["target_id"] as? String)?.ifEmpty { null } ?: "ilce_6400"
            val catTarget = (catalog["target_id"] as? String)?.ifEmpty { null } ?: "ilce_6400"
            if (mlv2Target != catTarget) {
                blocking += "Mod Loader v2 build target ${Smod.pyRepr(mlv2Target)} does not match catalog target ${Smod.pyRepr(catTarget)}."
            }
        }

        val hasChanges = needsBootstrap || toAdd.isNotEmpty() || toUpdate.isNotEmpty() || toRemove.isNotEmpty() ||
            (enabled.isNotEmpty() && hookState != "v2")

        return linkedMapOf(
            "has_changes" to hasChanges,
            "blocking_errors" to blocking,
            "warnings" to warnings,
            "requires_confirmation" to confirmations.isNotEmpty(),
            "confirmation_items" to confirmations,
            "needs_debugger_bootstrap" to needsBootstrap,
            "needs_runtime_sync" to needsSync,
            "mods_to_add" to toAdd,
            "mods_to_update" to toUpdate,
            "mods_to_keep" to toKeep,
            "mods_to_remove" to toRemove,
            "tweak_changes" to emptyList<Any?>(),
            "camera_model" to camera["model_name"],
            "camera_state" to camera["state"],
        )
    }

    /** Python str(): None prints as "None". */
    private fun pyStr(v: Any?): String = v?.toString() ?: "None"
}
