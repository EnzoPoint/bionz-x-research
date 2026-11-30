package com.bionz.looklab.mods

import java.io.File
import java.util.Base64

/** The JSON vectors written by tool/gen_mod_vectors.py from the Mac's own Python code. */
object ModVectors {
    @Suppress("UNCHECKED_CAST")
    fun load(name: String): Map<String, Any?> {
        val stream = ModVectors::class.java.getResourceAsStream("/mods/$name")
            ?: error("missing test resource mods/$name (run tool/gen_mod_vectors.py)")
        return MiniJson.parseObject(stream.use { it.readBytes().toString(Charsets.UTF_8) })
    }

    @Suppress("UNCHECKED_CAST")
    fun cases(name: String): List<Map<String, Any?>> = load(name)["cases"] as List<Map<String, Any?>>

    /** A case's file: base64 data plus "pad" zero bytes. */
    fun bytes(case: Map<String, Any?>): ByteArray {
        val data = Base64.getDecoder().decode(case["data"] as String)
        val pad = (case["pad"] as Number).toInt()
        return if (pad == 0) data else data + ByteArray(pad)
    }

    fun case(name: String, case: String): Map<String, Any?> = cases(name).first { it["case"] == case }

    /** The committed manifest; unit tests run in android/app. */
    fun phoneManifest(): String = listOf("../../assets/mods/phone_mods.json", "assets/mods/phone_mods.json")
        .map(::File).first { it.isFile }.readText()
}
