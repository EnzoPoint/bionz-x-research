package com.bionz.looklab.mods

/**
 * A stable code beside every refusal or failure text the mods channels send
 * to Dart: an install result ("code"), a plan's blockers
 * ("blocking_error_codes", "phone_blocker_codes"), a scan's install blockers
 * ("installBlockerCodes") and a refused custom .mod ("error_code").
 *
 * The texts stay as they are, the Mac's own words for the ported code and the
 * phone's for its own checks: the app chooses its plain sentence and its
 * dialog by the code, and keeps the text under "Technical details". A code
 * never changes meaning; a text this table does not know is [GENERIC].
 */
object ModsErrors {
    const val GENERIC = "generic"

    /** First match wins: the more specific texts come first. */
    private val rules: List<Pair<String, (String) -> Boolean>> = listOf(
        "card_mounted" to { m -> "has the camera's card mounted" in m },
        "nothing_to_do" to { m -> m == CameraScanner.NOTHING_TO_DO },
        "not_read" to { m -> m.startsWith("Detect the camera first") || m.startsWith("The camera was not read") },
        "plan_not_shown" to { m -> "install plan for these mods was not shown" in m },
        "other_camera" to { m -> m.startsWith("Another camera is plugged in") },
        "no_permission" to { m -> m.startsWith("USB access is not granted") },
        "open_failed" to { m -> m.startsWith("Could not open the camera's USB interface") },
        "unplugged" to { m -> m.startsWith("The camera was disconnected during the install") },
        "usb_lost" to { m -> m.startsWith("USB exchange failed") },
        "camera_changed" to { m ->
            m.startsWith("The camera changed since it was read") || m.startsWith("The camera's build reads as") ||
                (m.startsWith("This camera reads as") && "this plan is" in m)
        },
        "needs_computer" to { m -> m == CameraScanner.NEEDS_COMPUTER },
        "identity" to { m -> m.startsWith("Could not confirm the camera model and firmware") },
        "no_room" to { m -> "in the camera's /tmp_bt RAM disk" in m },
        "memory_full" to { m -> "cannot take Mod Loader's folders" in m },
        "not_ram" to { m -> "is not a RAM disk (tmpfs)" in m },
        "airplane" to { m -> m.startsWith("/tmp_bt is not writable") },
        "mod_on_mid" to { m -> m.startsWith("Mod Loader now reports a mod switched on") },
        "mod_on_before" to { m -> m.startsWith("This install would remove") },
        "unknown_state" to { m ->
            "hook state is unrecognized" in m || m.startsWith("Could not locate viewUnified2.so") ||
                m.startsWith("mlv2_guard") || m.startsWith("Post-install hook verification failed")
        },
        "reload" to { m -> m.startsWith("Hot-reload") },
        "exclusive" to { m -> m.startsWith("Mutually exclusive mods cannot both be ON") },
        "too_many" to { m -> m.startsWith("Too many runtime mods enabled") },
        "wrong_model" to { m ->
            m.startsWith("Catalog target") || m.startsWith("Mod Loader v2 runtime mods are not qualified")
        },
        "loader_not_published" to { m -> "no Mod Loader v2 build is published" in m },
        "no_loader" to { m ->
            "No Mod Loader v2 build" in m || "No verified Mod Loader v2 build" in m ||
                m.startsWith("Mod Loader v2 build target") || m.startsWith("Missing Mod Loader v2 file") ||
                m.startsWith("Mod Loader v2 release files")
        },
        "file_check" to { m ->
            "SHA-256 mismatch" in m || "SHA-256 does not match" in m || m.startsWith("mlv2.req is truncated") ||
                m.startsWith("SMOD") || m.startsWith("Invalid SMOD") || m.startsWith("File shorter than")
        },
        "no_camera" to { m ->
            m.startsWith("No Sony camera") || m.startsWith("Expected one existing MSC/MTP camera") || m == "No camera"
        },
        "unsupported" to { m ->
            "is not yet qualified for automated installation" in m || m.startsWith("The Mod Manager has no mods for")
        },
        "usb_mode" to { m -> m.startsWith("The camera is in PC Remote or MTP mode") },
    )

    /** The code of one text (see the class comment). */
    fun code(message: String?): String {
        val m = message?.trim().orEmpty()
        return rules.firstOrNull { (_, matches) -> matches(m) }?.first ?: GENERIC
    }

    fun codes(messages: List<*>?): List<String> = messages.orEmpty().map { code(it?.toString()) }

    /** A refused custom .mod: the Mac's [SmodError] texts and the phone's own refusal. */
    fun importCode(message: String?): String {
        val m = message.orEmpty()
        return when {
            "only .mod binaries are supported" in m -> "not_mod"
            "is reserved by a built-in mod" in m -> "reserved"
            m.startsWith("Mod filename") -> "name"
            m == CustomModStore.COMPUTER_ONLY_REASON -> "computer_only"
            m == NO_PICKER -> "no_picker"
            else -> "invalid"
        }
    }

    /** An import that could not read or keep the file: never "invalid". */
    const val READ = "read"

    const val NO_PICKER = "No file picker on this phone."
}
