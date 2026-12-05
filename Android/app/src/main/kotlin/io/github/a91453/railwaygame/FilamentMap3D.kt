package io.github.a91453.railwaygame

import android.content.Context
import android.util.Log
import android.view.Choreographer
import android.view.MotionEvent
import android.view.Surface
import android.view.TextureView
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.android.filament.Box
import com.google.android.filament.Camera
import com.google.android.filament.ColorGrading
import com.google.android.filament.Engine
import com.google.android.filament.EntityManager
import com.google.android.filament.Filament
import com.google.android.filament.IndexBuffer
import com.google.android.filament.IndirectLight
import com.google.android.filament.LightManager
import com.google.android.filament.Material
import com.google.android.filament.MaterialInstance
import com.google.android.filament.RenderableManager
import com.google.android.filament.Renderer
import com.google.android.filament.Scene
import com.google.android.filament.Skybox
import com.google.android.filament.SwapChain
import com.google.android.filament.ToneMapper
import com.google.android.filament.VertexBuffer
import com.google.android.filament.View
import com.google.android.filament.Viewport
import com.google.android.filament.android.DisplayHelper
import com.google.android.filament.android.UiHelper
import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Camera presets for the Taipei 3D Filament view. */
enum class CameraPreset3D {
    TAIPEI,
    TAIPEI_101,
    LIVE_TRAIN,
}

/** Live rendering telemetry reported to the Compose HUD. */
data class Stats3D(
    val backend: String,
    val fps: Int,
    val frameMs: Float,
    val triangles: Int,
)

/**
 * Decision 1184 (Android Spike 3): Google Filament 3D Taipei scene view
 * (Vulkan with automatic OpenGL ES 3.0 fallback), rendering:
 * - Real `GamePresentation` Taipei landmarks (`Map3DTaipeiLandmark`: Taipei
 *   Main Station, Shin Kong Life Tower, North Gate, Presidential Office,
 *   CKS Memorial Hall, Taipei 101, etc.)
 * - Live `GameCoreC` Taipei terrain, elevated concrete viaducts + piers,
 *   rails, station platforms + blue canopies, and low-poly Taipei urban blocks
 * - Real `GamePresentation` studio train models (`Map3DTaoyuanAirport` 1000 &
 *   2000 + `Map3DEMU3000`) moving live on the elevated viaducts every tick.
 */
@Composable
fun FilamentMap3D(
    frame: WorldFrame?,
    sceneMesh: Scene3DMeshData?,
    preset: CameraPreset3D,
    dark: Boolean,
    preferOpenGL: Boolean,
    onRequestCorridor: (Float, Float) -> Unit,
    onStats: (Stats3D) -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val controller = remember(preferOpenGL) {
        FilamentTaipeiController(context, preferOpenGL, onRequestCorridor, onStats)
    }

    LaunchedEffect(controller, frame) {
        controller.updateFrame(frame)
    }
    LaunchedEffect(controller, sceneMesh) {
        if (sceneMesh != null) controller.uploadCorridorMesh(sceneMesh)
    }
    LaunchedEffect(controller, preset) {
        controller.applyPreset(preset)
    }
    LaunchedEffect(controller, dark) {
        controller.setDarkTheme(dark)
    }

    DisposableEffect(lifecycle, controller) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> controller.resume()
                Lifecycle.Event.ON_PAUSE -> controller.pause()
                else -> {}
            }
        }
        lifecycle.addObserver(observer)
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) {
            controller.resume()
        }
        onDispose {
            lifecycle.removeObserver(observer)
            controller.destroy()
        }
    }

    AndroidView(factory = { controller.surfaceView }, modifier = modifier)
}

