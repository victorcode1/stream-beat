package com.victorflores.streambeatmusic

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Canal `streambeat/song_recognition` en Android.
 *
 * Por ahora solo lee el titulo que manda la emisora (metadatos ICY). El
 * reconocimiento con Shazam existe solo en iOS; aqui responde "unavailable".
 */
class SongRecognitionChannel(messenger: BinaryMessenger) {
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, "streambeat/song_recognition").setMethodCallHandler { call, result ->
            when (call.method) {
                "readStationTitle" -> {
                    val url = call.argument<String>("url")
                    if (url == null) {
                        result.error("bad_url", "Missing stream URL", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        val title = runCatching { readStationTitle(url) }.getOrNull()
                        main.post { result.success(title) }
                    }
                }
                "cancel" -> result.success(null)
                "recognizeStream", "recognizeMicrophone" ->
                    result.error("unavailable", "Song recognition is iOS only", null)
                else -> result.notImplemented()
            }
        }
    }

    /** Primer `StreamTitle` de la emisora, o `null` si no manda metadatos. */
    private fun readStationTitle(url: String): String? {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = 8_000
        connection.readTimeout = 8_000
        connection.setRequestProperty("Icy-MetaData", "1")
        connection.setRequestProperty("User-Agent", "StreamBeat")
        try {
            val interval = connection.getHeaderField("icy-metaint")?.trim()?.toIntOrNull()
            if (interval == null || interval <= 0) return null
            connection.inputStream.use { input ->
                // Se revisan unos pocos bloques: algunas emisoras mandan el
                // primero vacio.
                repeat(3) {
                    skipFully(input, interval.toLong())
                    val length = input.read() * 16
                    if (length < 0) return null
                    if (length == 0) return@repeat
                    val title = streamTitle(String(readFully(input, length), Charsets.UTF_8))
                    if (title != null) return title
                }
            }
            return null
        } finally {
            connection.disconnect()
        }
    }

    private fun skipFully(input: InputStream, count: Long) {
        var left = count
        while (left > 0) {
            val skipped = input.skip(left)
            if (skipped > 0) {
                left -= skipped
            } else if (input.read() >= 0) {
                left -= 1
            } else {
                return
            }
        }
    }

    private fun readFully(input: InputStream, count: Int): ByteArray {
        val buffer = ByteArray(count)
        var read = 0
        while (read < count) {
            val n = input.read(buffer, read, count - read)
            if (n < 0) break
            read += n
        }
        return buffer.copyOf(read)
    }

    private fun streamTitle(metadata: String): String? {
        val start = metadata.indexOf("StreamTitle='")
        if (start < 0) return null
        val from = start + "StreamTitle='".length
        val end = metadata.indexOf("';", from).let { if (it < 0) metadata.length else it }
        return metadata.substring(from, end).trim().ifEmpty { null }
    }
}
