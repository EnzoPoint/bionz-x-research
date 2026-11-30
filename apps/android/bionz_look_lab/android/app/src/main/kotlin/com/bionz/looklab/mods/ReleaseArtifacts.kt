package com.bionz.looklab.mods

import java.io.File
import java.security.MessageDigest

/** One release file the phone may upload, pinned by size and SHA-256. */
data class Artifact(val name: String, val size: Int, val sha256: String)

/** The four files of one install: Mod Loader v2 (core, request, guard) and the touch mod. */
data class Release(
    val tag: String,
    val core: Artifact,
    val request: Artifact,
    val guard: Artifact,
    val touchMod: Artifact,
    /** build.json of the build: validate_mlv2_build() checks core and request against it. */
    val buildJson: Artifact,
) {
    val all: List<Artifact> get() = listOf(core, request, guard, touchMod, buildJson)
}

/**
 * Release mlv2-layout-build-5 of ivica00/bionz-x-research (MIT), the files
 * the Mac Mod Manager pins in src/a6400/mod_manager/tools_bundle.py, plus
 * MenuTouchFull.mod (SMOD v2) of the same release, for FW 2.00 (8.2.5.7).
 * The files are not in git: tool/fetch_mlv2_release.sh puts them in
 * android/app/src/main/assets/mlv2/ for a build, checking these hashes.
 */
object ReleaseBuild5 {
    const val TAG = "mlv2-layout-build-5"
    val CORE = Artifact("core.bin", 11_136, "58a35fa1d13169d40a636911d2ecfb18d9d6cb95ec22ebae3509147691a2fcc2")
    val REQUEST = Artifact("mlv2.req", 1_136, "02dd9b7d2319674d8d4874c067b73dde0ecaf6614830215361c1ae69f91e2e10")
    val GUARD = Artifact("mlv2_guard_arm", 692_700, "ff42c9a8462c403d0cd32f1dc38cec217e49e579b478493ce1ee3596fe09dc36")
    val TOUCH_MOD = Artifact("MenuTouchFull.mod", 3_016, "6abfd294cbd72f36cfda4e6ad4e02ece3754886b145128f823e6593c0b796ad5")
    val BUILD_JSON = Artifact("build.json", 1_036, "c33fe2868f502f18efd34cce1ad922f207e68a8d1f86dcf6110ad8b7a73b1166")
    val RELEASE = Release(TAG, CORE, REQUEST, GUARD, TOUCH_MOD, BUILD_JSON)
    val ALL = RELEASE.all
}

/** Where release files come from: the APK's assets on the phone, memory in tests. */
fun interface ArtifactSource {
    /** The file's bytes, or null when this build does not carry it. */
    fun read(name: String): ByteArray?
}

/** Release files whose size and SHA-256 were checked against their pins. */
class VerifiedArtifacts private constructor(private val files: Map<String, ByteArray>) {

    operator fun get(artifact: Artifact): ByteArray =
        files[artifact.name] ?: error("${artifact.name} was not verified")

    companion object {
        /** The problems found, one per file; empty when every file matches. */
        fun problems(source: ArtifactSource, pins: List<Artifact> = ReleaseBuild5.ALL): List<String> =
            pins.mapNotNull { pin -> problem(pin, readSafely(source, pin.name)) }

        /** Every pinned file, verified; null when any is missing or differs. */
        fun load(source: ArtifactSource, pins: List<Artifact> = ReleaseBuild5.ALL): VerifiedArtifacts? {
            val files = mutableMapOf<String, ByteArray>()
            for (pin in pins) {
                val bytes = readSafely(source, pin.name)
                if (problem(pin, bytes) != null) return null
                files[pin.name] = bytes!!
            }
            return VerifiedArtifacts(files)
        }

        private fun readSafely(source: ArtifactSource, name: String): ByteArray? =
            try {
                source.read(name)
            } catch (_: Exception) {
                null
            }

        private fun problem(pin: Artifact, bytes: ByteArray?): String? = when {
            bytes == null -> "${pin.name}: not in this build"
            bytes.size != pin.size -> "${pin.name}: ${bytes.size} bytes, expected ${pin.size}"
            sha256(bytes) != pin.sha256 -> "${pin.name}: SHA-256 differs from the pinned release"
            else -> null
        }

        fun sha256(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(bytes).hex()
    }
}

/**
 * Mod Loader v2 as the APK carries it (android/app/src/main/assets/mlv2/,
 * from tool/fetch_mlv2_release.py): core, request, guard and build.json,
 * checked against their pins, then validated as validate_mlv2_build() does.
 */
class Mlv2Release(
    private val source: ArtifactSource,
    private val release: Release = ReleaseBuild5.RELEASE,
) {
    private val pins: List<Artifact> get() = listOf(release.core, release.request, release.guard, release.buildJson)
    private val verified: VerifiedArtifacts? by lazy { VerifiedArtifacts.load(source, pins) }

    fun build(): Mlv2BuildFiles? = verified?.let {
        Mlv2BuildFiles(it[release.core], it[release.request], it[release.guard], it[release.buildJson], "apk:assets/mlv2 (${release.tag})")
    }

    /** validate_mlv2_build()'s dict, or {"available": false, "error": ...}. */
    fun status(): Map<String, Any?> {
        val b = build() ?: return linkedMapOf(
            "available" to false,
            "error" to "Mod Loader v2 release files: " + VerifiedArtifacts.problems(source, pins).joinToString("; "),
        )
        return try {
            b.status()
        } catch (e: IllegalArgumentException) {
            linkedMapOf("available" to false, "error" to e.message)
        }
    }
}
