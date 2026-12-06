package com.bionz.looklab.video

/**
 * The RAW video clips a card holds, recognised from file names and sizes only
 * (no file content is read). The same closed list of paths as WiFiSync's clip
 * routes (mods/wifisync, "Clip routes"):
 *
 * - RAW1/Snnn/RAW1_nnn.BIN and .HDR: one RAW frame ("RAW still").
 * - RAWLOOP/Cnnn/Vnnn.BIN, CLIP.HDR, INDEX.CSV: a burst, about 4.7 frames a second.
 * - RAWLIVE/Cnnnn/NAME.RLF: a 24p clip in lots (naming not frozen yet), with its
 *   sound when the mod recorded one: AUDIO.PCM (or A0000000.PCM, A0000001.PCM...)
 *   and the sync table AUDIO.RLA.
 *
 * Anything else is ignored, so a card folder picked by the user can hold other files.
 */
enum class ClipRoot(val dir: String) {
    RAW1("RAW1"),
    RAWLOOP("RAWLOOP"),
    RAWLIVE("RAWLIVE");

    companion object {
        fun of(name: String): ClipRoot? = entries.firstOrNull { it.dir == name.uppercase() }
    }
}

/**
 * One file of a clip, relative to the clip folder (8.3, upper case). [modified] is
 * the file's last change in ms since 1970 when the source gives one, else 0.
 */
data class ClipFile(val name: String, val size: Long, val modified: Long = 0)

/** A clip found on a card, the camera or the phone. */
data class RawClip(
    val root: ClipRoot,
    val folder: String,
    val files: List<ClipFile>,
) {
    /** "RAWLOOP/C001": stable id across sources. */
    val id: String get() = "${root.dir}/$folder"

    val bytes: Long get() = files.sumOf { it.size }

    /** Latest change of any of its files (ms since 1970), 0 when unknown. */
    val modified: Long get() = files.maxOfOrNull { it.modified } ?: 0L

    /** Frame files (BIN or RLF lots); RAWLIVE lots hold many frames each, unknown before the header is read. */
    val frameFiles: Int get() = files.count { it.name.endsWith(".BIN") || it.name.endsWith(".RLF") }

    /** Header files first, then the frames in name order: what a transfer copies first. */
    val transferOrder: List<ClipFile>
        get() = files.sortedWith(compareBy<ClipFile>({ !isHeader(it.name) }, { it.name }))

    companion object {
        fun isHeader(name: String) = name.endsWith(".HDR") || name.endsWith(".CSV") || name.endsWith(".RLA")
    }
}

object ClipLayout {
    private val raw1Dir = Regex("^S\\d{3}$")
    private val raw1File = Regex("^RAW1_\\d{3}\\.(BIN|HDR)$")
    private val loopDir = Regex("^C\\d{3}$")
    private val loopFile = Regex("^(V\\d{3}\\.BIN|CLIP\\.HDR|INDEX\\.CSV)$")
    private val liveDir = Regex("^C\\d{4}$")
    private val liveFile = Regex("^([A-Z0-9_]{1,8}\\.RLF|AUDIO\\.PCM|AUDIO\\.RLA|A\\d{7}\\.PCM)$")

    fun dirOk(root: ClipRoot, folder: String): Boolean = when (root) {
        ClipRoot.RAW1 -> raw1Dir.matches(folder)
        ClipRoot.RAWLOOP -> loopDir.matches(folder)
        ClipRoot.RAWLIVE -> liveDir.matches(folder)
    }

    fun nameOk(root: ClipRoot, name: String): Boolean = when (root) {
        ClipRoot.RAW1 -> raw1File.matches(name)
        ClipRoot.RAWLOOP -> loopFile.matches(name)
        ClipRoot.RAWLIVE -> liveFile.matches(name)
    }

    /**
     * Clips from a flat list of (path, size). Paths are relative to the card's top
     * ("RAWLOOP/C001/V001.BIN"); a leading "A:/" or "/" is accepted. Folders with no
     * valid file are left out; files of 4 GiB or more are refused (FAT32 cannot hold them,
     * so such a size means a broken listing). [times] gives a file's last change by
     * its path as in [entries] (missing: unknown).
     */
    fun clipsOf(entries: List<Pair<String, Long>>, times: Map<String, Long> = emptyMap()): List<RawClip> {
        val byClip = LinkedHashMap<Pair<ClipRoot, String>, MutableList<ClipFile>>()
        for ((rawPath, size) in entries) {
            val parts = rawPath.removePrefix("A:").trimStart('/').split('/')
            if (parts.size != 3) continue
            val root = ClipRoot.of(parts[0]) ?: continue
            val folder = parts[1].uppercase()
            val name = parts[2].uppercase()
            if (!dirOk(root, folder) || !nameOk(root, name)) continue
            if (size < 0 || size >= MAX_FILE_BYTES) continue
            byClip.getOrPut(root to folder) { mutableListOf() } += ClipFile(name, size, times[rawPath] ?: 0L)
        }
        return byClip.map { (k, files) -> RawClip(k.first, k.second, files.sortedBy { it.name }) }
            .sortedWith(compareBy({ it.root.ordinal }, { it.folder }))
    }

    const val MAX_FILE_BYTES = 4L * 1024 * 1024 * 1024
}
