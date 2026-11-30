package com.bionz.looklab.mods

/** One catalog mod as assets/mods/phone_mods.json pins it for the owner's camera build. */
class PhoneMod(
    val id: String,
    val filename: String,
    val title: String,
    val exclusiveGroup: String?,
    val requiresAck: Boolean,
    val warning: String?,
    /** A file is published for this build; [artifact] pins it. */
    val available: Boolean,
    val artifact: Artifact?,
    /** Why there is none yet, when not [available]. */
    val reason: String?,
)

/**
 * The phone's catalog of installable mods: assets/mods/phone_mods.json,
 * written by tool/fetch_mods.py from catalog.py and its pins (size and
 * SHA-256 of the one file published for ILCE-6400 FW 2.00 build 8.2.5.7).
 * The files themselves are in the APK's assets under [assetDir] when the
 * build ran tool/fetch_mods.py; they are checked against the pins before
 * any USB command.
 */
class PhoneModCatalog(
    val targetId: String,
    /** The Mod Manager's own target id for this body ("ilce_6400"). */
    val catalogTargetId: String,
    val model: String,
    val firmware: String,
    val build: String,
    val loaderRelease: String,
    val assetDir: String,
    val mods: List<PhoneMod>,
) {
    fun byId(id: String): PhoneMod? = mods.firstOrNull { it.id == id }

    /** For each available mod whose file this build lacks or that differs from its pin: the problem. */
    fun fileProblems(source: ArtifactSource): Map<String, String> = mods
        .filter { it.available && it.artifact != null }
        .mapNotNull { mod -> VerifiedArtifacts.problems(source, listOf(mod.artifact!!)).firstOrNull()?.let { mod.id to it } }
        .toMap()

    /**
     * plan_install()'s catalog in build_catalog()'s shape: the pinned mods,
     * then the custom ones. A mod is available only when it is published for
     * this build and its file is in the APK and matches ([missing] gives the
     * others' reasons), as the Mac counts a mod available only when its file
     * is found and parses.
     */
    fun plannerCatalog(custom: List<CustomMod>, missing: Map<String, String> = emptyMap()): Map<String, Any?> {
        val runtime = mutableListOf<Map<String, Any?>>()
        for (m in mods) {
            val available = m.available && m.id !in missing
            runtime += linkedMapOf(
                "id" to m.id,
                "title" to m.title,
                "filename" to m.filename,
                "exclusive_group" to m.exclusiveGroup,
                "requires_ack" to m.requiresAck,
                "warning" to m.warning,
                "available" to available,
                "unavailable_reason" to if (available) null else (missing[m.id] ?: m.reason),
                "path" to if (available) "$assetDir/${m.filename}" else null,
                "smod" to if (available) mapOf("sha256" to m.artifact!!.sha256) else null,
            )
        }
        for (c in custom) {
            val e = c.toMap()
            runtime += linkedMapOf(
                "id" to e["id"],
                "title" to e["title"],
                "filename" to e["filename"],
                "exclusive_group" to e["exclusive_group"],
                // Unlike the Mac (no warning on custom mods): always the risky-mod acknowledgement.
                "requires_ack" to true,
                "warning" to CUSTOM_WARNING,
                "available" to e["available"],
                "unavailable_reason" to e["unavailable_reason"],
                "path" to e["path"],
                "smod" to mapOf("sha256" to c.info.sha256),
            )
        }
        return linkedMapOf(
            "target_id" to catalogTargetId,
            "max_active_runtime_mods" to MAX_ACTIVE_RUNTIME_MODS,
            "runtime_mods" to runtime,
            "pmca_tweaks" to emptyList<Any?>(),
        )
    }

    companion object {
        /** The Flutter asset key (the APK path is flutter_assets/ + this). */
        const val ASSET = "assets/mods/phone_mods.json"

        /**
         * The phone's warning on every custom .mod (controller ruling; the Mac
         * has none): it makes plan_install() ask for the explicit confirmation.
         */
        const val CUSTOM_WARNING =
            "Not from the release: verify this file was built for ILCE-6400 firmware 2.00, build 8.2.5.7, before switching it on."

        /** catalog.MAX_ACTIVE_RUNTIME_MODS. */
        const val MAX_ACTIVE_RUNTIME_MODS = 12L

        @Suppress("UNCHECKED_CAST")
        fun parse(text: String): PhoneModCatalog {
            val root = PyJson.loads(text).asMap()
            fun s(m: Map<String, Any?>, k: String) = m[k] as? String
            val mods = (root["mods"] as? List<Map<String, Any?>> ?: emptyList()).map { m ->
                val available = m["available"] == true
                val filename = s(m, "filename") ?: error("mod without filename")
                PhoneMod(
                    id = s(m, "id") ?: error("mod without id"),
                    filename = Smod.validateModFilename(filename),
                    title = s(m, "title") ?: filename,
                    exclusiveGroup = s(m, "exclusive_group"),
                    requiresAck = m["requires_ack"] == true,
                    warning = s(m, "warning"),
                    available = available,
                    artifact = if (available) {
                        Artifact(filename, (m["size"] as Number).toInt(), s(m, "sha256") ?: error("$filename without sha256"))
                    } else {
                        null
                    },
                    reason = s(m, "reason"),
                )
            }
            return PhoneModCatalog(
                targetId = s(root, "target_id").orEmpty(),
                catalogTargetId = s(root, "catalog_target_id") ?: "ilce_6400",
                model = s(root, "model").orEmpty(),
                firmware = s(root, "firmware_version").orEmpty(),
                build = s(root, "build").orEmpty(),
                loaderRelease = s(root, "loader_release").orEmpty(),
                assetDir = s(root, "asset_dir") ?: "mods",
                mods = mods,
            )
        }
    }
}
