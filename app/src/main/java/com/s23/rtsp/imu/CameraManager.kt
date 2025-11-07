package com.s23.rtsp.imu

import android.content.Context
import android.util.Log
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.common.util.concurrent.ListenableFuture
import java.nio.ByteBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class CameraManager(
    private val context: Context,
    private val previewView: PreviewView
) {
    private var cameraProviderFuture: ListenableFuture<ProcessCameraProvider>? = null
    private var cameraProvider: ProcessCameraProvider? = null
    private var imageAnalysis: ImageAnalysis? = null
    private val cameraExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    private var frameCallback: ((ByteArray, Int, Int) -> Unit)? = null
    private val tag = "CameraManager"

    suspend fun startCamera() {
        try {
            cameraProviderFuture = ProcessCameraProvider.getInstance(context)
            cameraProviderFuture?.addListener({
                try {
                    cameraProvider = cameraProviderFuture?.get()
                    bindCameraUseCases()
                } catch (e: Exception) {
                    Log.e(tag, "Failed to get camera provider", e)
                }
            }, ContextCompat.getMainExecutor(context))
        } catch (e: Exception) {
            Log.e(tag, "Failed to start camera", e)
        }
    }

    private fun bindCameraUseCases() {
        val cameraProvider = cameraProvider ?: return

        // Unbind all use cases before rebinding
        cameraProvider.unbindAll()

        // Set up the preview use case
        val preview = Preview.Builder()
            .build()
            .also {
                it.setSurfaceProvider(previewView.surfaceProvider)
            }

        // Set up the image analysis use case for frame capture
        imageAnalysis = ImageAnalysis.Builder()
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .build()
            .also {
                it.setAnalyzer(cameraExecutor) { image ->
                    frameCallback?.let { callback ->
                        try {
                            // Convert ImageProxy to ByteArray
                            val buffer = image.planes[0].buffer
                            val bytes = ByteArray(buffer.remaining())
                            buffer.get(bytes)

                            callback(bytes, image.width, image.height)
                        } catch (e: Exception) {
                            Log.e(tag, "Error processing frame", e)
                        }
                    }
                    image.close()
                }
            }

        // Select back camera as default
        val cameraSelector = CameraSelector.DEFAULT_BACK_CAMERA

        try {
            // Bind use cases to camera
            cameraProvider.bindToLifecycle(
                context as LifecycleOwner,
                cameraSelector,
                preview,
                imageAnalysis
            )

            Log.d(tag, "Camera started successfully")
        } catch (e: Exception) {
            Log.e(tag, "Use case binding failed", e)
        }
    }

    fun setFrameCallback(callback: (ByteArray, Int, Int) -> Unit) {
        frameCallback = callback
    }

    fun removeFrameCallback() {
        frameCallback = null
    }

    fun shutdown() {
        cameraProvider?.unbindAll()
        cameraExecutor.shutdown()
    }

    fun getLatestFrame(): ByteArray? {
        // This would return the latest captured frame
        // In a real implementation, you'd store the latest frame
        return null
    }
}
