package com.s23.rtsp.imu

import com.google.gson.Gson
import fi.iki.elonen.NanoHTTPD

class HttpServer(
    port: Int,
    private val imuSensorManager: ImuSensorManager?
) : NanoHTTPD(port) {

    private val gson = Gson()

    override fun serve(session: IHTTPSession): Response {
        val uri = session.uri

        return when {
            uri == "/" || uri == "/index.html" -> serveIndexPage()
            uri == "/api/imu" -> serveImuData()
            uri == "/api/imu/stream" -> serveImuStream()
            else -> newFixedLengthResponse(Response.Status.NOT_FOUND, MIME_PLAINTEXT, "Not Found")
        }
    }

    private fun serveIndexPage(): Response {
        val html = """
            <!DOCTYPE html>
            <html lang="zh-TW">
            <head>
                <meta charset="UTF-8">
                <meta name="viewport" content="width=device-width, initial-scale=1.0">
                <title>S23 IMU Data</title>
                <style>
                    body {
                        font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif;
                        max-width: 800px;
                        margin: 0 auto;
                        padding: 20px;
                        background-color: #f5f5f5;
                    }
                    h1 {
                        color: #333;
                        text-align: center;
                    }
                    .sensor-container {
                        background-color: white;
                        border-radius: 8px;
                        padding: 20px;
                        margin: 20px 0;
                        box-shadow: 0 2px 4px rgba(0,0,0,0.1);
                    }
                    .sensor-title {
                        font-size: 20px;
                        font-weight: bold;
                        color: #2196F3;
                        margin-bottom: 10px;
                    }
                    .sensor-data {
                        font-family: 'Courier New', monospace;
                        font-size: 16px;
                        line-height: 1.6;
                    }
                    .axis {
                        display: flex;
                        justify-content: space-between;
                        margin: 5px 0;
                    }
                    .axis-label {
                        font-weight: bold;
                        color: #555;
                    }
                    .axis-value {
                        color: #2196F3;
                    }
                    .update-time {
                        text-align: center;
                        color: #888;
                        font-size: 14px;
                        margin-top: 20px;
                    }
                    .status {
                        background-color: #4CAF50;
                        color: white;
                        padding: 10px;
                        border-radius: 4px;
                        text-align: center;
                        margin-bottom: 20px;
                    }
                </style>
            </head>
            <body>
                <h1>S23 IMU 感測器資料</h1>
                <div class="status">✓ 即時更新中</div>

                <div class="sensor-container">
                    <div class="sensor-title">加速度計 (Accelerometer)</div>
                    <div class="sensor-data">
                        <div class="axis">
                            <span class="axis-label">X 軸:</span>
                            <span class="axis-value" id="acc-x">0.000 m/s²</span>
                        </div>
                        <div class="axis">
                            <span class="axis-label">Y 軸:</span>
                            <span class="axis-value" id="acc-y">0.000 m/s²</span>
                        </div>
                        <div class="axis">
                            <span class="axis-label">Z 軸:</span>
                            <span class="axis-value" id="acc-z">0.000 m/s²</span>
                        </div>
                    </div>
                </div>

                <div class="sensor-container">
                    <div class="sensor-title">陀螺儀 (Gyroscope)</div>
                    <div class="sensor-data">
                        <div class="axis">
                            <span class="axis-label">X 軸:</span>
                            <span class="axis-value" id="gyro-x">0.000 rad/s</span>
                        </div>
                        <div class="axis">
                            <span class="axis-label">Y 軸:</span>
                            <span class="axis-value" id="gyro-y">0.000 rad/s</span>
                        </div>
                        <div class="axis">
                            <span class="axis-label">Z 軸:</span>
                            <span class="axis-value" id="gyro-z">0.000 rad/s</span>
                        </div>
                    </div>
                </div>

                <div class="sensor-container">
                    <div class="sensor-title">磁力計 (Magnetometer)</div>
                    <div class="sensor-data">
                        <div class="axis">
                            <span class="axis-label">X 軸:</span>
                            <span class="axis-value" id="mag-x">0.000 µT</span>
                        </div>
                        <div class="axis">
                            <span class="axis-label">Y 軸:</span>
                            <span class="axis-value" id="mag-y">0.000 µT</span>
                        </div>
                        <div class="axis">
                            <span class="axis-label">Z 軸:</span>
                            <span class="axis-value" id="mag-z">0.000 µT</span>
                        </div>
                    </div>
                </div>

                <div class="update-time">最後更新: <span id="update-time">--</span></div>

                <script>
                    function updateData() {
                        fetch('/api/imu')
                            .then(response => response.json())
                            .then(data => {
                                // Update accelerometer
                                document.getElementById('acc-x').textContent = data.accelerometer.x.toFixed(3) + ' m/s²';
                                document.getElementById('acc-y').textContent = data.accelerometer.y.toFixed(3) + ' m/s²';
                                document.getElementById('acc-z').textContent = data.accelerometer.z.toFixed(3) + ' m/s²';

                                // Update gyroscope
                                document.getElementById('gyro-x').textContent = data.gyroscope.x.toFixed(3) + ' rad/s';
                                document.getElementById('gyro-y').textContent = data.gyroscope.y.toFixed(3) + ' rad/s';
                                document.getElementById('gyro-z').textContent = data.gyroscope.z.toFixed(3) + ' rad/s';

                                // Update magnetometer
                                document.getElementById('mag-x').textContent = data.magnetometer.x.toFixed(3) + ' µT';
                                document.getElementById('mag-y').textContent = data.magnetometer.y.toFixed(3) + ' µT';
                                document.getElementById('mag-z').textContent = data.magnetometer.z.toFixed(3) + ' µT';

                                // Update timestamp
                                const now = new Date();
                                document.getElementById('update-time').textContent = now.toLocaleTimeString('zh-TW');
                            })
                            .catch(error => console.error('Error fetching IMU data:', error));
                    }

                    // Update every 100ms
                    setInterval(updateData, 100);
                    updateData();
                </script>
            </body>
            </html>
        """.trimIndent()

        return newFixedLengthResponse(Response.Status.OK, "text/html", html)
    }

    private fun serveImuData(): Response {
        val imuData = imuSensorManager?.getCurrentData() ?: ImuData()
        val json = gson.toJson(imuData)

        val response = newFixedLengthResponse(Response.Status.OK, "application/json", json)
        response.addHeader("Access-Control-Allow-Origin", "*")
        return response
    }

    private fun serveImuStream(): Response {
        // Server-Sent Events for real-time streaming
        val response = newChunkedResponse(Response.Status.OK, "text/event-stream", null)
        response.addHeader("Access-Control-Allow-Origin", "*")
        response.addHeader("Cache-Control", "no-cache")
        return response
    }
}
