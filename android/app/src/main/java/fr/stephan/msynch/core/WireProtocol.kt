package fr.stephan.msynch.core

import org.json.JSONArray
import org.json.JSONObject
import java.io.DataInputStream
import java.io.DataOutputStream

enum class WireType(val code: Byte) {
    HELLO(0x01),
    INDEX(0x02),
    REQ_BLOCK(0x03),
    BLOCK_DATA(0x04),
    PING(0x05),
    PONG(0x06),
    PAIR(0x07);

    companion object {
        fun fromCode(b: Byte): WireType? = entries.firstOrNull { it.code == b }
    }
}

data class FileIndexEntry(
    val relativePath: String,
    val size: Long,
    val mtimeMs: Long,
    val deleted: Boolean,
    val sha256: String,
    val blockHashes: List<String>,
    val isDirectory: Boolean = false
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("relativePath", relativePath)
        put("size", size)
        put("mtimeMs", mtimeMs)
        put("deleted", deleted)
        put("sha256", sha256)
        put("blockHashes", JSONArray(blockHashes))
        if (isDirectory) put("isDirectory", true)
    }

    companion object {
        fun fromJson(o: JSONObject): FileIndexEntry {
            val arr = o.optJSONArray("blockHashes") ?: JSONArray()
            val blocks = List(arr.length()) { arr.getString(it) }
            return FileIndexEntry(
                relativePath = o.getString("relativePath"),
                size = o.optLong("size", 0),
                mtimeMs = o.optLong("mtimeMs", 0),
                deleted = o.optBoolean("deleted", false),
                sha256 = o.optString("sha256", ""),
                blockHashes = blocks,
                isDirectory = o.optBoolean("isDirectory", false)
            )
        }
    }
}

object WireProtocol {
    const val VERSION = 2
    const val MAX_FRAME = 16 * 1024 * 1024

    fun writeFrame(out: DataOutputStream, type: WireType, json: JSONObject?) {
        val body = json?.toString()?.toByteArray(Charsets.UTF_8) ?: ByteArray(0)
        synchronized(out) {
            out.writeInt(1 + body.size)
            out.writeByte(type.code.toInt())
            if (body.isNotEmpty()) out.write(body)
            out.flush()
        }
    }

    fun readFrame(input: DataInputStream): Pair<WireType, String>? {
        val len = input.readInt()
        if (len < 1 || len > MAX_FRAME) return null
        val typeByte = input.readByte()
        val payloadLen = len - 1
        val payload = ByteArray(payloadLen)
        if (payloadLen > 0) input.readFully(payload)
        val type = WireType.fromCode(typeByte) ?: return null
        return type to String(payload, Charsets.UTF_8)
    }
}
