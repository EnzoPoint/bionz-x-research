package com.bionz.looklab.mods

/**
 * A small JSON reader that keeps object keys in file order (LinkedHashMap).
 * Android's org.json keeps insertion order but the JVM one used by the unit
 * tests does not, and the Mac's plan_install() lists mods in dict order, so
 * the phone reads its manifest and the test vectors with this instead.
 * Objects become Map<String, Any?>, arrays List<Any?>, numbers Long or
 * Double, plus String, Boolean and null.
 */
object MiniJson {

    fun parse(text: String): Any? = Reader(text).run {
        val value = value()
        skipSpace()
        if (pos != text.length) fail("trailing characters")
        value
    }

    @Suppress("UNCHECKED_CAST")
    fun parseObject(text: String): Map<String, Any?> =
        parse(text) as? Map<String, Any?> ?: throw IllegalArgumentException("JSON object expected")

    private class Reader(val text: String) {
        var pos = 0

        fun fail(why: String): Nothing = throw IllegalArgumentException("Bad JSON at $pos: $why")

        fun skipSpace() {
            while (pos < text.length && text[pos] in " \t\r\n") pos++
        }

        fun value(): Any? {
            skipSpace()
            if (pos >= text.length) fail("end of input")
            return when (val c = text[pos]) {
                '{' -> obj()
                '[' -> array()
                '"' -> string()
                't' -> literal("true", true)
                'f' -> literal("false", false)
                'n' -> literal("null", null)
                else -> if (c == '-' || c.isDigit()) number() else fail("unexpected '$c'")
            }
        }

        fun literal(word: String, value: Any?): Any? {
            if (!text.startsWith(word, pos)) fail("expected $word")
            pos += word.length
            return value
        }

        fun obj(): Map<String, Any?> {
            val out = LinkedHashMap<String, Any?>()
            pos++
            skipSpace()
            if (text.getOrNull(pos) == '}') {
                pos++
                return out
            }
            while (true) {
                skipSpace()
                if (text.getOrNull(pos) != '"') fail("key expected")
                val key = string()
                skipSpace()
                if (text.getOrNull(pos) != ':') fail("':' expected")
                pos++
                out[key] = value()
                skipSpace()
                when (text.getOrNull(pos)) {
                    ',' -> pos++
                    '}' -> {
                        pos++
                        return out
                    }
                    else -> fail("',' or '}' expected")
                }
            }
        }

        fun array(): List<Any?> {
            val out = ArrayList<Any?>()
            pos++
            skipSpace()
            if (text.getOrNull(pos) == ']') {
                pos++
                return out
            }
            while (true) {
                out += value()
                skipSpace()
                when (text.getOrNull(pos)) {
                    ',' -> pos++
                    ']' -> {
                        pos++
                        return out
                    }
                    else -> fail("',' or ']' expected")
                }
            }
        }

        fun string(): String {
            val sb = StringBuilder()
            pos++
            while (true) {
                if (pos >= text.length) fail("unterminated string")
                val c = text[pos++]
                when (c) {
                    '"' -> return sb.toString()
                    '\\' -> {
                        if (pos >= text.length) fail("bad escape")
                        when (val e = text[pos++]) {
                            '"', '\\', '/' -> sb.append(e)
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (pos + 4 > text.length) fail("bad unicode escape")
                                sb.append(text.substring(pos, pos + 4).toInt(16).toChar())
                                pos += 4
                            }
                            else -> fail("bad escape \\$e")
                        }
                    }
                    else -> sb.append(c)
                }
            }
        }

        fun number(): Any {
            val start = pos
            if (text[pos] == '-') pos++
            while (pos < text.length && (text[pos].isDigit() || text[pos] in ".eE+-")) pos++
            val raw = text.substring(start, pos)
            return raw.toLongOrNull() ?: raw.toDoubleOrNull() ?: fail("bad number $raw")
        }
    }
}
