package com.bionz.looklab.mods

/**
 * What the phone does with the Mac's plan_install() before showing or running
 * it (controller rulings, USB_MODS_PARITY.md section 8). The Mac's plan itself
 * is unchanged (MacPlan); these only keep a file or refuse.
 */
object PhonePlan {
    /** Leaves room in the camera's 1 MiB /tmp_bt for Sony's own files and the logs. */
    const val TMP_BT_BUDGET = 900L * 1024

    /**
     * A catalog mod the phone cannot install (computer only, or no file for
     * this build), staged from the computer, is kept: the Mac would remove it
     * because it is not switched on, but the owner cannot switch it on here.
     * The kept files are listed under "phone_kept". Files outside the catalog
     * are never removed, as on the Mac.
     */
    fun keepWhatThePhoneCannotInstall(
        plan: Map<String, Any?>,
        catalog: Map<String, Any?>,
        selection: Map<String, Any?>,
        detect: Map<String, Any?>,
    ): Map<String, Any?> {
        val entries = (catalog["runtime_mods"] as? List<*>).orEmpty().mapNotNull { it as? Map<*, *> }
        val phoneCannot = entries.filter { it["available"] != true }.map { it["filename"].toString().lowercase() }.toSet()
        val toRemove = (plan["mods_to_remove"] as? List<*>).orEmpty()
        val (kept, removed) = toRemove.partition { (it as Map<*, *>)["filename"].toString().lowercase() in phoneCannot }
        if (kept.isEmpty()) return plan
        val available = entries.filter { it["available"] == true }.map { it["id"].toString() }.toSet()
        val on = ((selection["runtime_mods"] as? Map<*, *>).orEmpty()).filter { it.value == true }.keys.map { it.toString() }
        val enabled = on.any { it in available }
        fun nonEmpty(key: String) = (plan[key] as? List<*>).orEmpty().isNotEmpty()
        val hooksNotV2 = enabled && detect["mlv2_hook_state"] != "v2"
        val sync = nonEmpty("mods_to_add") || nonEmpty("mods_to_update") || removed.isNotEmpty() || hooksNotV2
        return LinkedHashMap(plan).apply {
            this["mods_to_remove"] = removed
            this["needs_runtime_sync"] = sync
            this["has_changes"] = sync || plan["needs_debugger_bootstrap"] == true
            this["phone_kept"] = kept.map { (it as Map<*, *>)["filename"].toString() }
        }
    }

    /**
     * /tmp_bt is a 1 MiB RAM disk with no `df`: the largest it will hold
     * during the install, from what the scan knows (every staged mod with its
     * size, Mod Loader's core when staged) and what the install copies (the
     * guard, the request, the core's temporary copy, each mod), must stay under
     * [TMP_BT_BUDGET].
     */
    fun roomBlocker(plan: Map<String, Any?>, detect: Map<String, Any?>, b: PhoneBundle): String? {
        val build = b.build() ?: return null
        val staged = (detect["staged_mods"] as? List<*>).orEmpty().sumOf { ((it as? Map<*, *>)?.get("bytes") as? Number)?.toLong() ?: 0L }
        val coreStaged = if (detect["mlv2_hook_state"] in setOf("v2", "v2_core_staged")) build.core.size.toLong() else 0L
        val copies = listOf("mods_to_add", "mods_to_update").flatMap { (plan[it] as? List<*>).orEmpty() }.sumOf { item ->
            runCatching { b.modBytes((item as Map<*, *>).mapKeys { it.key.toString() }).size.toLong() }.getOrDefault(0L)
        }
        val total = build.guard.size + build.request.size + build.core.size + coreStaged + staged + copies
        if (total <= TMP_BT_BUDGET) return null
        return "This install needs about ${total / 1024} KiB in the camera's /tmp_bt RAM disk (1 MiB), more than the " +
            "${TMP_BT_BUDGET / 1024} KiB the phone allows: restart the camera first (it empties /tmp_bt), then detect it " +
            "again. Nothing was written."
    }
}
