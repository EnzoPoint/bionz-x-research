package com.bionz.looklab.mods

/**
 * JSON the way the Mod Manager's Python writes and reads it, so receipts are
 * byte for byte what json.dumps(obj, indent=2) gives, and so the bundled
 * catalog and the parity fixtures can be read without org.json (absent from
 * JVM unit tests). Objects are LinkedHashMap (key order kept), arrays List,
 * numbers Long or Double, plus String, Boolean and null.
 */
object PyJson {

    /** json.dumps(value, indent=indent) with Python's defaults (ensure_ascii, ", " / ": "). */
    fun dumps(value: Any?, indent: Int? = 2): String = StringBuilder().also { write(it, value, indent, 0) }.toString()

    private fun write(out: StringBuilder, value: Any?, indent: Int?, level: Int) {
        when (value) {
            null -> out.append("null")
            is Boolean -> out.append(if (value) "true" else "false")
            is Int, is Long, is Short, is Byte -> out.append(value.toString())
            is Double -> out.append(pyFloat(value))
            is Float -> out.append(pyFloat(value.toDouble()))
            is String -> quote(out, value)
            is Map<*, *> -> container(out, value.entries.toList(), indent, level, '{', '}') { e ->
                quote(out, e.key.toString())
                out.append(": ")
                write(out, e.value, indent, level + 1)
            }
            is Iterable<*> -> container(out, value.toList(), indent, level, '[', ']') { write(out, it, indent, level + 1) }
            is Array<*> -> write(out, value.toList(), indent, level)
            else -> quote(out, value.toString())
        }
    }

    private fun <T> container(
        out: StringBuilder,
        items: List<T>,
        indent: Int?,
        level: Int,
        open: Char,
        close: Char,
        item: (T) -> Unit,
    ) {
        out.append(open)
        if (items.isEmpty()) {
            out.append(close)
            return
        }
        items.forEachIndexed { i, v ->
            if (i > 0) out.append(if (indent == null) ", " else ",")
            if (indent != null) out.append('\n').append(" ".repeat(indent * (level + 1)))
            item(v)
        }
        if (indent != null) out.append('\n').append(" ".repeat(indent * level))
        out.append(close)
    }

    private fun pyFloat(d: Double): String = when {
        d.isNaN() -> "NaN"
        d.isInfinite() -> if (d > 0) "Infinity" else "-Infinity"
        d == Math.floor(d) && Math.abs(d) < 1e16 -> "%.1f".format(java.util.Locale.ROOT, d)
        else -> d.toString()
    }

    private fun quote(out: StringBuilder, s: String) {
        out.append('"')
        for (c in s) {
            when {
                c == '"' -> out.append("\\\"")
                c == '\\' -> out.append("\\\\")
                c == '\n' -> out.append("\\n")
                c == '\r' -> out.append("\\r")
                c == '\t' -> out.append("\\t")
                c == '\b' -> out.append("\\b")
                c == '\u000C' -> out.append("\\f")
                c.code < 0x20 || c.code > 0x7E -> out.append("\\u%04x".format(c.code))
                else -> out.append(c)
            }
        }
        out.append('"')
    }

    /** json.loads(text). */
    fun loads(text: String): Any? = Parser(text).run {
        val v = value()
        skip()
        require(i == s.length) { "Trailing characters at $i" }
        v
    }

    private class Parser(val s: String) {
        var i = 0

        fun skip() {
            while (i < s.length && s[i].isWhitespace()) i++
        }

        fun value(): Any? {
            skip()
            require(i < s.length) { "Unexpected end of JSON" }
            return when (val c = s[i]) {
                '{' -> obj()
                '[' -> arr()
                '"' -> str()
                't' -> lit("true", true)
                'f' -> lit("false", false)
                'n' -> lit("null", null)
                else -> if (c == '-' || c.isDigit()) num() else error("Unexpected '$c' at $i")
            }
        }

        fun lit(word: String, v: Any?): Any? {
            require(s.startsWith(word, i)) { "Bad literal at $i" }
            i += word.length
            return v
        }

        fun obj(): Map<String, Any?> {
            val m = LinkedHashMap<String, Any?>()
            i++
            skip()
            if (s[i] == '}') return m.also { i++ }
            while (true) {
                skip()
                val k = str()
                skip()
                require(s[i] == ':') { "Expected ':' at $i" }
                i++
                m[k] = value()
                skip()
                if (s[i] == ',') {
                    i++
                    continue
                }
                require(s[i] == '}') { "Expected '}' at $i" }
                i++
                return m
            }
        }

        fun arr(): List<Any?> {
            val l = ArrayList<Any?>()
            i++
            skip()
            if (s[i] == ']') return l.also { i++ }
            while (true) {
                l += value()
                skip()
                if (s[i] == ',') {
                    i++
                    continue
                }
                require(s[i] == ']') { "Expected ']' at $i" }
                i++
                return l
            }
        }

        fun str(): String {
            require(s[i] == '"') { "Expected string at $i" }
            i++
            val b = StringBuilder()
            while (true) {
                val c = s[i++]
                when (c) {
                    '"' -> return b.toString()
                    '\\' -> when (val e = s[i++]) {
                        '"' -> b.append('"')
                        '\\' -> b.append('\\')
                        '/' -> b.append('/')
                        'b' -> b.append('\b')
                        'f' -> b.append('\u000C')
                        'n' -> b.append('\n')
                        'r' -> b.append('\r')
                        't' -> b.append('\t')
                        'u' -> {
                            b.append(s.substring(i, i + 4).toInt(16).toChar())
                            i += 4
                        }
                        else -> error("Bad escape \\$e")
                    }
                    else -> b.append(c)
                }
            }
        }

        fun num(): Any {
            val start = i
            if (s[i] == '-') i++
            while (i < s.length && (s[i].isDigit() || s[i] in ".eE+-")) i++
            val t = s.substring(start, i)
            return if ('.' in t || 'e' in t || 'E' in t) t.toDouble() else t.toLong()
        }
    }
}

/** Small typed views on loaded JSON, for the ports and their tests. */
@Suppress("UNCHECKED_CAST")
internal fun Any?.asMap(): Map<String, Any?> = this as Map<String, Any?>

@Suppress("UNCHECKED_CAST")
internal fun Any?.asList(): List<Any?> = this as List<Any?>

internal fun Any?.asLong(): Long = (this as Number).toLong()

internal fun String.unhex(): ByteArray = ByteArray(length / 2) { substring(it * 2, it * 2 + 2).toInt(16).toByte() }
