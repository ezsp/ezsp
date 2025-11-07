package com.s23.rtsp.imu

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import android.widget.Button
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import java.net.NetworkInterface

class MainActivity : AppCompatActivity() {

    private lateinit var cameraPreview: PreviewView
    private lateinit var btnRtsp: Button
    private lateinit var btnHttp: Button
    private lateinit var rtspStatus: TextView
    private lateinit var httpStatus: TextView
    private lateinit var rtspUrl: TextView
    private lateinit var httpUrl: TextView
    private lateinit var imuData: TextView

    private var cameraManager: CameraManager? = null
    private var rtspServer: RtspServer? = null
    private var httpServer: HttpServer? = null
    private var imuSensorManager: ImuSensorManager? = null

    private var isRtspRunning = false
    private var isHttpRunning = false

    companion object {
        private const val CAMERA_PERMISSION_REQUEST_CODE = 100
        private const val RTSP_PORT = 8554
        private const val HTTP_PORT = 8080
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        initViews()
        checkPermissions()
        setupListeners()
        initImuSensor()
    }

    private fun initViews() {
        cameraPreview = findViewById(R.id.cameraPreview)
        btnRtsp = findViewById(R.id.btnRtsp)
        btnHttp = findViewById(R.id.btnHttp)
        rtspStatus = findViewById(R.id.rtspStatus)
        httpStatus = findViewById(R.id.httpStatus)
        rtspUrl = findViewById(R.id.rtspUrl)
        httpUrl = findViewById(R.id.httpUrl)
        imuData = findViewById(R.id.imuData)
    }

    private fun setupListeners() {
        btnRtsp.setOnClickListener {
            if (isRtspRunning) {
                stopRtsp()
            } else {
                startRtsp()
            }
        }

        btnHttp.setOnClickListener {
            if (isHttpRunning) {
                stopHttp()
            } else {
                startHttp()
            }
        }
    }

    private fun checkPermissions() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
            != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.CAMERA),
                CAMERA_PERMISSION_REQUEST_CODE
            )
        } else {
            initCamera()
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == CAMERA_PERMISSION_REQUEST_CODE) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                initCamera()
            } else {
                Toast.makeText(this, R.string.camera_permission_required, Toast.LENGTH_LONG).show()
            }
        }
    }

    private fun initCamera() {
        cameraManager = CameraManager(this, cameraPreview)
        lifecycleScope.launch {
            cameraManager?.startCamera()
        }
    }

    private fun initImuSensor() {
        imuSensorManager = ImuSensorManager(this) { data ->
            runOnUiThread {
                imuData.text = formatImuData(data)
            }
        }
        imuSensorManager?.start()
    }

    private fun formatImuData(data: ImuData): String {
        return buildString {
            append("Accelerometer:\n")
            append("  X: %.3f m/s²\n".format(data.accelerometer.x))
            append("  Y: %.3f m/s²\n".format(data.accelerometer.y))
            append("  Z: %.3f m/s²\n".format(data.accelerometer.z))
            append("\nGyroscope:\n")
            append("  X: %.3f rad/s\n".format(data.gyroscope.x))
            append("  Y: %.3f rad/s\n".format(data.gyroscope.y))
            append("  Z: %.3f rad/s\n".format(data.gyroscope.z))
            append("\nMagnetometer:\n")
            append("  X: %.3f µT\n".format(data.magnetometer.x))
            append("  Y: %.3f µT\n".format(data.magnetometer.y))
            append("  Z: %.3f µT".format(data.magnetometer.z))
        }
    }

    private fun startRtsp() {
        lifecycleScope.launch {
            try {
                rtspServer = RtspServer(RTSP_PORT, cameraManager)
                rtspServer?.start()
                isRtspRunning = true

                val ipAddress = getIpAddress()
                val url = "rtsp://$ipAddress:$RTSP_PORT/camera"

                rtspStatus.text = "RTSP Status: Running"
                rtspUrl.text = "RTSP URL: $url"
                btnRtsp.text = getString(R.string.stop_rtsp)

                Toast.makeText(this@MainActivity, "RTSP Server started on port $RTSP_PORT", Toast.LENGTH_SHORT).show()
            } catch (e: Exception) {
                Toast.makeText(this@MainActivity, "Failed to start RTSP: ${e.message}", Toast.LENGTH_LONG).show()
            }
        }
    }

    private fun stopRtsp() {
        rtspServer?.stop()
        rtspServer = null
        isRtspRunning = false

        rtspStatus.text = getString(R.string.rtsp_status)
        rtspUrl.text = getString(R.string.rtsp_url)
        btnRtsp.text = getString(R.string.start_rtsp)

        Toast.makeText(this, "RTSP Server stopped", Toast.LENGTH_SHORT).show()
    }

    private fun startHttp() {
        lifecycleScope.launch {
            try {
                httpServer = HttpServer(HTTP_PORT, imuSensorManager)
                httpServer?.start()
                isHttpRunning = true

                val ipAddress = getIpAddress()
                val url = "http://$ipAddress:$HTTP_PORT"

                httpStatus.text = "HTTP Status: Running"
                httpUrl.text = "HTTP URL: $url"
                btnHttp.text = getString(R.string.stop_http)

                Toast.makeText(this@MainActivity, "HTTP Server started on port $HTTP_PORT", Toast.LENGTH_SHORT).show()
            } catch (e: Exception) {
                Toast.makeText(this@MainActivity, "Failed to start HTTP: ${e.message}", Toast.LENGTH_LONG).show()
            }
        }
    }

    private fun stopHttp() {
        httpServer?.stop()
        httpServer = null
        isHttpRunning = false

        httpStatus.text = getString(R.string.http_status)
        httpUrl.text = getString(R.string.http_url)
        btnHttp.text = getString(R.string.start_http)

        Toast.makeText(this, "HTTP Server stopped", Toast.LENGTH_SHORT).show()
    }

    private fun getIpAddress(): String {
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces()
            while (interfaces.hasMoreElements()) {
                val networkInterface = interfaces.nextElement()
                val addresses = networkInterface.inetAddresses
                while (addresses.hasMoreElements()) {
                    val address = addresses.nextElement()
                    if (!address.isLoopbackAddress && address.address.size == 4) {
                        return address.hostAddress ?: "Unknown"
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
        return "Unknown"
    }

    override fun onDestroy() {
        super.onDestroy()
        stopRtsp()
        stopHttp()
        imuSensorManager?.stop()
        cameraManager?.shutdown()
    }
}
