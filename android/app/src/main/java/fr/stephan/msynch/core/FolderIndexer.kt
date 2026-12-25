package fr.stephan.msynch.core

import java.io.File
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.nio.file.Files
import java.security.MessageDigest
import java.text.Normalizer

object FolderIndexer {
    const val BLOCK_SIZE = 128 * 1024 // 128 KiB (identique macOS Swift)

    private val defaultIgnored = setOf(".DS_Store", ".Trash", ".msynch-versions", "Thumbs.db", "Icon\r")

    fun normalizeRel(path: String): String =
        Normalizer.normalize(path, Normalizer.Form.NFC)

    fun isSafeRelativePath(relativePath: String): Boolean {
        if (relativePath.isEmpty() || relativePath.startsWith("/")) return false
        val parts = relativePath.split("/")
        return !relativePath.contains('\u0000') &&
            parts.none { it.isEmpty() || it == "." || it == ".." || it.equals(".msynch-versions", ignoreCase = true) }
    }

    /** Vrai si le chemin reste dans le dossier partagé, liens symboliques compris. */
    fun isContained(rootDir: File, relativePath: String): Boolean {
        if (!isSafeRelativePath(relativePath) || !rootDir.isDirectory) return false
        val root = runCatching { rootDir.canonicalFile.toPath() }.getOrNull() ?: return false
        var current = root
        for (part in relativePath.split("/")) {
            current = current.resolve(part)
            if (Files.isSymbolicLink(current)) {
                val target = runCatching { current.toRealPath() }.getOrNull() ?: return false
                if (!target.startsWith(root)) return false
                current = target
            } else if (!Files.exists(current)) {
                return true // le reste sera créé
            }
        }
        return true
    }

    /** Chemin reçu d'un pair : dans le dossier, et jamais un fichier que l'indexation ignore. */
    fun isAcceptedRemotePath(rootDir: File, relativePath: String): Boolean =
        isContained(rootDir, relativePath) && relativePath.split("/").none { shouldIgnoreName(it) }

    private fun requireContained(rootDir: File, relativePath: String) {
        if (!isContained(rootDir, relativePath)) throw SecurityException("Chemin refusé : $relativePath")
    }

    private fun shouldIgnoreName(name: String): Boolean =
        name in defaultIgnored ||
            name.startsWith("._") ||
            name.endsWith(".msynch.tmp") ||
            name.endsWith(".tmp")

