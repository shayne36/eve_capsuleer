package com.example.eve_capsuleer

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.ByteArrayOutputStream
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// Both Flutter engines share this disposable database. Keep SQL and keystore
// operations off the platform thread and serialize them across the two engines.
internal class EveCache private constructor(context: Context) : SQLiteOpenHelper(
    context, context.cacheDir.resolve("eve-cache-v1.db").absolutePath, null, 1
) {
    companion object {
        private val instanceLock = Any()
        private var instance: EveCache? = null
        private const val CHUNK = 512 * 1024 // Safely below Android's CursorWindow size.
        private const val LIMIT = 128L * 1024 * 1024

        fun attach(context: Context, engine: FlutterEngine) {
            val cache = synchronized(instanceLock) {
                instance ?: EveCache(context.applicationContext).also { instance = it }
            }
            val messenger = engine.dartExecutor.binaryMessenger
            MethodChannel(messenger, "eve_capsuleer/cache", StandardMethodCodec.INSTANCE,
                messenger.makeBackgroundTaskQueue()).setMethodCallHandler { call, result ->
                try {
                    result.success(cache.run(call.method, call.arguments as Map<*, *>))
                } catch (_: Exception) {
                    result.error("cache", "Local cache unavailable.", null)
                }
            }
        }
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE records (id INTEGER PRIMARY KEY, pilot INTEGER, key TEXT, category TEXT, saved INTEGER, expires INTEGER, server INTEGER, pages INTEGER, size INTEGER, UNIQUE(pilot,key))")
        db.execSQL("CREATE TABLE parts (record INTEGER REFERENCES records(id) ON DELETE CASCADE, part INTEGER, data BLOB, PRIMARY KEY(record,part))")
    }

    override fun onConfigure(db: SQLiteDatabase) = db.setForeignKeyConstraintsEnabled(true)
    override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) = Unit

    private val secret: SecretKey by lazy {
        val alias = "eve_capsuleer.cache.v1"
        val keys = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        keys.getKey(alias, null) as? SecretKey ?: KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore"
        ).apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }

    private fun protect(data: ByteArray, pilot: Long, key: String, write: Boolean): ByteArray {
        if (pilot == 0L) return data
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        if (write) cipher.init(Cipher.ENCRYPT_MODE, secret)
        else cipher.init(Cipher.DECRYPT_MODE, secret, GCMParameterSpec(128, data, 0, 12))
        cipher.updateAAD("$pilot/$key".toByteArray())
        return if (write) cipher.iv + cipher.doFinal(data) else cipher.doFinal(data, 12, data.size - 12)
    }

    private var generation = 0L

    @Synchronized
    private fun run(method: String, args: Map<*, *>): Any? {
        val db = writableDatabase
        val pilot = (args["pilot"] as? Number)?.toLong() ?: 0L
        val key = args["key"] as? String ?: ""
        val pair = arrayOf(pilot.toString(), key)
        when (method) {
            "get" -> {
                val miss = mapOf("generation" to generation)
                db.rawQuery("SELECT id,saved,expires,server,pages,size FROM records WHERE pilot=? AND key=?", pair).use { row ->
                    if (!row.moveToFirst()) return miss
                    val bytes = ByteArrayOutputStream(row.getInt(5))
                    db.rawQuery("SELECT data FROM parts WHERE record=? ORDER BY part", arrayOf(row.getString(0))).use { parts ->
                        while (parts.moveToNext()) bytes.write(parts.getBlob(0))
                    }
                    val body = try {
                        require(bytes.size() == row.getInt(5))
                        protect(bytes.toByteArray(), pilot, key, false)
                    } catch (_: Exception) {
                        db.delete("records", "pilot=? AND key=?", pair)
                        return miss
                    }
                    return mapOf("generation" to generation, "data" to body, "saved" to row.getLong(1),
                        "expires" to row.getLong(2), "server" to row.getLong(3), "pages" to row.getInt(4))
                }
            }
            "put" -> {
                if ((args["generation"] as Number).toLong() != generation) return null
                val raw = args["data"] as ByteArray
                if (raw.isEmpty() || raw.size > LIMIT / 2) return null
                val bytes = protect(raw, pilot, key, true)
                db.beginTransaction()
                try {
                    db.execSQL("INSERT OR REPLACE INTO records(pilot,key,category,saved,expires,server,pages,size) VALUES (?,?,?,?,?,?,?,?)",
                        arrayOf(pilot, key, args["category"], args["saved"], args["expires"], args["server"], args["pages"], bytes.size))
                    val id = db.compileStatement("SELECT last_insert_rowid()").use { it.simpleQueryForLong() }
                    for (start in bytes.indices step CHUNK) {
                        db.execSQL("INSERT INTO parts VALUES (?,?,?)",
                            arrayOf(id, start / CHUNK, bytes.copyOfRange(start, minOf(start + CHUNK, bytes.size))))
                    }
                    while (db.compileStatement("SELECT COALESCE(SUM(size),0) FROM records").use { it.simpleQueryForLong() } > LIMIT) {
                        db.execSQL("DELETE FROM records WHERE id IN (SELECT id FROM records ORDER BY saved,id LIMIT MAX(1,(SELECT COUNT(*)/10 FROM records)))")
                    }
                    db.setTransactionSuccessful()
                } finally {
                    db.endTransaction()
                }
            }
            "clear" -> {
                generation++
                if (args.containsKey("key")) db.delete("records","pilot=? AND key=?",pair)
                else if (args.containsKey("pilot")) db.delete("records","pilot=?",arrayOf(pilot.toString()))
                else {
                    db.delete("records",null,null)
                    db.execSQL("VACUUM")
                }
            }
            "stats" -> {
                val rows = mutableListOf<Map<String, Any>>()
                db.rawQuery("SELECT category,SUM(size),MAX(saved) FROM records GROUP BY category ORDER BY category",null).use {
                    while (it.moveToNext()) rows.add(mapOf("category" to it.getString(0), "size" to it.getLong(1), "saved" to it.getLong(2)))
                }
                return rows
            }
            else -> throw IllegalArgumentException()
        }
        return null
    }
}
