package com.customcontroller.wireless_controller

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.Surface
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.atan2
import kotlin.math.sqrt

class MainActivity : FlutterActivity() {
    private val storageChannelName = "com.customcontroller/storage"
    private val hapticsChannelName = "com.customcontroller/haptics"
    private val tiltChannelName = "com.customcontroller/tilt_sensor"

    private var sensorManager: SensorManager? = null
    private var sensorListener: SensorEventListener? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val prefs = applicationContext.getSharedPreferences("wireless_controller_prefs", Context.MODE_PRIVATE)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> {
                        val key = call.argument<String>("key")
                        result.success(if (key != null) prefs.getString(key, null) else null)
                    }
                    "write" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key != null && value != null) {
                            prefs.edit().putString(key, value).apply()
                        }
                        result.success(null)
                    }
                    "remove" -> {
                        val key = call.argument<String>("key")
                        if (key != null) {
                            prefs.edit().remove(key).apply()
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, hapticsChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "tick") {
                    triggerShortHaptic()
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, tiltChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    if (events == null) return
                    startTiltSensorStream(events)
                }

                override fun onCancel(arguments: Any?) {
                    stopTiltSensorStream()
                }
            })
    }

    private fun triggerShortHaptic() {
        val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
            vm?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        if (vibrator?.hasVibrator() == true) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(VibrationEffect.createOneShot(14, VibrationEffect.DEFAULT_AMPLITUDE))
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(14)
            }
        }
    }

    private fun startTiltSensorStream(events: EventChannel.EventSink) {
        stopTiltSensorStream()
        val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
        sensorManager = sm

        val rotSensor = sm.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
        val accelSensor = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        val gyroSensor = sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE)

        val rotationMatrix = FloatArray(9)
        val remappedMatrix = FloatArray(9)
        val orientation = FloatArray(3)
        var fusedAngleRad = 0.0
        var lastGyroNs = 0L

        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                val displayRotation = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    display?.rotation ?: Surface.ROTATION_90
                } else {
                    @Suppress("DEPRECATION")
                    (getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.rotation
                }

                if (event.sensor.type == Sensor.TYPE_GAME_ROTATION_VECTOR) {
                    SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
                    when (displayRotation) {
                        Surface.ROTATION_90 ->
                            SensorManager.remapCoordinateSystem(rotationMatrix, SensorManager.AXIS_Y, SensorManager.AXIS_MINUS_X, remappedMatrix)
                        Surface.ROTATION_270 ->
                            SensorManager.remapCoordinateSystem(rotationMatrix, SensorManager.AXIS_MINUS_Y, SensorManager.AXIS_X, remappedMatrix)
                        else ->
                            System.arraycopy(rotationMatrix, 0, remappedMatrix, 0, 9)
                    }
                    SensorManager.getOrientation(remappedMatrix, orientation)
                    // orientation[2] = roll (tilting wheel left/right in landscape)
                    events.success(orientation[2].toDouble())
                } else if (event.sensor.type == Sensor.TYPE_ACCELEROMETER) {
                    val ax = event.values[0].toDouble()
                    val ay = event.values[1].toDouble()
                    val az = event.values[2].toDouble()
                    val accelAngle = when (displayRotation) {
                        Surface.ROTATION_270 -> atan2(-ay, sqrt(ax * ax + az * az))
                        else -> atan2(ay, sqrt(ax * ax + az * az))
                    }
                    fusedAngleRad = 0.92 * fusedAngleRad + 0.08 * accelAngle
                    events.success(fusedAngleRad)
                } else if (event.sensor.type == Sensor.TYPE_GYROSCOPE) {
                    if (lastGyroNs != 0L) {
                        val dt = (event.timestamp - lastGyroNs) * 1e-9
                        if (dt in 0.0..0.1) {
                            val rate = if (displayRotation == Surface.ROTATION_270) -event.values[2] else event.values[2]
                            fusedAngleRad += rate * dt
                        }
                    }
                    lastGyroNs = event.timestamp
                }
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
        }

        sensorListener = listener
        if (rotSensor != null) {
            sm.registerListener(listener, rotSensor, SensorManager.SENSOR_DELAY_GAME)
        } else {
            if (accelSensor != null) sm.registerListener(listener, accelSensor, SensorManager.SENSOR_DELAY_GAME)
            if (gyroSensor != null) sm.registerListener(listener, gyroSensor, SensorManager.SENSOR_DELAY_GAME)
        }
    }

    private fun stopTiltSensorStream() {
        val sm = sensorManager
        val listener = sensorListener
        if (sm != null && listener != null) {
            sm.unregisterListener(listener)
        }
        sensorListener = null
    }

    override fun onPause() {
        super.onPause()
        stopTiltSensorStream()
    }
}
