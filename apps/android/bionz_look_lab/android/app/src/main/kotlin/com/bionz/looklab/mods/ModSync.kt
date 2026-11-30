package com.bionz.looklab.mods

/** One .mod file to upload, already checked by the caller (pin or SMOD parse). */
class ModUpload(val name: ModFileName, val bytes: ByteArray) {
    val sha256: String = VerifiedArtifacts.sha256(bytes)
}

/**
 * The mod half of the Mac's _sync_mlv2_and_mods(), from plan_install()'s
 * lists: [add] is always pushed; [update] is pushed like the Mac does, except
 * when Mod Loader was already running and its core can hot-reload, where the
 * Mac hot-reloads (reload request, then MEM checks the phone does not have):
 * the phone stops there instead. [remove] files are deleted from
 * /tmp_bt/mods. [keep] is only reported.
 */
class ModSyncPlan(
    val add: List<ModUpload>,
    val update: List<ModUpload> = emptyList(),
    val remove: List<ModFileName> = emptyList(),
    val keep: List<String> = emptyList(),
)

/**
 * Mods to sync after Mod Loader in one install session. After the
 * preflight, the installer reads (OP_READ, read-only) the staged copy of
 * each [probe] name, then [plan] turns what is there (file name -> SHA-256)
 * into the lists. [plan] throws [InstallRefused] to stop before any write.
 */
class ModSyncRequest(
    val probe: List<ModFileName>,
    val plan: (staged: Map<String, String>) -> ModSyncPlan,
)
