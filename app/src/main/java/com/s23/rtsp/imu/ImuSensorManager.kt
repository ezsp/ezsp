package com.s23.rtsp.imu

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager

data class SensorData(
    val x: Float = 0f,
    val y: Float = 0f,
    val z: Float = 0f,
    val timestamp: Long = 0
)

data class ImuData(
    val accelerometer: SensorData = SensorData(),
    val gyroscope: SensorData = SensorData(),
    val magnetometer: SensorData = SensorData()
)

class ImuSensorManager(
    context: Context,
    private val onDataChanged: (ImuData) -> Unit
) : SensorEventListener {

    private val sensorManager: SensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as SensorManager

    private val accelerometer: Sensor? =
        sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

    private val gyroscope: Sensor? =
        sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)

    private val magnetometer: Sensor? =
        sensorManager.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)

    private var currentData = ImuData()

    fun start() {
        accelerometer?.let {
            sensorManager.registerListener(
                this,
                it,
                SensorManager.SENSOR_DELAY_UI
            )
        }

        gyroscope?.let {
            sensorManager.registerListener(
                this,
                it,
                SensorManager.SENSOR_DELAY_UI
            )
        }

        magnetometer?.let {
            sensorManager.registerListener(
                this,
                it,
                SensorManager.SENSOR_DELAY_UI
            )
        }
    }

    fun stop() {
        sensorManager.unregisterListener(this)
    }

    fun getCurrentData(): ImuData = currentData

    override fun onSensorChanged(event: SensorEvent) {
        val data = SensorData(
            x = event.values[0],
            y = event.values[1],
            z = event.values[2],
            timestamp = event.timestamp
        )

        currentData = when (event.sensor.type) {
            Sensor.TYPE_ACCELEROMETER -> currentData.copy(accelerometer = data)
            Sensor.TYPE_GYROSCOPE -> currentData.copy(gyroscope = data)
            Sensor.TYPE_MAGNETIC_FIELD -> currentData.copy(magnetometer = data)
            else -> currentData
        }

        onDataChanged(currentData)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        // Not needed for this implementation
    }
}
