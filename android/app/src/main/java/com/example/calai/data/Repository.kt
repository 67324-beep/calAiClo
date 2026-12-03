package com.example.calai.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.json.Json
import java.io.File

/**
 * All app data in one JSON file (profile, meals, weights) plus meal photos as JPEG files.
 * Small enough to load at start and rewrite on each change; writes are atomic (temp file + rename).
 */
class Repository private constructor(private val dir: File) {
    private val file = File(dir, "data.json")
    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
    }
    private val lock = Any()
    private val _data = MutableStateFlow(load())
    val data: StateFlow<AppData> = _data.asStateFlow()

    val photosDir: File = File(dir, "photos").apply { mkdirs() }

    private fun load(): AppData =
        runCatching { json.decodeFromString(AppData.serializer(), file.readText()) }.getOrDefault(AppData())

    fun update(transform: (AppData) -> AppData) {
        synchronized(lock) {
            val next = transform(_data.value)
            save(next)
            _data.value = next
        }
    }

    private fun save(data: AppData) {
        val tmp = File(dir, "data.json.tmp")
        tmp.writeText(json.encodeToString(AppData.serializer(), data))
        if (!tmp.renameTo(file)) {
            file.delete()
            tmp.renameTo(file)
        }
    }

    /** Must be called off the main thread. Returns the stored file name. */
    fun savePhoto(id: String, jpeg: ByteArray): String {
        val name = "$id.jpg"
        File(photosDir, name).writeBytes(jpeg)
        return name
    }

    fun photo(name: String): File = File(photosDir, name)

    fun deletePhoto(name: String?) {
        if (name != null) File(photosDir, name).delete()
    }

    fun resetAll() {
        synchronized(lock) {
            photosDir.listFiles()?.forEach { it.delete() }
            save(AppData())
            _data.value = AppData()
        }
    }

    companion object {
        @Volatile
        private var instance: Repository? = null

        fun get(context: Context): Repository =
            instance ?: synchronized(this) {
                instance ?: Repository(context.applicationContext.filesDir).also { instance = it }
            }
    }
}
