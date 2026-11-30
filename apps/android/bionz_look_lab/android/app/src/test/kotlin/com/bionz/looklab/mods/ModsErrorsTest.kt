package com.bionz.looklab.mods

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Every refusal and failure text the mods side sends gets its stable code
 * (the app's plain words hang on it); the texts themselves are unchanged.
 */
class ModsErrorsTest {

    private fun assertCode(code: String, vararg messages: String) {
        for (m in messages) assertEquals(m, code, ModsErrors.code(m))
    }

    @Test
    fun theInstallAndPlanTextsHaveTheirCodes() {
        assertCode(
            "card_mounted",
            "Android has the camera's card mounted (Sony USB drive: mounted). Eject it first: pull down the notifications, " +
                "tap the USB drive, then Eject (or Settings > Storage). Never tap \"set it up\": it formats the card. Then " +
                "detect the camera again. Nothing was sent to the camera.",
        )
        assertCode("nothing_to_do", CameraScanner.NOTHING_TO_DO)
        assertCode("not_read", "Detect the camera first.", "The camera was not read.")
        assertCode("plan_not_shown", "The install plan for these mods was not shown: nothing was written.")
        assertCode("other_camera", "Another camera is plugged in: detect it first.")
        assertCode("no_permission", "USB access is not granted: detect the camera first.")
        assertCode("open_failed", "Could not open the camera's USB interface: claim failed")
        assertCode(
            "unplugged",
            "The camera was disconnected during the install: restart the camera. What was copied is in RAM only.",
            "The camera was disconnected during the install: restart the camera. Nothing was written.",
        )
        assertCode(
            "usb_lost",
            "USB exchange failed: timeout. Nothing was written.",
            "USB exchange failed: timeout. Restart the camera: what was copied is in RAM only.",
        )
        assertCode(
            "camera_changed",
            "The camera changed since it was read: detect it again. Nothing was written.",
            "The camera's build reads as 8.2.6.0 now, not 8.2.5.7: detect it again. Nothing was written.",
            "This camera reads as ILCE-6400A firmware 1.01, not the ILCE-6400 firmware 2.00 this plan is for. " +
                "Nothing was written. Detect the camera again.",
        )
        assertCode("needs_computer", CameraScanner.NEEDS_COMPUTER)
        assertCode(
            "identity",
            "Could not confirm the camera model and firmware (read: model none, product code none, firmware none; the " +
                "catalog is for ILCE-6400 firmware 2.00). Nothing was written. Unplug the camera, plug it back, and " +
                "detect it again.",
        )
        assertCode(
            "no_room",
            "This install needs about 1100 KiB in the camera's /tmp_bt RAM disk (1 MiB), more than the 900 KiB the " +
                "phone allows: restart the camera first (it empties /tmp_bt), then detect it again. Nothing was written.",
        )
        assertCode(
            "memory_full",
            "/tmp_bt is a RAM disk already but cannot take Mod Loader's folders (it may be full). No file was copied. " +
                "Restart the camera (it empties /tmp_bt) and detect it again.",
        )
        assertCode(
            "not_ram",
            "/tmp_bt is not a RAM disk (tmpfs) on this camera, so a restart would not undo the install. Nothing was " +
                "written. Restart the camera and detect it again.",
        )
        assertCode("airplane", "/tmp_bt is not writable on camera (enable Bluetooth / disable Airplane Mode and retry).")
        assertCode(
            "mod_on_mid",
            "Mod Loader now reports a mod switched on (it does not say which file each one is), so A.mod was not " +
                "removed from the camera's memory and the install stopped there. What was copied is in RAM only.",
        )
        assertCode("mod_on_before", "This install would remove A.mod from the camera's memory, and Mod Loader reports")
        assertCode(
            "unknown_state",
            "Refusing install: hook state is unrecognized ('STATE weird').",
            "Could not locate viewUnified2.so / libtestcmd.so in /proc/152/maps; aborting safely.",
            "mlv2_guard install failed: GUARD_EXIT=1",
            "Post-install hook verification failed: branches do not point to MLv2 shim.",
        )
        assertCode(
            "reload",
            "Hot-reload failed or timed out for A.mod: ('TIMEOUT', 0)",
            "Hot-reload hook verification mismatch for A.mod",
        )
        assertCode("exclusive", "Mutually exclusive mods cannot both be ON: Open Gate 3:2 (Sensor Stage) and Open Gate 3:2")
        assertCode("too_many", "Too many runtime mods enabled (13 > 12).")
        assertCode(
            "wrong_model",
            "Catalog target 'ilce_6400' does not match connected camera ILCE-6400A ('ilce_6400a'). Switch target profile first.",
            "Mod Loader v2 runtime mods are not qualified for ILCE-7M3 ('ilce_7m3'); disable runtime mods to apply PMCA tweaks only.",
        )
        assertCode(
            "no_loader",
            "No Mod Loader v2 build in this app.",
            "No verified Mod Loader v2 build (core.bin, mlv2.req, mlv2_guard_arm) available.",
            "Mod Loader v2 build target 'ilce_6400' does not match catalog target 'ilce_6400a'.",
            "Missing Mod Loader v2 file(s): core.bin",
            "Mod Loader v2 release files: core.bin missing",
        )
        assertCode(
            "loader_not_published",
            "Install from the computer for now: no Mod Loader v2 build is published for the ILCE-6400A (the Mod Manager " +
                "needs one built locally, --target ilce_6400a), and its firmware is not read over USB, so the phone cannot " +
                "confirm it.",
        )
        assertCode(
            "file_check",
            "SHA-256 mismatch on OpenGate32.mod before upload.",
            "core.bin SHA-256 does not match build.json",
            "SMOD v2 code bytes fail FNV-1a checksum",
            "Invalid SMOD magic 0x00000000",
        )
        assertCode(
            "no_camera",
            "No Sony camera detected in USB Mass Storage mode.",
            "Expected one existing MSC/MTP camera; found 0. No mode switch attempted.",
            "No Sony camera on USB.",
        )
        assertCode(
            "unsupported",
            "ILCE-7M3 is not yet qualified for automated installation. Export a read-only Onboarding Bundle from Tools & Setup instead.",
            "The Mod Manager has no mods for ILCE-7M3 firmware 3.01 (its catalog covers ILCE-6400 firmware 2.00). Nothing was written.",
        )
        assertCode("usb_mode", "The camera is in PC Remote or MTP mode. Set Menu > USB Connection to Mass Storage.")
        assertCode(ModsErrors.GENERIC, "Something nobody wrote yet", "")
        assertEquals(listOf("not_read", "generic"), ModsErrors.codes(listOf("Detect the camera first.", "x")))
        assertEquals(emptyList<String>(), ModsErrors.codes(null))
    }

    @Test
    fun aRefusedCustomModHasItsCode() {
        assertEquals("not_mod", ModsErrors.importCode("Ignored photo.jpg: only .mod binaries are supported."))
        assertEquals("reserved", ModsErrors.importCode("Filename 'MenuTouchFull.mod' is reserved by a built-in mod"))
        assertEquals("name", ModsErrors.importCode("Mod filename 'Foo.MOD' must be ASCII alphanumeric/._- and end with .mod"))
        assertEquals("computer_only", ModsErrors.importCode(CustomModStore.COMPUTER_ONLY_REASON))
        assertEquals("no_picker", ModsErrors.importCode(ModsErrors.NO_PICKER))
        assertEquals("invalid", ModsErrors.importCode("Invalid SMOD magic 0x12345678"))
        assertEquals("invalid", ModsErrors.importCode("SMOD v2 code bytes fail FNV-1a checksum"))
    }
}
