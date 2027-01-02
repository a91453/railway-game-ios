// Decision 1986: this lint check comes with MapLibre's own Timber, and asks an app
// that logs with Timber not to mix in Log. The app plants no Timber tree, so a
// line sent there would be lost.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.content.Context
import android.os.SystemClock
import android.util.Log
import android.view.Choreographer
import android.view.Surface
import android.view.TextureView
import com.google.android.filament.Box
import com.google.android.filament.Camera
import com.google.android.filament.ColorGrading
import com.google.android.filament.Engine
import com.google.android.filament.EntityManager
import com.google.android.filament.Filament
import com.google.android.filament.IndexBuffer
import com.google.android.filament.Material
import com.google.android.filament.MaterialInstance
import com.google.android.filament.RenderableManager
import com.google.android.filament.Renderer
import com.google.android.filament.Scene
import com.google.android.filament.SwapChain
import com.google.android.filament.ToneMapper
import com.google.android.filament.VertexBuffer
import com.google.android.filament.View
import com.google.android.filament.Viewport
import com.google.android.filament.android.DisplayHelper
import com.google.android.filament.android.UiHelper
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.pow

/** What `Android/materials/map3d_cutaway.mat` and [StationCutawayRenderer] agree on (`FilamentShaderContractTest`). */
internal object CutawayShaderContract {
    const val MATERIAL_PATH = "materials/map3d_cutaway.filamat"
    const val CLIP_PLANE = "clipPlane"

    /** The plane that cuts nothing: `dot((0, 0, 0, 1), (p, 1))` is 1 everywhere. */
    val NO_CUT = floatArrayOf(0f, 0f, 0f, 1f)
}

/** The view's background, the walk and its light, as 0xRRGGBB. */
data class CutawayColours(val background: Int, val route: Int, val light: Int)

/**
 * Decision 1853: draws the station cutaway with a Filament engine of its own,
 * while the 3D map's stands still. Each piece's mesh is uploaded once; what
 * the player chooses moves, hides, cuts and orders the entities
 * ([StationCutaway.Plan.drawOrder], [cutawayDrawCommands]). A frame is drawn
 * only when something changed or moves. Main thread only.
 *
 * Throws when neither Vulkan nor OpenGL ES 3.0 can draw it ([create] tries both).
 */