    fun scanFolder(rootDir: File, previous: List<FileIndexEntry> = emptyList()): List<FileIndexEntry> {
        if (!rootDir.exists() || !rootDir.isDirectory) return emptyList()
        val result = mutableListOf<FileIndexEntry>()
        val prevMap = previous.associateBy { normalizeRel(it.relativePath) }
        val visitedDirs = HashSet<String>()
        runCatching { rootDir.canonicalPath }.getOrNull()?.let { visitedDirs.add(it) }

        fun walk(dir: File, relPrefix: String) {
            val children = dir.listFiles() ?: return
            for (child in children) {
                val rawName = child.name
                if (shouldIgnoreName(rawName)) continue
                // Un lien qui sort du dossier partagé n'est ni indexé ni suivi
                if (Files.isSymbolicLink(child.toPath())) {
                    val inside = runCatching { child.toPath().toRealPath().startsWith(rootDir.toPath().toRealPath()) }.getOrDefault(false)
                    if (!inside) continue
                }

                val normName = normalizeRel(rawName)
                val rel = if (relPrefix.isEmpty()) normName else "$relPrefix/$normName"

                if (child.isDirectory) {
                    val canon = runCatching { child.canonicalPath }.getOrNull() ?: child.absolutePath
                    if (!visitedDirs.add(canon)) continue
                    result.add(
                        FileIndexEntry(
                            relativePath = rel,
                            size = 0L,
                            mtimeMs = child.lastModified(),
                            deleted = false,
                            sha256 = "",
                            blockHashes = emptyList(),
                            isDirectory = true
                        )
                    )
                    walk(child, rel)
                } else if (child.isFile) {
                    val size = child.length()
                    val mtime = child.lastModified()
                    val cached = prevMap[rel]
                    if (cached != null && !cached.isDirectory && cached.size == size && cached.mtimeMs == mtime && !cached.deleted) {
                        result.add(cached)
                    } else {
                        val hashed = runCatching { hashFile(child) }.getOrNull() ?: continue
                        val (hash, blocks) = hashed
                        result.add(
                            FileIndexEntry(
                                relativePath = rel,
                                size = size,
                                mtimeMs = mtime,
                                deleted = false,
                                sha256 = hash,
                                blockHashes = blocks,
                                isDirectory = false
                            )
                        )
                    }
                }
            }
        }
        walk(rootDir, "")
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

    private fun resolveExistingFile(rootDir: File, relativePath: String): File? {
        if (!isContained(rootDir, relativePath)) return null
        val direct = File(rootDir, relativePath)
        if (direct.exists() && direct.isFile) return direct
        val nfc = File(rootDir, Normalizer.normalize(relativePath, Normalizer.Form.NFC))
        if (nfc.exists() && nfc.isFile && isContained(rootDir, normalizeRel(relativePath))) return nfc
        val nfd = File(rootDir, Normalizer.normalize(relativePath, Normalizer.Form.NFD))
        if (nfd.exists() && nfd.isFile && isContained(rootDir, Normalizer.normalize(relativePath, Normalizer.Form.NFD))) return nfd
        return null
    }

    fun readBlock(rootDir: File, relativePath: String, blockIndex: Int): ByteArray? {
        if (blockIndex < 0) return null
        val file = resolveExistingFile(rootDir, relativePath) ?: return null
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

    fun ensureDirectory(rootDir: File, relativePath: String): Boolean {
        if (!isContained(rootDir, relativePath)) return false
        val dir = File(rootDir, normalizeRel(relativePath))
        return dir.exists() || dir.mkdirs()
    }

    fun tempFileFor(rootDir: File, relativePath: String): File {
        val norm = normalizeRel(relativePath)
        requireContained(rootDir, norm)
        val target = File(rootDir, norm)
        val parent = target.parentFile
        requireContained(rootDir, File(norm).resolveSibling(".${target.name}.msynch.tmp").path)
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
        val norm = normalizeRel(relativePath)
        val target = File(rootDir, norm)
        val tmp = tempFileFor(rootDir, norm)
        RandomAccessFile(tmp, "rw").use { raf ->
            raf.setLength(expectedSize)
        }
        tmp.setLastModified(mtimeMs)
        backupVersion(rootDir, norm)
        if (target.exists()) target.delete()
        if (!tmp.renameTo(target)) {
            tmp.copyTo(target, overwrite = true)
            tmp.delete()
        }
        return target
    }

    fun writeAtomically(rootDir: File, relativePath: String, bytes: ByteArray, mtimeMs: Long): File {
        val norm = normalizeRel(relativePath)
        val tmp = tempFileFor(rootDir, norm)
        val target = File(rootDir, norm)
        tmp.writeBytes(bytes)
        tmp.setLastModified(mtimeMs)
        backupVersion(rootDir, norm)
        if (target.exists()) target.delete()
        if (!tmp.renameTo(target)) {
            tmp.copyTo(target, overwrite = true)
            tmp.delete()
        }
        return target
    }

    /** Copie l'ancienne version dans .msynch-versions/ avant remplacement, comme sur le Mac. */
    private fun backupVersion(rootDir: File, relativePath: String) {
        val source = File(rootDir, relativePath)
        // Un .msynch-versions remplacé par un lien ne doit pas emmener la copie hors du dossier
        if (!source.isFile || Files.isSymbolicLink(File(rootDir, ".msynch-versions").toPath())) return
        val stamp = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH-mm-ss", java.util.Locale.US).format(java.util.Date())
        runCatching { source.copyTo(File(rootDir, ".msynch-versions/$relativePath.$stamp"), overwrite = true) }
    }
}
