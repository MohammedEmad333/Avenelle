package com.mohammedemad333.avenelle

import android.app.Activity
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal class MemoryBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val namespace: String = "memory",
) {
    private val channel = MethodChannel(messenger, "avenelle/$namespace")
    private val io = Executors.newSingleThreadExecutor()
    private val ownerId = Regex("[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}")
    private val limit = 768 * 1024

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val owner = call.argument<String>("owner")
        if (owner == null || !ownerId.matches(owner)) {
            result.error("memory_storage", null, null)
            return
        }
        if (call.method !in setOf("read", "write", "clear")) {
            result.notImplemented()
            return
        }
        io.execute {
            val response = runCatching {
                val file = AtomicFile(File(activity.noBackupFilesDir, "$namespace-$owner.aes"))
                val alias = "avenelle.$namespace.v1.$owner"
                val keys = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                when (call.method) {
                    "read" -> read(file, keys, alias)
                    "write" -> {
                        val clear = call.argument<String>("data")!!.toByteArray(Charsets.UTF_8)
                        require(clear.size <= limit)
                        write(file, keys, alias, clear)
                        null
                    }
                    else -> {
                        file.delete()
                        check(!file.baseFile.exists())
                        keys.deleteEntry(alias)
                        null
                    }
                }
            }
            activity.runOnUiThread {
                response.fold(result::success) { result.error("memory_storage", null, null) }
            }
        }
    }

    private fun read(file: AtomicFile, keys: KeyStore, alias: String): String? {
        val blob = try {
            file.openRead().use { input ->
                val output = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(4096)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    require(output.size() + count <= limit + 28)
                    output.write(buffer, 0, count)
                }
                output.toByteArray()
            }
        } catch (error: java.io.FileNotFoundException) {
            if (!file.baseFile.exists()) return null
            throw error
        }
        require(blob.size in 28..(limit + 28))
        val key = keys.getKey(alias, null) as? SecretKey ?: error("Key unavailable")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, blob.copyOfRange(0, 12)))
        cipher.updateAAD(alias.toByteArray())
        return cipher.doFinal(blob, 12, blob.size - 12).toString(Charsets.UTF_8)
    }

    private fun write(file: AtomicFile, keys: KeyStore, alias: String, clear: ByteArray) {
        val existing = keys.getKey(alias, null) as? SecretKey
        check(existing != null || !file.baseFile.exists())
        val key = existing ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply {
                init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setKeySize(256)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build())
            }.generateKey()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        cipher.updateAAD(alias.toByteArray())
        check(cipher.iv.size == 12)
        val encoded = cipher.iv + cipher.doFinal(clear)
        val stream = file.startWrite()
        try {
            stream.write(encoded)
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        io.shutdown()
    }
}
