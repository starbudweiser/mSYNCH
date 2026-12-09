package fr.stephan.msynch.core

import java.io.File
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.security.MessageDigest

object FolderIndexer {
    const val BLOCK_SIZE = 128 * 1024 // 128 KiB (identique macOS Swift)

    private val defaultIgnored = setOf(".DS_Store", ".Trash", ".msynch-versions", "Thumbs.db")

    fun scanFolder(rootDir: File): List<FileIndexEntry> {
        if (!rootDir.exists() || !rootDir.isDirectory) return emptyList()
        val result = mutableListOf<FileIndexEntry>()
        val rootPath = rootDir.canonicalPath.trimEnd('/') + "/"

        fun walk(dir: File) {
            val children = dir.listFiles() ?: return
            for (child in children) {
                if (child.name in defaultIgnored || child.name.endsWith(".msynch.tmp") || child.name.endsWith(".tmp")) {
                    continue
                }
                if (child.isDirectory) {
                    walk(child)
                } else if (child.isFile) {
                    val canon = child.canonicalPath
                    if (!canon.startsWith(rootPath)) continue
                    val rel = canon.removePrefix(rootPath)
                    val (hash, blocks) = hashFile(child)
                    result.add(
                        FileIndexEntry(
                            relativePath = rel,
                            size = child.length(),
                            mtimeMs = child.lastModified(),
                            deleted = false,
                            sha256 = hash,
                            blockHashes = blocks
                        )
                    )
                }
            }
        }
        walk(rootDir)
        return result.sortedBy { it.relativePath }
    }

    fun hashFile(file: File): Pair<String, List<String>> {
        val whole = MessageDigest.getInstance("SHA-256")
        val blocks = mutableListOf<String>()
        val buf = ByteArray(BLOCK_SIZE)
        FileInputStream(file).use { fis ->
            while (true) {
                val n = fis.read(buf)
                if (n <= 0) break
                whole.update(buf, 0, n)
                val bHash = MessageDigest.getInstance("SHA-256").apply { update(buf, 0, n) }
                    .digest().joinToString("") { "%02x".format(it) }
                blocks.add(bHash)
            }
        }
        val wholeHex = whole.digest().joinToString("") { "%02x".format(it) }
        return wholeHex to blocks
    }

    fun readBlock(rootDir: File, relativePath: String, blockIndex: Int): ByteArray? {
        val file = File(rootDir, relativePath)
        if (!file.exists() || !file.isFile) return null
        val offset = blockIndex.toLong() * BLOCK_SIZE.toLong()
        if (offset >= file.length()) return null
        val toRead = minOf(BLOCK_SIZE.toLong(), file.length() - offset).toInt()
        val out = ByteArray(toRead)
        RandomAccessFile(file, "r").use { raf ->
            raf.seek(offset)
            raf.readFully(out)
        }
        return out
    }

    fun writeAtomically(rootDir: File, relativePath: String, bytes: ByteArray, mtimeMs: Long) {
        val target = File(rootDir, relativePath)
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, ".${target.name}.msynch.tmp")
        tmp.writeBytes(bytes)
        tmp.setLastModified(mtimeMs)
        if (target.exists()) target.delete()
        tmp.renameTo(target)
    }
}
