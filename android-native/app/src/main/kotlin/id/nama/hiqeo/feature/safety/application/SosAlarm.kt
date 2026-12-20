package id.nama.hiqeo.feature.safety.application

import android.content.Context
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import id.nama.hiqeo.feature.safety.domain.SOS_MORSE_PATTERN
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Senter Morse SOS (tanpa izin CAMERA: `setTorchMode`) dan sirene `assets/audio/sos_siren.wav` di stream alarm.
 * Volume tidak dipaksa maksimal. Pemilik WAJIB memanggil [stop] saat SOS batal dan di `onCleared`; [stop] selalu
 * mematikan senter dan melepas MediaPlayer, aman dipanggil berkali-kali. Semua panggilan dari main thread.
 */
class SosAlarm(private val context: Context) {
    private val camera: CameraManager? = context.getSystemService(CameraManager::class.java)
    private var torchJob: Job? = null
    private var player: MediaPlayer? = null

    /** Null di emulator/perangkat tanpa flash; senter lalu dilewati tanpa galat. */
    private val torchId: String? by lazy {
        try {
            camera?.cameraIdList?.firstOrNull { camera.getCameraCharacteristics(it).get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true }
        } catch (_: CameraAccessException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    val isRunning: Boolean get() = torchJob?.isActive == true || player != null

    fun start(scope: CoroutineScope) {
        if (torchJob?.isActive != true && torchId != null) {
            torchJob = scope.launch {
                try {
                    while (isActive) {
                        for (step in SOS_MORSE_PATTERN) {
                            setTorch(step.on)
                            delay(step.durationMs)
                        }
                    }
                } finally {
                    setTorch(false)
                }
            }
        }
        if (player == null) player = startSiren()
    }

    fun stop() {
        torchJob?.cancel()
        torchJob = null
        setTorch(false)
        player?.let {
            runCatching { it.stop() }
            it.release()
        }
        player = null
    }

    private fun setTorch(on: Boolean) {
        val id = torchId ?: return
        try {
            camera?.setTorchMode(id, on)
        } catch (_: CameraAccessException) {
            // Kamera sedang dipakai aplikasi lain atau dinonaktifkan kebijakan: lewati pulsa ini.
        } catch (_: IllegalArgumentException) {
        }
    }

    private fun startSiren(): MediaPlayer? {
        val player = MediaPlayer()
        return try {
            context.assets.openFd(SIREN_ASSET).use { afd ->
                player.setAudioAttributes(
                    AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build(),
                )
                player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
            }
            player.isLooping = true
            player.prepare()
            player.start()
            player
        } catch (_: IOException) {
            player.release()
            null
        } catch (_: IllegalStateException) {
            player.release()
            null
        }
    }

    private companion object {
        const val SIREN_ASSET = "audio/sos_siren.wav"
    }
}