internal class StationCutawayRenderer private constructor(
    context: Context,
    preferOpenGL: Boolean,
    private val plan: StationCutaway.Plan,
    meshes: List<CutawayMeshPiece>,
    private val colours: CutawayColours,
    lowPower: Boolean,
    /** The camera and the station as last drawn, for the labels over the view. */
    private val onDrawn: (CameraOrbitalState, StationCutaway.State) -> Unit,
    private val onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit,
) {
    val surfaceView: TextureView = TextureView(context)

    private val pieces = meshes.map { it.piece }
    private val uiHelper = UiHelper(UiHelper.ContextErrorPolicy.DONT_CHECK)
    private val displayHelper = DisplayHelper(context)
    private val choreographer = Choreographer.getInstance()
    private val probeTracker = GraphicsStartupProbeTracker()

    private val engine: Engine
    private val renderer: Renderer
    private val scene: Scene
    private val view: View
    private val cameraEntity: Int
    private val camera: Camera
    private val colorGrading: ColorGrading
    private val material: Material
    private val instances: Map<CutawayMaterial, MaterialInstance>
    private val routeInstance: MaterialInstance
    private val lightInstance: MaterialInstance
    private var swapChain: SwapChain? = null

    private val vertexBuffers = ArrayList<VertexBuffer>()
    private val indexBuffers = ArrayList<IndexBuffer>()
    private val entities: IntArray
    private val routeEntity: Int
    private val routeVertices: VertexBuffer
    private val routeIndices: IndexBuffer
    private val lightEntity: Int
    private val matrix = FloatArray(16).also { for (i in 0..3) it[i * 5] = 1f }

    private var state = StationCutaway.State()
    private var view3D = CutawayCamera()
    private var width = 1
    private var height = 1

    // The storeys' move: how far apart they are drawn now, and where it goes.
    private var explodeFrom = 0f
    private var explodeShown = 0f
    private var explodeStartNanos = 0L
    private var routeStartNanos = 0L
    private var routeDrawn: Pair<Int?, Float>? = null

    private var dirty = true
    private var running = false
    private var destroyed = false

    private val frameCallback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!running || destroyed) return
            choreographer.postFrameCallback(this)
            drawIfNeeded(frameTimeNanos)
        }
    }

    init {
        Filament.init()
        val created = VulkanFallbackPolicy.createEngineWithFallback(
            preferOpenGL = preferOpenGL,
            onProbeStart = { backend ->
                probeTracker.beginProbe()
                onGraphicsProbeChange(backend)
            },
            onProbeAborted = ::clearActiveProbe,
            onVulkanError = { Log.w(TAG, "Vulkan unavailable, trying OpenGL ES 3.0", it) },
            createVulkan = { Engine.Builder().backend(Engine.Backend.VULKAN).build() },
            createOpenGL = { Engine.Builder().backend(Engine.Backend.OPENGL).build() },
        )
        when (created) {
            is Engine3DCreationResult.Created -> engine = created.engine
            is Engine3DCreationResult.Unavailable -> throw IllegalStateException("no 3D engine", created.openGLError)
        }
        try {
            renderer = engine.createRenderer()
            scene = engine.createScene()
            view = engine.createView()
            cameraEntity = EntityManager.get().create()
            camera = engine.createCamera(cameraEntity)
            view.scene = scene
            view.camera = camera
            view.isShadowingEnabled = false
            view.dithering = View.Dithering.NONE
            // The model is thin glass and rails: samples smooth them, a filter would smear them.
            view.antiAliasing = if (lowPower) View.AntiAliasing.FXAA else View.AntiAliasing.NONE
            view.multiSampleAntiAliasingOptions = View.MultiSampleAntiAliasingOptions().apply {
                enabled = !lowPower
                sampleCount = 4
            }
            // The colours as they are in the model: no film curve over an unlit drawing.
            colorGrading = ColorGrading.Builder().toneMapper(ToneMapper.Linear()).build(engine)
            view.colorGrading = colorGrading
            renderer.clearOptions = renderer.clearOptions.apply {
                clear = true
                val (r, g, b) = linear(colours.background)
                setClearColor(r, g, b, 1.0)
            }

            val payload = Scene3DAsset.loadMaterial(context.assets, CutawayShaderContract.MATERIAL_PATH)
            material = Material.Builder().payload(payload, payload.remaining()).build(engine)
            instances = CutawayMaterial.entries.associateWith { kind ->
                instance(writesDepth = kind == CutawayMaterial.OPAQUE || kind == CutawayMaterial.OPAQUE_CUT)
            }
            // The walk is drawn over everything, uncut.
            routeInstance = instance(writesDepth = false).apply { setDepthCulling(false) }
            lightInstance = instance(writesDepth = false).apply { setDepthCulling(false) }

            entities = IntArray(meshes.size) { index ->
                val mesh = meshes[index]
                val vertices = vertexBuffer(mesh.vertexCount, mesh.vertices)
                val indices = indexBuffer(mesh.indexCount, mesh.indices)
                renderable(vertices, indices, mesh.indexCount, box(mesh.piece.bounds), instances.getValue(CutawayMaterial.OPAQUE))
            }

            val legs = plan.routes.maxOfOrNull { it.waypoints.size - 1 }?.coerceAtLeast(1) ?: 1
            routeVertices = vertexBuffer(legs * CutawayMeshes.LEG_VERTICES, null)
            routeIndices = indexBuffer(legs * CutawayMeshes.LEG_INDICES, CutawayMeshes.legIndices(legs))
            routeEntity = renderable(
                routeVertices, routeIndices, legs * CutawayMeshes.LEG_INDICES,
                Box(0f, 0f, 0f, 400f, 400f, 400f), routeInstance, CutawayPriority.ROUTE, blendOrder = 0,
            )
            val (ball, ballIndices) = CutawayMeshes.ball(LIGHT_RADIUS, colours.light)
            val ballIndexCount = ballIndices.remaining() / 2
            lightEntity = renderable(
                vertexBuffer(ball.remaining() / CutawayMeshes.VERTEX_BYTES, ball), indexBuffer(ballIndexCount, ballIndices),
                ballIndexCount, Box(0f, 0f, 0f, LIGHT_RADIUS, LIGHT_RADIUS, LIGHT_RADIUS), lightInstance,
                CutawayPriority.ROUTE, blendOrder = 1,
            )
            setupSurface()
        } catch (t: Throwable) {
            VulkanFallbackPolicy.abandonFailedScene(destroyEngine = { engine.destroy() }, clearProbe = ::clearActiveProbe)
            throw Scene3DInitException(created.backend, t)
        }
    }

    // region What the screen asks for

    /** Shows the station as [next] has it; with [moved] the storeys go there, else they are there at once. */
    fun show(next: StationCutaway.State, moved: Boolean) {
        if (destroyed || next == state) return
        if (next.route != state.route) routeStartNanos = 0L
        if (next.explode != state.explode || !moved) {
            explodeFrom = explodeShown
            explodeStartNanos = 0L
            if (!moved) explodeShown = next.explode
        }
        state = next
        dirty = true
    }

    fun look(camera: CutawayCamera) {
        if (destroyed || camera == view3D) return
        view3D = camera
        dirty = true
    }

    fun resume() {
        if (destroyed || running) return
        running = true
        dirty = true
        choreographer.postFrameCallback(frameCallback)
    }

    fun pause() {
        running = false
        choreographer.removeFrameCallback(frameCallback)
    }

    // endregion

    private fun drawIfNeeded(frameTimeNanos: Long) {
        val chain = swapChain ?: return
        if (!uiHelper.isReadyToRender) return
        // Android's "remove animations" (and a zero animator scale) is the device's reduced motion.
        val reduceMotion = AndroidMotionPolicy.isReduced
        val moves = explodeShown != state.explode
        val runs = state.route != null && !reduceMotion
        // While the backend is on trial frames go on, so that the trial ends (decision 1814).
        if (!dirty && !moves && !runs && !probeTracker.isActive) return

        if (moves) {
            if (explodeStartNanos == 0L) explodeStartNanos = frameTimeNanos
            explodeShown = StationCutaway.explodeAt(
                (frameTimeNanos - explodeStartNanos) / 1e9, explodeFrom, state.explode, reduceMotion,
            )
        }
        val shown = state.exploded(explodeShown)
        if (dirty || moves) {
            place(shown)
            placeCamera()
        }
        placeRoute(shown, frameTimeNanos, reduceMotion)

        if (renderer.beginFrame(chain, frameTimeNanos)) {
            renderer.render(view)
            renderer.endFrame()
            if (dirty || moves) onDrawn(view3D.orbital(width, height), shown)
            dirty = false
            if (probeTracker.onFrameRendered(SystemClock.elapsedRealtime())) onGraphicsProbeChange(null)
        } else {
            // Skipped to keep the pace: the next one draws it.
            dirty = true
        }
    }

    /** Which pieces show, how high, cut or not, and in which order. */
    private fun place(shown: StationCutaway.State) {
        val plane = plan.clipPlane(shown)?.vector ?: CutawayShaderContract.NO_CUT
        for (kind in listOf(CutawayMaterial.OPAQUE_CUT, CutawayMaterial.GLASS_CUT)) {
            instances.getValue(kind).setParameter(CutawayShaderContract.CLIP_PLANE, plane[0], plane[1], plane[2], plane[3])
        }
        val manager = engine.renderableManager
        val transforms = engine.transformManager
        val showing = BooleanArray(entities.size)
        for (command in cutawayDrawCommands(plan.drawOrder(pieces, shown, view3D.eye))) {
            showing[command.piece] = true
            val entity = entities[command.piece]
            val instance = manager.getInstance(entity)
            manager.setMaterialInstanceAt(instance, 0, instances.getValue(command.material))
            manager.setPriority(instance, command.priority)
            manager.setBlendOrderAt(instance, 0, command.blendOrder)
            matrix[12] = 0f
            matrix[13] = command.lift
            matrix[14] = 0f
            transforms.setTransform(transforms.getInstance(entity), matrix)
        }
        for (index in entities.indices) setVisible(entities[index], showing[index])
    }

    private fun placeCamera() {
        val eye = view3D.eye
        val target = view3D.target
        camera.lookAt(
            eye.x.toDouble(), eye.y.toDouble(), eye.z.toDouble(),
            target.x.toDouble(), target.y.toDouble(), target.z.toDouble(),
            0.0, 1.0, 0.0,
        )
    }

    private fun placeRoute(shown: StationCutaway.State, frameTimeNanos: Long, reduceMotion: Boolean) {
        val line = plan.routeLine(shown)
        val drawn = shown.route to shown.explode
        if (routeDrawn != drawn) {
            routeDrawn = drawn
            setVisible(routeEntity, line != null)
            setVisible(lightEntity, line != null)
            if (line != null) {
                val legs = line.points.size - 1
                routeVertices.setBufferAt(engine, 0, CutawayMeshes.legVertices(line, ROUTE_HALF_WIDTH, colours.route))
                val manager = engine.renderableManager
                manager.setGeometryAt(
                    manager.getInstance(routeEntity), 0, RenderableManager.PrimitiveType.TRIANGLES,
                    routeVertices, routeIndices, 0, legs * CutawayMeshes.LEG_INDICES,
                )
            }
        }
        if (line == null) return
        if (routeStartNanos == 0L) routeStartNanos = frameTimeNanos
        val share = StationCutaway.routeShare((frameTimeNanos - routeStartNanos) / 1e9, reduceMotion)
        val at = line.pointAt(share) ?: return
        matrix[12] = at.x
        matrix[13] = at.y
        matrix[14] = at.z
        val transforms = engine.transformManager
        transforms.setTransform(transforms.getInstance(lightEntity), matrix)
    }

    private fun setVisible(entity: Int, visible: Boolean) {
        val manager = engine.renderableManager
        manager.setLayerMask(manager.getInstance(entity), 0xFF, if (visible) 1 else 0)
    }

    // region Making things

    private fun instance(writesDepth: Boolean): MaterialInstance = material.createInstance().apply {
        val (x, y, z, w) = CutawayShaderContract.NO_CUT
        setParameter(CutawayShaderContract.CLIP_PLANE, x, y, z, w)
        setDepthWrite(writesDepth)
    }

    private fun vertexBuffer(count: Int, data: ByteBuffer?): VertexBuffer = VertexBuffer.Builder()
        .bufferCount(1)
        .vertexCount(count)
        .attribute(VertexBuffer.VertexAttribute.POSITION, 0, VertexBuffer.AttributeType.FLOAT3, 0, CutawayMeshes.VERTEX_BYTES)
        .attribute(VertexBuffer.VertexAttribute.COLOR, 0, VertexBuffer.AttributeType.UBYTE4, 12, CutawayMeshes.VERTEX_BYTES)
        .normalized(VertexBuffer.VertexAttribute.COLOR)
        .build(engine)
        .also { buffer ->
            vertexBuffers += buffer
            // Its own position, so that a second try on another backend reads it again.
            data?.let { buffer.setBufferAt(engine, 0, it.duplicate().order(it.order())) }
        }

    private fun indexBuffer(count: Int, data: ByteBuffer): IndexBuffer = IndexBuffer.Builder()
        .indexCount(count)
        .bufferType(IndexBuffer.Builder.IndexType.USHORT)
        .build(engine)
        .also { buffer ->
            indexBuffers += buffer
            buffer.setBuffer(engine, data.duplicate().order(data.order()))
        }

    private fun renderable(
        vertices: VertexBuffer,
        indices: IndexBuffer,
        indexCount: Int,
        bounds: Box,
        instance: MaterialInstance,
        priority: Int = CutawayPriority.OPAQUE,
        blendOrder: Int = 0,
    ): Int {
        val entity = EntityManager.get().create()
        RenderableManager.Builder(1)
            .boundingBox(bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, vertices, indices, 0, indexCount)
            .material(0, instance)
            .priority(priority)
            .blendOrder(0, blendOrder)
            // The order given here, not Filament's by the distance of each box.
            .globalBlendOrderEnabled(0, true)
            // Nothing shows until a frame says so.
            .layerMask(0xFF, 0)
            .castShadows(false)
            .receiveShadows(false)
            .build(engine, entity)
        engine.transformManager.let { if (!it.hasComponent(entity)) it.create(entity) }
        scene.addEntity(entity)
        return entity
    }

    private fun box(bounds: StationCutaway.Bounds): Box {
        val centre = bounds.centre
        val half = (bounds.maximum - bounds.minimum) * 0.5f
        return Box(centre.x, centre.y, centre.z, max(half.x, 0.1f), max(half.y, 0.1f), max(half.z, 0.1f))
    }

    private fun setupSurface() {
        uiHelper.renderCallback = object : UiHelper.RendererCallback {
            override fun onNativeWindowChanged(surface: Surface) {
                if (destroyed) return
                swapChain?.let {
                    engine.destroySwapChain(it)
                    engine.flushAndWait()
                }
                swapChain = engine.createSwapChain(surface, uiHelper.swapChainFlags)
                surfaceView.display?.let { displayHelper.attach(renderer, it) }
                resized(surfaceView.width, surfaceView.height)
            }

            override fun onDetachedFromSurface() {
                if (destroyed) return
                displayHelper.detach()
                swapChain?.let {
                    engine.destroySwapChain(it)
                    engine.flushAndWait()
                }
                swapChain = null
            }

            override fun onResized(width: Int, height: Int) {
                if (destroyed) return
                resized(width, height)
            }
        }
        uiHelper.attachTo(surfaceView)
    }

    private fun resized(newWidth: Int, newHeight: Int) {
        width = max(1, newWidth)
        height = max(1, newHeight)
        view.viewport = Viewport(0, 0, width, height)
        val aspect = width.toDouble() / height
        camera.setProjection(computeAdaptiveVerticalFovDegrees(aspect), aspect, NEAR, FAR, Camera.Fov.VERTICAL)
        dirty = true
    }

    // endregion

    private fun clearActiveProbe() {
        if (probeTracker.cancelActiveProbe()) onGraphicsProbeChange(null)
    }

    fun destroy() {
        if (destroyed) return
        destroyed = true
        pause()
        uiHelper.detach()
        displayHelper.detach()
        for (entity in entities + routeEntity + lightEntity) {
            scene.remove(entity)
            engine.destroyEntity(entity)
            EntityManager.get().destroy(entity)
        }
        vertexBuffers.forEach(engine::destroyVertexBuffer)
        indexBuffers.forEach(engine::destroyIndexBuffer)
        (instances.values + routeInstance + lightInstance).forEach(engine::destroyMaterialInstance)
        engine.destroyMaterial(material)
        engine.destroyColorGrading(colorGrading)
        engine.destroyRenderer(renderer)
        engine.destroyView(view)
        engine.destroyScene(scene)
        engine.destroyCameraComponent(cameraEntity)
        EntityManager.get().destroy(cameraEntity)
        swapChain?.let {
            engine.destroySwapChain(it)
            engine.flushAndWait()
        }
        swapChain = null
        engine.destroy()
        clearActiveProbe()
    }

    companion object {
        private const val TAG = "StationCutaway"
        private const val NEAR = 2.0
        private const val FAR = 3_000.0
        private const val ROUTE_HALF_WIDTH = 0.6f
        private const val LIGHT_RADIUS = 2.4f

        /** The renderer on Vulkan, else on OpenGL ES 3.0; `null` when the device can draw it on neither. */
        fun create(
            context: Context,
            preferOpenGL: Boolean,
            plan: StationCutaway.Plan,
            meshes: List<CutawayMeshPiece>,
            colours: CutawayColours,
            lowPower: Boolean,
            onDrawn: (CameraOrbitalState, StationCutaway.State) -> Unit,
            onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit,
        ): StationCutawayRenderer? = try {
            VulkanFallbackPolicy.createSceneWithFallback(
                preferOpenGL = preferOpenGL,
                onVulkanSceneError = { Log.w(TAG, "The cutaway failed on Vulkan; trying once on OpenGL ES 3.0", it) },
            ) { useOpenGL ->
                StationCutawayRenderer(context, useOpenGL, plan, meshes, colours, lowPower, onDrawn, onGraphicsProbeChange)
            }
        } catch (t: Throwable) {
            Log.e(TAG, "The cutaway cannot be drawn on this device", t)
            null
        }

        private fun linear(rgb: Int): List<Double> = listOf(16, 8, 0).map { shift ->
            val c = (rgb shr shift and 0xFF) / 255.0
            if (c <= 0.04045) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
        }
    }
}
