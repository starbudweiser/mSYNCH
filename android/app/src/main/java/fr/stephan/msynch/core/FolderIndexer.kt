package fr.stephan.msynch.core

import java.io.File
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.security.MessageDigest

object FolderIndexer {
    const val BLOCK_SIZE = 128 * 1024 // 128 KiB (identique macOS Swift)

    private val defaultIgnored = setOf(".DS_Store", ".Trash", ".msynch-versions", "Thumbs.db")

    fun scanFolder(rootDir: File, previous: List<FileIndexEntry> = emptyList()): List<FileIndexEntry> {
        if (!rootDir.exists() || !rootDir.isDirectory) return emptyList()
        val result = mutableListOf<FileIndexEntry>()
        val prevMap = previous.associateBy { it.relativePath }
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
                    val size = child.length()
                    val mtime = child.lastModified()
                    val cached = prevMap[rel]
                    if (cached != null && cached.size == size && cached.mtimeMs == mtime && !cached.deleted) {
                        result.add(cached)
                    } else {
                        val (hash, blocks) = hashFile(child)
                        result.add(
                            FileIndexEntry(
                                relativePath = rel,
                                size = size,
                                mtimeMs = mtime,
                                deleted = false,
                                sha256 = hash,
                                blockHashes = blocks
                            )
                        )
                    }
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

    fun tempFileFor(rootDir: File, relativePath: String): File {
        val target = File(rootDir, relativePath)
        val parent = target.parentFile
        if (parent != null && !parent.exists()) parent.mkdirs()
        return File(parent, ".${target.name}.msynch.tmp")
    }

    fun writeBlockToTemp(rootDir: File, relativePath: String, blockIndex: Int, bytes: ByteArray) {
        val tmp = tempFileFor(rootDir, relativePath)
        val offset = blockIndex.toLong() * BLOCK_SIZE.toLong()
        RandomAccessFile(tmp, "rw").use { raf ->
            raf.seek(offset)
            raf.write(bytes)
        }
    }

    fun finalizeTempFile(rootDir: File, relativePath: String, expectedSize: Long, mtimeMs: Long): File {
        val target = File(rootDir, relativePath)
        val tmp = tempFileFor(rootDir, relativePath)
        RandomAccessFile(tmp, "rw").use { raf ->
            raf.setLength(expectedSize)
        }
        tmp.setLastModified(mtimeMs)
        if (target.exists()) target.delete()
        if (!tmp.renameTo(target)) {
            tmp.copyTo(target, overwrite = true)
            tmp.delete()
        }
        return target
    }

    fun writeAtomically(rootDir: File, relativePath: String, bytes: ByteArray, mtimeMs: Long): File {
        val target = File(rootDir, relativePath)
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, ".${target.name}.msynch.tmp")
        tmp.writeBytes(bytes)
        tmp.setLastModified(mtimeMs)
        if (target.exists()) target.delete()
        if (!tmp.renameTo(target)) {
            tmp.copyTo(target, overwrite = true)
            tmp.delete()
        }
        return target
    }
}