private class FilamentTaipeiController(
    context: Context,
    preferOpenGL: Boolean,
    private val onRequestCorridor: (Float, Float) -> Unit,
    private val onStats: (Stats3D) -> Unit,
) {
    private class GpuMesh(
        val vertexBuffer: VertexBuffer,
        val indexBuffer: IndexBuffer,
        val bounds: Box,
        val triangles: Int,
    )

    private class ConsistEntities(
        val entities: IntArray,
        val carPitch: Float,
        val isExpress: Boolean,
    )

    val surfaceView: TextureView = TextureView(context)
    private val uiHelper = UiHelper(UiHelper.ContextErrorPolicy.DONT_CHECK)
    private val displayHelper = DisplayHelper(context)
    private val choreographer = Choreographer.getInstance()

    private val engine: Engine
    private val backendLabel: String
    private val renderer: Renderer
    private val scene: Scene
    private val view: View
    private val cameraEntity: Int
    private val camera: Camera
    private var swapChain: SwapChain? = null

    private val material: Material
    private val matCity: MaterialInstance
    private val matTrain: MaterialInstance
    private val skyboxDay: Skybox
    private val skyboxNight: Skybox
    private val indirectLight: IndirectLight
    private val sunEntity: Int
    private val colorGrading: ColorGrading

    private val loadedMeshes = ArrayList<GpuMesh>()
    private var landmarkEntity: Int = 0
    private var landmarkTriangles: Int = 0

    private var corridorEntity: Int = 0
    private var corridorGpuMesh: GpuMesh? = null
    private var corridorTriangles: Int = 0
    private var lastCorridorCenterX: Float = 0f
    private var lastCorridorCenterZ: Float = 0f
    private var requestedCorridorCenterX: Float = 0f
    private var requestedCorridorCenterZ: Float = 0f

    // Train model meshes shared across all live & showcase consists
    private val trainMeshes = HashMap<String, GpuMesh>()
    private val liveConsists = ArrayList<ConsistEntities>()
    private val showcaseConsists = ArrayList<ConsistEntities>()
    private var trainTriangles: Int = 0

    // Camera orbital state (right-handed metres: x east, y up, z south)
    private var targetX = 195.0
    private var targetY = 24.0
    private var targetZ = 125.0
    private var yawDeg = -32.0
    private var pitchDeg = 27.0
    private var distance = 580.0
    private var currentPreset = CameraPreset3D.TAIPEI
    private var trackedTrainIndex = 0
    private var viewportWidth = 1
    private var viewportHeight = 1

    // Touch gesture state
    private var prevX0 = 0f
    private var prevY0 = 0f
    private var prevMidX = 0f
    private var prevMidY = 0f
    private var prevPinchDist = 0f
    private var pointerCount = 0

    @Volatile private var latestFrame: WorldFrame? = null
    private var running = false
    private var destroyed = false
    private var frameCounter = 0
    private var fpsWindowStartNanos = 0L
    private var lastRenderDurationMs = 0f
    private var startWallNanos = System.nanoTime()

    private val frameCallback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!running || destroyed) return
            choreographer.postFrameCallback(this)
            renderFrame(frameTimeNanos)
        }
    }

    init {
        ensureFilamentInitialized()
        val created = createEngine(preferOpenGL)
        engine = created.first
        backendLabel = created.second

        renderer = engine.createRenderer()
        scene = engine.createScene()
        view = engine.createView()
        cameraEntity = EntityManager.get().create()
        camera = engine.createCamera(cameraEntity)
        camera.setExposure(16.0f, 1.0f / 125.0f, 100.0f)

        view.scene = scene
        view.camera = camera
        view.isShadowingEnabled = true
        view.antiAliasing = View.AntiAliasing.FXAA
        view.dithering = View.Dithering.TEMPORAL

        colorGrading = ColorGrading.Builder()
            .toneMapper(ToneMapper.Filmic())
            .build(engine)
        view.colorGrading = colorGrading
        renderer.clearOptions = renderer.clearOptions.apply {
            clear = true
            setClearColor(0.75, 0.86, 0.94, 1.0)
        }

        view.fogOptions = View.FogOptions().apply {
            enabled = true
            distance = 2400f
            cutOffDistance = 18_000f
            maximumOpacity = 0.42f
            height = 140f
            heightFalloff = 0.008f
            density = 0.00009f
            color = floatArrayOf(0.80f, 0.88f, 0.94f)
        }

        // Day & night skyboxes matching Map3DLighting ("F 台灣版＋")
        skyboxDay = Skybox.Builder().color(0.70f, 0.83f, 0.93f, 1.0f).build(engine)
        skyboxNight = Skybox.Builder().color(0.10f, 0.17f, 0.25f, 1.0f).build(engine)
        scene.skybox = skyboxDay

        // Sky-to-ground 2-band Spherical Harmonics ambient light (no KTX needed)
        val sh2 = floatArrayOf(
            // L00: balanced pastel ambient without washing out highlights
            0.66f, 0.72f, 0.80f,
            // L1,-1 (Y): cool blue sky above, warm cream ground bounce below
            0.14f, 0.22f, 0.32f,
            // L1,0 (Z): subtle southerly fill
            0.03f, 0.02f, 0.01f,
            // L1,1 (X): subtle easterly fill
            0.04f, 0.03f, 0.01f,
        )
        indirectLight = IndirectLight.Builder()
            .irradiance(2, sh2)
            .intensity(22_000f)
            .build(engine)
        scene.indirectLight = indirectLight

        // Warm afternoon Taipei sunlight with cascaded soft shadows
        sunEntity = EntityManager.get().create()
        val shadowOpts = LightManager.ShadowOptions().apply {
            mapSize = 2048
            shadowCascades = 3
            stable = true
            shadowFar = 2600f
            constantBias = 0.0012f
            normalBias = 0.8f
        }
        LightManager.Builder(LightManager.Type.SUN)
            .color(1.0f, 0.93f, 0.82f)
            .intensity(78_000f)
            .direction(0.46f, -0.74f, -0.49f)
            .castShadows(true)
            .shadowOptions(shadowOpts)
            .build(engine, sunEntity)
        scene.addEntity(sunEntity)

        // Single vertex-color material matching Map3DShaders.metal
        val matBuf = Scene3DAsset.loadMaterial(context.assets)
        material = Material.Builder().payload(matBuf, matBuf.remaining()).build(engine)
        matCity = material.createInstance().apply {
            setParameter("roughness", 0.88f)
            setParameter("metallic", 0.0f)
            setParameter("reflectance", 0.30f)
        }
        matTrain = material.createInstance().apply {
            setParameter("roughness", 0.42f)
            setParameter("metallic", 0.12f)
            setParameter("reflectance", 0.55f)
        }

        // Load real GamePresentation Taipei landmarks & studio train car models
        loadTaipeiAssetPack(context)
        setupTouchGestures()
        setupSurface()
    }

    private fun loadTaipeiAssetPack(context: Context) {
        val pack = try {
            Scene3DAsset.loadPack(context.assets)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to load taipei_pack.m3da", e)
            return
        }

        pack["taipei_landmarks"]?.let { lm ->
            val gpu = uploadPackedMesh(lm)
            loadedMeshes.add(gpu)
            landmarkTriangles = gpu.triangles
            landmarkEntity = EntityManager.get().create()
            RenderableManager.Builder(1)
                .boundingBox(gpu.bounds)
                .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, gpu.vertexBuffer, gpu.indexBuffer)
                .material(0, matCity)
                .castShadows(true)
                .receiveShadows(true)
                .culling(false)
                .build(engine, landmarkEntity)
            scene.addEntity(landmarkEntity)
        }

        val trainKeys = listOf(
            "tymetro_2000_cab", "tymetro_2000_mid",
            "tymetro_1000_cab", "tymetro_1000_mid",
            "emu3000_cab", "emu3000_mid",
        )
        for (key in trainKeys) {
            pack[key]?.let { m ->
                val gpu = uploadPackedMesh(m)
                loadedMeshes.add(gpu)
                trainMeshes[key] = gpu
            }
        }

        // Pre-create pool of 32 live GameCore Airport MRT 4-car consists + 2 Taipei viaduct showcase consists
        val c2000 = trainMeshes["tymetro_2000_cab"]
        val m2000 = trainMeshes["tymetro_2000_mid"]
        val c1000 = trainMeshes["tymetro_1000_cab"]
        val m1000 = trainMeshes["tymetro_1000_mid"]
        val cEmu = trainMeshes["emu3000_cab"]
        val mEmu = trainMeshes["emu3000_mid"]

        if (c2000 != null && m2000 != null && c1000 != null && m1000 != null) {
            repeat(MAX_LIVE_TRAINS) { i ->
                val express = (i % 3 == 0)
                val cab = if (express) c2000 else c1000
                val mid = if (express) m2000 else m1000
                liveConsists.add(createConsist(cab, mid, cars = 4, carPitch = 20.5f, isExpress = express))
            }
        }
        // Showcase consists gliding along the Taipei Main Station elevated viaduct (z = -58 m, y = 16.2 m)
        if (cEmu != null && mEmu != null) {
            showcaseConsists.add(createConsist(cEmu, mEmu, cars = 6, carPitch = 20.6f, isExpress = true))
        }
        if (c2000 != null && m2000 != null) {
            showcaseConsists.add(createConsist(c2000, m2000, cars = 4, carPitch = 20.5f, isExpress = true))
        }
    }

    private fun createConsist(cab: GpuMesh, mid: GpuMesh, cars: Int, carPitch: Float, isExpress: Boolean): ConsistEntities {
        val tm = engine.transformManager
        val entities = IntArray(cars) { idx ->
            val mesh = if (idx == 0 || idx == cars - 1) cab else mid
            val e = EntityManager.get().create()
            RenderableManager.Builder(1)
                .boundingBox(mesh.bounds)
                .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer)
                .material(0, matTrain)
                .castShadows(true)
                .receiveShadows(true)
                .culling(true)
                .build(engine, e)
            tm.create(e)
            // Start parked far below ground until positioned
            tm.setTransform(tm.getInstance(e), HIDDEN_MATRIX)
            scene.addEntity(e)
            trainTriangles += mesh.triangles
            e
        }
        return ConsistEntities(entities, carPitch, isExpress)
    }

    private fun uploadPackedMesh(mesh: PackedMesh3D): GpuMesh {
        val vb = VertexBuffer.Builder()
            .bufferCount(1)
            .vertexCount(mesh.vertexCount)
            .attribute(VertexBuffer.VertexAttribute.POSITION, 0, VertexBuffer.AttributeType.FLOAT3, 0, 24)
            .attribute(VertexBuffer.VertexAttribute.TANGENTS, 0, VertexBuffer.AttributeType.SHORT4, 12, 24)
            .normalized(VertexBuffer.VertexAttribute.TANGENTS)
            .attribute(VertexBuffer.VertexAttribute.COLOR, 0, VertexBuffer.AttributeType.UBYTE4, 20, 24)
            .normalized(VertexBuffer.VertexAttribute.COLOR)
            .build(engine)
        vb.setBufferAt(engine, 0, mesh.vertices)

        val ib = IndexBuffer.Builder()
            .indexCount(mesh.indexCount)
            .bufferType(IndexBuffer.Builder.IndexType.UINT)
            .build(engine)
        ib.setBuffer(engine, mesh.indices)

        val cx = 0.5f * (mesh.minX + mesh.maxX)
        val cy = 0.5f * (mesh.minY + mesh.maxY)
        val cz = 0.5f * (mesh.minZ + mesh.maxZ)
        val hx = max(1f, 0.5f * (mesh.maxX - mesh.minX))
        val hy = max(1f, 0.5f * (mesh.maxY - mesh.minY))
        val hz = max(1f, 0.5f * (mesh.maxZ - mesh.minZ))
        return GpuMesh(vb, ib, Box(cx, cy, cz, hx, hy, hz), mesh.indexCount / 3)
    }

    fun uploadCorridorMesh(data: Scene3DMeshData) {
        if (destroyed) return
        // Clean up previous corridor mesh if rebuilding around a distant train
        if (corridorEntity != 0) {
            scene.remove(corridorEntity)
            engine.destroyEntity(corridorEntity)
            EntityManager.get().destroy(corridorEntity)
            corridorEntity = 0
        }
        corridorGpuMesh?.let { old ->
            engine.destroyVertexBuffer(old.vertexBuffer)
            engine.destroyIndexBuffer(old.indexBuffer)
            corridorGpuMesh = null
        }

        data.vertices.rewind()
        data.indices.rewind()
        val vb = VertexBuffer.Builder()
            .bufferCount(1)
            .vertexCount(data.vertexCount)
            .attribute(VertexBuffer.VertexAttribute.POSITION, 0, VertexBuffer.AttributeType.FLOAT3, 0, 24)
            .attribute(VertexBuffer.VertexAttribute.TANGENTS, 0, VertexBuffer.AttributeType.SHORT4, 12, 24)
            .normalized(VertexBuffer.VertexAttribute.TANGENTS)
            .attribute(VertexBuffer.VertexAttribute.COLOR, 0, VertexBuffer.AttributeType.UBYTE4, 20, 24)
            .normalized(VertexBuffer.VertexAttribute.COLOR)
            .build(engine)
        vb.setBufferAt(engine, 0, data.vertices)

        val ib = IndexBuffer.Builder()
            .indexCount(data.indexCount)
            .bufferType(IndexBuffer.Builder.IndexType.UINT)
            .build(engine)
        ib.setBuffer(engine, data.indices)

        val bounds = Box(data.centerX, 100f, data.centerZ, 24_000f, 500f, 24_000f)
        val gpu = GpuMesh(vb, ib, bounds, data.indexCount / 3)
        corridorGpuMesh = gpu
        corridorTriangles = gpu.triangles
        lastCorridorCenterX = data.centerX
        lastCorridorCenterZ = data.centerZ

        corridorEntity = EntityManager.get().create()
        RenderableManager.Builder(1)
            .boundingBox(bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, vb, ib)
            .material(0, matCity)
            .castShadows(true)
            .receiveShadows(true)
            .culling(false)
            .build(engine, corridorEntity)
        scene.addEntity(corridorEntity)
        Log.i(TAG, "Uploaded GameCoreC 3D mesh: ${data.vertexCount} verts, ${gpu.triangles} tris (built in ${data.buildNanos / 1_000_000} ms)")
    }

    fun updateFrame(frame: WorldFrame?) {
        latestFrame = frame
    }

    fun applyPreset(preset: CameraPreset3D) {
        currentPreset = preset
        when (preset) {
            CameraPreset3D.TAIPEI -> {
                targetX = 195.0
                targetY = 24.0
                targetZ = 125.0
                yawDeg = -32.0
                pitchDeg = 27.0
                distance = 580.0
                maybeRequestCorridor(0f, 0f)
            }
            CameraPreset3D.TAIPEI_101 -> {
                targetX = 5075.0
                targetY = 145.0
                targetZ = 1640.0
                yawDeg = -46.0
                pitchDeg = 25.0
                distance = 860.0
                maybeRequestCorridor(2500f, 1000f)
            }
            CameraPreset3D.LIVE_TRAIN -> {
                yawDeg = -35.0
                pitchDeg = 24.0
                distance = 220.0
                val frame = latestFrame
                if (frame != null && frame.train3dCount > 0) {
                    // Pick a moving elevated viaduct train (prefer one with state == 1 and y > 25 m)
                    var chosen = 0
                    for (i in 0 until frame.train3dCount) {
                        val base = i * GameCoreNative.TRAIN_3D_STRIDE
                        val y = frame.trains3d[base + 2]
                        val st = frame.trains3d[base + 5].toInt()
                        if ((st and 1) == 1 && y > 25f) {
                            chosen = i
                            break
                        }
                    }
                    trackedTrainIndex = chosen
                    val base = chosen * GameCoreNative.TRAIN_3D_STRIDE
                    val tx = frame.trains3d[base + 1]
                    val ty = frame.trains3d[base + 2]
                    val tz = frame.trains3d[base + 3]
                    targetX = tx.toDouble()
                    targetY = ty.toDouble()
                    targetZ = tz.toDouble()
                    maybeRequestCorridor(tx, tz)
                }
            }
        }
    }

    private fun maybeRequestCorridor(cx: Float, cz: Float) {
        val dx = cx - requestedCorridorCenterX
        val dz = cz - requestedCorridorCenterZ
        if (dx * dx + dz * dz > 2500f * 2500f) {
            requestedCorridorCenterX = cx
            requestedCorridorCenterZ = cz
            onRequestCorridor(cx, cz)
        }
    }

    fun setDarkTheme(dark: Boolean) {
        if (destroyed) return
        scene.skybox = if (dark) skyboxNight else skyboxDay
        view.fogOptions = View.FogOptions().apply {
            enabled = true
            distance = 2400f
            cutOffDistance = 18_000f
            maximumOpacity = 0.42f
            height = 140f
            heightFalloff = 0.008f
            density = 0.00009f
            color = if (dark) floatArrayOf(0.11f, 0.19f, 0.27f) else floatArrayOf(0.80f, 0.88f, 0.94f)
        }
    }

    private fun setupSurface() {
        uiHelper.renderCallback = object : UiHelper.RendererCallback {
            override fun onNativeWindowChanged(surface: Surface) {
                swapChain?.let { engine.destroySwapChain(it) }
                swapChain = engine.createSwapChain(surface, uiHelper.swapChainFlags)
                surfaceView.display?.let { displayHelper.attach(renderer, it) }
                val w = max(1, surfaceView.width)
                val h = max(1, surfaceView.height)
                if (w > 1 && h > 1) onResized(w, h)
                Log.i(TAG, "onNativeWindowChanged: view=${surfaceView.width}x${surfaceView.height}")
            }

            override fun onDetachedFromSurface() {
                displayHelper.detach()
                swapChain?.let {
                    engine.destroySwapChain(it)
                    engine.flushAndWait()
                }
                swapChain = null
            }

            override fun onResized(width: Int, height: Int) {
                viewportWidth = max(1, width)
                viewportHeight = max(1, height)
                view.viewport = Viewport(0, 0, viewportWidth, viewportHeight)
                val aspect = viewportWidth.toDouble() / viewportHeight.toDouble()
                camera.setProjection(42.0, aspect, 4.0, 18_000.0, Camera.Fov.VERTICAL)
                Log.i(TAG, "onResized: ${viewportWidth}x${viewportHeight} aspect=$aspect")
            }
        }
        uiHelper.attachTo(surfaceView)
    }

    private fun setupTouchGestures() {
        surfaceView.setOnTouchListener { _, ev ->
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    pointerCount = 1
                    prevX0 = ev.x
                    prevY0 = ev.y
                }
                MotionEvent.ACTION_POINTER_DOWN -> {
                    pointerCount = ev.pointerCount
                    if (pointerCount >= 2) {
                        prevMidX = 0.5f * (ev.getX(0) + ev.getX(1))
                        prevMidY = 0.5f * (ev.getY(0) + ev.getY(1))
                        prevPinchDist = dist(ev.getX(0), ev.getY(0), ev.getX(1), ev.getY(1))
                    }
                }
                MotionEvent.ACTION_MOVE -> {
                    if (ev.pointerCount == 1 && pointerCount == 1) {
                        val dx = ev.x - prevX0
                        val dy = ev.y - prevY0
                        prevX0 = ev.x
                        prevY0 = ev.y
                        yawDeg = (yawDeg + dx * 0.28) % 360.0
                        pitchDeg = (pitchDeg + dy * 0.24).coerceIn(12.0, 80.0)
                    } else if (ev.pointerCount >= 2) {
                        val midX = 0.5f * (ev.getX(0) + ev.getX(1))
                        val midY = 0.5f * (ev.getY(0) + ev.getY(1))
                        val pinch = dist(ev.getX(0), ev.getY(0), ev.getX(1), ev.getY(1))
                        if (pointerCount >= 2) {
                            if (prevPinchDist > 10f && pinch > 10f) {
                                val factor = prevPinchDist / pinch
                                distance = (distance * factor).coerceIn(110.0, 5200.0)
                            }
                            val panX = midX - prevMidX
                            val panY = midY - prevMidY
                            val scale = distance * 0.0014
                            val rad = Math.toRadians(yawDeg)
                            // Right vector on ground plane and forward vector on ground plane
                            val rightX = cos(rad)
                            val rightZ = sin(rad)
                            val fwdX = -sin(rad)
                            val fwdZ = cos(rad)
                            targetX -= (panX * rightX - panY * fwdX) * scale
                            targetZ -= (panX * rightZ - panY * fwdZ) * scale
                        }
                        prevMidX = midX
                        prevMidY = midY
                        prevPinchDist = pinch
                        pointerCount = ev.pointerCount
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    pointerCount = 0
                }
                MotionEvent.ACTION_POINTER_UP -> {
                    pointerCount = max(0, ev.pointerCount - 1)
                    if (pointerCount == 1) {
                        val remaining = if (ev.actionIndex == 0) 1 else 0
                        prevX0 = ev.getX(remaining)
                        prevY0 = ev.getY(remaining)
                    }
                }
            }
            true
        }
    }

    fun resume() {
        if (destroyed || running) return
        running = true
        fpsWindowStartNanos = System.nanoTime()
        frameCounter = 0
        choreographer.postFrameCallback(frameCallback)
    }

    fun pause() {
        running = false
        choreographer.removeFrameCallback(frameCallback)
    }

    private fun renderFrame(frameTimeNanos: Long) {
        val sc = swapChain ?: return
        if (!uiHelper.isReadyToRender) return

        val cpuStart = System.nanoTime()
        updateTrainsAndCamera(frameTimeNanos)

        val drew = renderer.beginFrame(sc, frameTimeNanos)
        if (drew) {
            renderer.render(view)
            renderer.endFrame()
        }
        val cpuMs = (System.nanoTime() - cpuStart) / 1_000_000f
        lastRenderDurationMs = if (lastRenderDurationMs == 0f) cpuMs else lastRenderDurationMs * 0.85f + cpuMs * 0.15f

        if (drew) frameCounter++
        val elapsed = System.nanoTime() - fpsWindowStartNanos
        if (elapsed >= 500_000_000L) {
            val fps = ((frameCounter * 1_000_000_000L) / elapsed).toInt()
            val totalTris = landmarkTriangles + corridorTriangles + trainTriangles
            onStats(Stats3D(backendLabel, fps, lastRenderDurationMs, totalTris))
            if (fpsWindowStartNanos > 0L) {
                Log.i(TAG, "stats: $backendLabel fps=$fps cpu=${"%.2f".format(lastRenderDurationMs)}ms vp=${viewportWidth}x${viewportHeight} tris=$totalTris drew=$drew")
            }
            frameCounter = 0
            fpsWindowStartNanos = System.nanoTime()
        }
    }

    private fun updateTrainsAndCamera(frameTimeNanos: Long) {
        val tm = engine.transformManager
        val frame = latestFrame

        // 1. Update live GameCore trains on real tracks/viaducts
        val count = min(frame?.train3dCount ?: 0, liveConsists.size)
        for (i in 0 until liveConsists.size) {
            val consist = liveConsists[i]
            if (i < count && frame != null) {
                val base = i * GameCoreNative.TRAIN_3D_STRIDE
                val tx = frame.trains3d[base + 1]
                val ty = frame.trains3d[base + 2]
                val tz = frame.trains3d[base + 3]
                val yaw = frame.trains3d[base + 4]
                val pitch = max(18f, frame.trains3d[base + 7])
                placeConsist(tm, consist, tx, ty, tz, yaw, pitch)
                if (currentPreset == CameraPreset3D.LIVE_TRAIN && i == trackedTrainIndex) {
                    targetX = tx.toDouble()
                    targetY = ty.toDouble()
                    targetZ = tz.toDouble()
                    maybeRequestCorridor(tx, tz)
                }
            } else {
                for (e in consist.entities) {
                    tm.setTransform(tm.getInstance(e), HIDDEN_MATRIX)
                }
            }
        }

        // 2. Smooth showcase studio trains gliding on Taipei Main Station elevated viaduct
        //    (z = -58 +/- 2.2 m, y = 16.2 m) right beside Taipei Main Station & Shin Kong Tower
        val elapsedSec = ((frameTimeNanos - startWallNanos) / 1_000_000_000.0).toFloat()
        if (showcaseConsists.size >= 1) {
            // Westbound TRA EMU3000 (6 cars) gliding past Taipei Main Station
            val xEmu = 320f - ((elapsedSec * 22f) % 1400f)
            placeConsist(tm, showcaseConsists[0], xEmu, 16.2f, -60.2f, PI.toFloat(), 20.6f)
        }
        if (showcaseConsists.size >= 2) {
            // Eastbound Taoyuan Airport MRT 2000 Express (4 cars)
            val xMrt = -60f + ((elapsedSec * 26f) % 1400f)
            placeConsist(tm, showcaseConsists[1], xMrt, 16.2f, -55.8f, 0f, 20.5f)
        }

        // 3. Position orbital camera
        val yawRad = Math.toRadians(yawDeg)
        val pitchRad = Math.toRadians(pitchDeg)
        val horiz = distance * cos(pitchRad)
        val eyeX = targetX - horiz * sin(yawRad)
        val eyeY = targetY + distance * sin(pitchRad)
        val eyeZ = targetZ + horiz * cos(yawRad)
        camera.lookAt(eyeX, eyeY, eyeZ, targetX, targetY, targetZ, 0.0, 1.0, 0.0)
    }

    private fun placeConsist(
        tm: com.google.android.filament.TransformManager,
        consist: ConsistEntities,
        headX: Float, y: Float, headZ: Float,
        yaw: Float, carPitch: Float,
    ) {
        val fwdX = cos(yaw)
        val fwdZ = sin(yaw)
        val cars = consist.entities.size
        for (cIdx in 0 until cars) {
            val offset = -cIdx * carPitch
            val cx = headX + fwdX * offset
            val cz = headZ + fwdZ * offset
            // Flip the rear cab car 180° so tail lamps face backward
            val carYaw = if (cIdx == cars - 1) yaw + PI.toFloat() else yaw
            val cy = cos(carYaw)
            val sy = sin(carYaw)
            // Column-major 4x4: col0 = (cos,0,sin,0), col1 = (0,1,0,0), col2 = (-sin,0,cos,0), col3 = (cx,y,cz,1)
            val mat = floatArrayOf(
                cy, 0f, sy, 0f,
                0f, 1f, 0f, 0f,
                -sy, 0f, cy, 0f,
                cx, y, cz, 1f,
            )
            tm.setTransform(tm.getInstance(consist.entities[cIdx]), mat)
        }
    }

    fun destroy() {
        if (destroyed) return
        destroyed = true
        pause()
        uiHelper.detach()
        displayHelper.detach()

        fun destroyEntityIfAlive(entity: Int) {
            if (entity != 0) {
                scene.remove(entity)
                engine.destroyEntity(entity)
                EntityManager.get().destroy(entity)
            }
        }
        destroyEntityIfAlive(landmarkEntity)
        destroyEntityIfAlive(corridorEntity)
        destroyEntityIfAlive(sunEntity)
        for (consist in liveConsists) {
            for (e in consist.entities) destroyEntityIfAlive(e)
        }
        for (consist in showcaseConsists) {
            for (e in consist.entities) destroyEntityIfAlive(e)
        }
        corridorGpuMesh?.let {
            engine.destroyVertexBuffer(it.vertexBuffer)
            engine.destroyIndexBuffer(it.indexBuffer)
        }
        for (m in loadedMeshes) {
            engine.destroyVertexBuffer(m.vertexBuffer)
            engine.destroyIndexBuffer(m.indexBuffer)
        }
        engine.destroyMaterialInstance(matCity)
        engine.destroyMaterialInstance(matTrain)
        engine.destroyMaterial(material)
        engine.destroySkybox(skyboxDay)
        engine.destroySkybox(skyboxNight)
        engine.destroyIndirectLight(indirectLight)
        engine.destroyColorGrading(colorGrading)
        engine.destroyRenderer(renderer)
        engine.destroyView(view)
        engine.destroyScene(scene)
        engine.destroyCameraComponent(cameraEntity)
        EntityManager.get().destroy(cameraEntity)
        swapChain?.let { engine.destroySwapChain(it) }
        engine.destroy()
    }

    private fun createEngine(preferOpenGL: Boolean): Pair<Engine, String> {
        if (!preferOpenGL) {
            try {
                val vk = Engine.Builder().backend(Engine.Backend.VULKAN).build()
                Log.i(TAG, "Filament initialized with Vulkan backend")
                return vk to "Vulkan"
            } catch (t: Throwable) {
                Log.w(TAG, "Filament Vulkan unavailable, falling back to GLES 3.0", t)
            }
        }
        val gl = Engine.Builder().backend(Engine.Backend.OPENGL).build()
        Log.i(TAG, "Filament initialized with OpenGL ES 3.0 backend")
        return gl to "GLES 3.0"
    }

    private fun dist(x0: Float, y0: Float, x1: Float, y1: Float): Float {
        val dx = x1 - x0
        val dy = y1 - y0
        return sqrt(dx * dx + dy * dy)
    }

    private companion object {
        const val TAG = "FilamentMap3D"
        const val MAX_LIVE_TRAINS = 32
        val HIDDEN_MATRIX = floatArrayOf(
            1f, 0f, 0f, 0f,
            0f, 1f, 0f, 0f,
            0f, 0f, 1f, 0f,
            0f, -5000f, 0f, 1f,
        )

        @Volatile private var initialized = false

        @Synchronized
        fun ensureFilamentInitialized() {
            if (!initialized) {
                Filament.init()
                initialized = true
            }
        }
    }
}
