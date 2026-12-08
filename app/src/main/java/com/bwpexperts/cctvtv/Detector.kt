package com.bwpexperts.cctvtv

import android.content.Context
import android.graphics.BitmapFactory
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.objectdetector.ObjectDetector

/**
 * On-device check of an alert snapshot: is there a person (or a vehicle) in it?
 * Uses the small EfficientDet-Lite0 model (COCO classes). Runs on a background thread.
 */
class Detector(ctx: Context) {

    private val det: ObjectDetector? = try {
        ObjectDetector.createFromOptions(
            ctx,
            ObjectDetector.ObjectDetectorOptions.builder()
                .setBaseOptions(BaseOptions.builder().setModelAssetPath("efficientdet_lite0.tflite").build())
                .setRunningMode(RunningMode.IMAGE)
                .setScoreThreshold(0.35f)
                .setMaxResults(15)
                .build()
        )
    } catch (_: Exception) {
        null
    }

    val available get() = det != null

    /** Returns what was found ("person", "car" ...) or an empty list. Null = could not check. */
    fun find(jpeg: ByteArray, withVehicles: Boolean): List<String>? {
        val d = det ?: return null
        return try {
            // decode at about 640 px wide: enough for the model, fast on a TV
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size, o)
            var sample = 1
            while (o.outWidth / (sample * 2) >= 640) sample *= 2
            val bmp = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size,
                BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
            val res = d.detect(BitmapImageBuilder(bmp).build())
            val wanted = if (withVehicles) setOf("person", "car", "motorcycle", "truck", "bicycle", "bus") else setOf("person")
            res.detections().flatMap { it.categories() }
                .filter { it.categoryName() in wanted && it.score() >= 0.45f }
                .map { it.categoryName() }
                .distinct()
        } catch (_: Exception) {
            null
        }
    }

    fun close() {
        try { det?.close() } catch (_: Exception) {}
    }
}
