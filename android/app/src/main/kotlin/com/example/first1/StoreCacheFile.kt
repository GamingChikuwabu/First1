package com.example.first1

import android.system.Os
import android.system.OsConstants
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.charset.CodingErrorAction
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.nio.file.StandardOpenOption.CREATE
import java.nio.file.StandardOpenOption.TRUNCATE_EXISTING
import java.nio.file.StandardOpenOption.WRITE

internal class StoreCacheFile(private val directory: Path) {
    companion object {
        private const val LIMIT = 65_536
        val corrupt = mapOf("status" to "corrupt", "payload" to null)
        // Activity の再作成時にも旧 Executor の未完了処理と競合させない。
        private val lock = Any()
    }

    private val current = directory.resolve("current.json")
    private val tmp = directory.resolve("current.json.tmp")

    fun read() = synchronized(lock) {
        try {
            Files.deleteIfExists(tmp)
            if (Files.notExists(current)) {
                mapOf("status" to "empty", "payload" to null)
            } else {
                check(Files.size(current) in 1L..LIMIT.toLong())
                val payload = Charsets.UTF_8.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT)
                    .decode(ByteBuffer.wrap(Files.readAllBytes(current))).toString()
                mapOf("status" to "ok", "payload" to payload)
            }
        } catch (_: Exception) {
            delete()
            corrupt
        }
    }

    fun write(payload: String?): String = synchronized(lock) {
        if (payload.isNullOrEmpty()) return "invalid"
        val bytes = payload.toByteArray(Charsets.UTF_8)
        if (bytes.size > LIMIT) return "invalid"
        try {
            Files.createDirectories(directory)
            Files.deleteIfExists(tmp)
            FileChannel.open(tmp, CREATE, TRUNCATE_EXISTING, WRITE).use { channel ->
                val buffer = ByteBuffer.wrap(bytes)
                while (buffer.hasRemaining()) check(channel.write(buffer) > 0)
                channel.force(true)
            }
            check(Files.readAllBytes(tmp).contentEquals(bytes))
            try {
                Files.move(tmp, current, ATOMIC_MOVE, REPLACE_EXISTING)
            } catch (_: AtomicMoveNotSupportedException) {
                Files.move(tmp, current, REPLACE_EXISTING)
                check(Files.readAllBytes(current).contentEquals(bytes))
            }
            syncDirectory()
            "saved"
        } catch (_: Exception) {
            delete()
            "ioError"
        }
    }

    fun delete(): String = synchronized(lock) {
        try {
            if (Files.notExists(directory)) return "deleted"
            // 一方が失敗しても他方の削除とディレクトリ同期を試みる。
            val tmpRemoved = runCatching { Files.deleteIfExists(tmp) }.isSuccess
            val currentRemoved = runCatching { Files.deleteIfExists(current) }.isSuccess
            syncDirectory()
            if (tmpRemoved && currentRemoved && Files.notExists(tmp) && Files.notExists(current)) {
                "deleted"
            } else "ioError"
        } catch (_: Exception) {
            "ioError"
        }
    }

    private fun syncDirectory() {
        val fd = Os.open(directory.toString(), OsConstants.O_RDONLY, 0)
        try {
            Os.fsync(fd)
        } finally {
            Os.close(fd)
        }
    }
}
