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
    @Synchronized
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
            val found = res.detections().flatMap { it.categories() }
                .filter { it.categoryName() in wanted && it.score() >= 0.5f }
                .map { it.categoryName() }
                .distinct()
            // only an animal in the picture (dog, goat …) and no clear person: no alert
            val bestAnimal = res.detections().flatMap { it.categories() }.filter { it.categoryName() in animals }.maxOfOrNull { it.score() } ?: 0f
            val bestPerson = res.detections().flatMap { it.categories() }.filter { it.categoryName() == "person" }.maxOfOrNull { it.score() } ?: 0f
            if ("person" in found && found.size == 1 && bestAnimal >= bestPerson) emptyList() else found
        } catch (_: Exception) {
            null
        }
    }

    /** Animals that must never count as a person (COCO names). */
    private val animals = setOf("dog", "cat", "cow", "sheep", "horse", "bird", "bear", "elephant", "zebra", "giraffe")

    private fun iou(a: android.graphics.RectF, b: android.graphics.RectF): Float {
        val l = maxOf(a.left, b.left); val t = maxOf(a.top, b.top)
        val r = minOf(a.right, b.right); val bo = minOf(a.bottom, b.bottom)
        if (r <= l || bo <= t) return 0f
        val inter = (r - l) * (bo - t)
        return inter / (a.width() * a.height() + b.width() * b.height() - inter)
    }

    /**
     * Humans in the picture as boxes (0..1 of the picture). Null = could not check.
     * A box is dropped when the model is not sure it is a person, when the same spot also looks like an
     * animal (dog, goat/sheep, cat, cow …), or when the shape is much wider than tall (an animal lying down).
     */
    @Synchronized
    fun people(jpeg: ByteArray, minScore: Float = 0.5f): List<android.graphics.RectF>? {
        val d = det ?: return null
        return try {
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size, o)
            var sample = 1
            while (o.outWidth / (sample * 2) >= 640) sample *= 2
            val bmp = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size,
                BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
            val w = bmp.width.toFloat(); val h = bmp.height.toFloat()
            val res = d.detect(BitmapImageBuilder(bmp).build())
            bmp.recycle()
            fun box(dt: com.google.mediapipe.tasks.components.containers.Detection) =
                dt.boundingBox().let { android.graphics.RectF(it.left / w, it.top / h, it.right / w, it.bottom / h) }
            val animalBoxes = res.detections().mapNotNull { dt ->
                val c = dt.categories().filter { it.categoryName() in animals }.maxByOrNull { it.score() } ?: return@mapNotNull null
                box(dt) to c.score()
            }
            res.detections().mapNotNull { dt ->
                val p = dt.categories().firstOrNull { it.categoryName() == "person" } ?: return@mapNotNull null
                if (p.score() < minScore) return@mapNotNull null
                val b = box(dt)
                // real shape in pixels: a standing or walking person is taller than wide
                val ratio = (b.height() * h) / (b.width() * w).coerceAtLeast(1f)
                if (ratio < 0.9f) return@mapNotNull null
                // the same spot also looks like an animal with about the same certainty: not a person
                if (animalBoxes.any { (ab, sc) -> iou(ab, b) > 0.4f && sc >= p.score() - 0.1f }) return@mapNotNull null
                b
            }
        } catch (_: Exception) {
            null
        }
    }

    fun close() {
        try { det?.close() } catch (_: Exception) {}
    }
}
