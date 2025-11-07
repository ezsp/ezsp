package com.s23.rtsp.imu

import android.util.Log
import kotlinx.coroutines.*
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.PrintWriter
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketException
import java.util.concurrent.CopyOnWriteArrayList

class RtspServer(
    private val port: Int,
    private val cameraManager: CameraManager?
) {
    private var serverSocket: ServerSocket? = null
    private val tag = "RtspServer"
    private var isRunning = false
    private val clients = CopyOnWriteArrayList<RtspClient>()
    private val serverScope = CoroutineScope(Dispatchers.IO + SupervisorJob())

    fun start() {
        if (isRunning) {
            Log.w(tag, "Server already running")
            return
        }

        serverScope.launch {
            try {
                serverSocket = ServerSocket(port)
                isRunning = true
                Log.i(tag, "RTSP Server started on port $port")

                // Set up camera frame callback
                cameraManager?.setFrameCallback { frame, width, height ->
                    broadcastFrame(frame, width, height)
                }

                while (isRunning) {
                    try {
                        val clientSocket = serverSocket?.accept()
                        clientSocket?.let {
                            Log.d(tag, "New client connected: ${it.inetAddress}")
                            handleClient(it)
                        }
                    } catch (e: SocketException) {
                        if (isRunning) {
                            Log.e(tag, "Socket error", e)
                        }
                    }
                }
            } catch (e: Exception) {
                Log.e(tag, "Server error", e)
            }
        }
    }

    fun stop() {
        isRunning = false
        cameraManager?.removeFrameCallback()

        clients.forEach { it.disconnect() }
        clients.clear()

        try {
            serverSocket?.close()
            serverSocket = null
        } catch (e: Exception) {
            Log.e(tag, "Error closing server socket", e)
        }

        serverScope.cancel()
        Log.i(tag, "RTSP Server stopped")
    }

    private fun handleClient(socket: Socket) {
        serverScope.launch {
            val client = RtspClient(socket)
            clients.add(client)

            try {
                val reader = BufferedReader(InputStreamReader(socket.getInputStream()))
                val writer = PrintWriter(socket.getOutputStream(), true)

                while (isRunning && !socket.isClosed) {
                    val request = reader.readLine() ?: break
                    Log.d(tag, "Received: $request")

                    when {
                        request.startsWith("OPTIONS") -> {
                            sendOptionsResponse(writer)
                        }
                        request.startsWith("DESCRIBE") -> {
                            sendDescribeResponse(writer)
                        }
                        request.startsWith("SETUP") -> {
                            sendSetupResponse(writer, client)
                        }
                        request.startsWith("PLAY") -> {
                            sendPlayResponse(writer)
                            client.isPlaying = true
                        }
                        request.startsWith("TEARDOWN") -> {
                            break
                        }
                    }

                    // Read remaining headers
                    while (true) {
                        val line = reader.readLine()
                        if (line.isNullOrEmpty()) break
                    }
                }
            } catch (e: Exception) {
                Log.e(tag, "Error handling client", e)
            } finally {
                client.disconnect()
                clients.remove(client)
            }
        }
    }

    private fun sendOptionsResponse(writer: PrintWriter) {
        writer.println("RTSP/1.0 200 OK")
        writer.println("CSeq: 1")
        writer.println("Public: OPTIONS, DESCRIBE, SETUP, PLAY, TEARDOWN")
        writer.println()
        writer.flush()
    }

    private fun sendDescribeResponse(writer: PrintWriter) {
        val sdp = """
            v=0
            o=- 0 0 IN IP4 127.0.0.1
            s=S23 Camera Stream
            c=IN IP4 0.0.0.0
            t=0 0
            m=video 0 RTP/AVP 96
            a=rtpmap:96 H264/90000
            a=fmtp:96 packetization-mode=1
        """.trimIndent()

        writer.println("RTSP/1.0 200 OK")
        writer.println("CSeq: 2")
        writer.println("Content-Type: application/sdp")
        writer.println("Content-Length: ${sdp.length}")
        writer.println()
        writer.println(sdp)
        writer.flush()
    }

    private fun sendSetupResponse(writer: PrintWriter, client: RtspClient) {
        writer.println("RTSP/1.0 200 OK")
        writer.println("CSeq: 3")
        writer.println("Transport: RTP/AVP;unicast;client_port=8000-8001;server_port=9000-9001")
        writer.println("Session: ${client.sessionId}")
        writer.println()
        writer.flush()
    }

    private fun sendPlayResponse(writer: PrintWriter) {
        writer.println("RTSP/1.0 200 OK")
        writer.println("CSeq: 4")
        writer.println("Range: npt=0.000-")
        writer.println()
        writer.flush()
    }

    private fun broadcastFrame(frame: ByteArray, width: Int, height: Int) {
        clients.forEach { client ->
            if (client.isPlaying) {
                try {
                    client.sendFrame(frame, width, height)
                } catch (e: Exception) {
                    Log.e(tag, "Error sending frame to client", e)
                }
            }
        }
    }

    private inner class RtspClient(private val socket: Socket) {
        val sessionId: String = System.currentTimeMillis().toString()
        var isPlaying = false

        fun sendFrame(frame: ByteArray, width: Int, height: Int) {
            if (!socket.isClosed && socket.isConnected) {
                try {
                    // This is a simplified implementation
                    // In a real RTSP server, you would encode the frame and send RTP packets
                    val outputStream = socket.getOutputStream()
                    outputStream.write(frame)
                    outputStream.flush()
                } catch (e: Exception) {
                    Log.e(tag, "Error sending frame", e)
                }
            }
        }

        fun disconnect() {
            try {
                socket.close()
            } catch (e: Exception) {
                Log.e(tag, "Error closing client socket", e)
            }
        }
    }
}
