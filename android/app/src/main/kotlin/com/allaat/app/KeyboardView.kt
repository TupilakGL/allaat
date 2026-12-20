package com.allaat.app

import android.annotation.SuppressLint
import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Handler
import android.os.Looper
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import com.allaat.engine.Suggestion

/**
 * The whole keyboard — suggestion strip and keys — as one view that draws
 * everything itself on a Canvas: no view per key, nothing to lay out while
 * typing, so a key press costs one redraw. Keys have the Flat Glass look
 * (the iPhone's FlatGlassFace): a see-through face, a rim that catches the
 * light along the top and bottom, a sheen over the upper half, a 1 dp lip.
 */
@SuppressLint("ViewConstructor")
class KeyboardView(context: Context, private val listener: Listener) : View(context) {

    interface Listener {
        fun onCharacter(text: String)
        fun onBackspace()
        fun onShift()
        fun onSpace()
        fun onEnter()
        fun onPlane(plane: KeyPlane)
        fun onSuggestion(s: Suggestion)
        fun onTouchFeedback(key: Key)
    }

    private val dp = resources.displayMetrics.density
    private val sp = resources.displayMetrics.scaledDensity

    // State the IME sets
    var plane = KeyPlane.LETTERS; set(v) { field = v; layoutKeys(); invalidate() }
    var shifted = false; set(v) { if (field != v) { field = v; invalidate() } }
    var capsLock = false; set(v) { if (field != v) { field = v; invalidate() } }
    var suggestions: List<Suggestion> = emptyList(); set(v) { field = v; invalidate() }
    var enterLabel = "↵"; set(v) { field = v; invalidate() }

    enum class Theme { FLAT_GLASS, KEYCAPS }
    var theme = Theme.FLAT_GLASS; set(v) { if (field != v) { field = v; invalidate() } }

    private val stripH = 44 * dp
    private val rowH = 54 * dp
    private val bottomPad = 6 * dp
    private val keyGapX = 3 * dp
    private val keyGapY = 5 * dp
    private val radius = 6 * dp

    private class Placed(val key: Key, val rect: RectF, val face: RectF)
    private var placed: List<Placed> = emptyList()

    /** Room left at the bottom for Android's navigation bar (the keyboard draws edge to edge). */
    private var navInset = 0

    override fun onApplyWindowInsets(insets: android.view.WindowInsets): android.view.WindowInsets {
        val nav = insets.getInsets(android.view.WindowInsets.Type.navigationBars()).bottom
        if (nav != navInset) { navInset = nav; requestLayout() }
        return insets
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val w = MeasureSpec.getSize(widthMeasureSpec)
        val h = (stripH + 4 * rowH + bottomPad).toInt() + navInset
        setMeasuredDimension(w, h)
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) { layoutKeys() }

    private fun layoutKeys() {
        val w = width.toFloat()
        if (w <= 0) return
        val rows = Layout.rows(plane)
        val unit = w / 10f
        val out = ArrayList<Placed>()
        for ((r, row) in rows.withIndex()) {
            val total = row.sumOf { it.width.toDouble() }.toFloat()
            // rows narrower than ten keys are centred; the bottom row is stretched to fit
            val scale = if (total > 10f) w / (total * unit) else 1f
            var x = (w - total * unit * scale) / 2f
            val top = stripH + r * rowH
            for (k in row) {
                val kw = k.width * unit * scale
                val rect = RectF(x, top, x + kw, top + rowH)
                if (k.action !is Action.Gap) out.add(Placed(k, rect, RectF(rect).apply { inset(keyGapX, keyGapY) }))
                x += kw
            }
        }
        placed = out
    }

    // MARK: - colours

    private val dark get() = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    private val bg get() = when (theme) {
        Theme.KEYCAPS -> if (dark) Color.rgb(28, 28, 30) else Color.rgb(206, 208, 214)
        Theme.FLAT_GLASS -> if (dark) Color.rgb(24, 24, 26) else Color.rgb(222, 224, 230)
    }

    private fun fill(special: Boolean, pressed: Boolean): Int = when {
        pressed -> if (dark) Color.argb(77, 255, 255, 255) else Color.argb(36, 0, 0, 0)
        dark -> Color.argb(if (special) 20 else 40, 255, 255, 255)
        else -> Color.argb(if (special) 70 else 200, 255, 255, 255)
    }

    private val facePaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1f * dp }
    private val outlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1f * dp }
    private val lipPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER; typeface = Typeface.DEFAULT }
    private val stripPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private val sepPaint = Paint().apply { strokeWidth = 1f * dp }
    private val bubblePaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val path = Path()

    // MARK: - drawing

    override fun onDraw(canvas: Canvas) {
        canvas.drawColor(bg)
        drawStrip(canvas)
        for (p in placed) {
            if (theme == Theme.KEYCAPS) drawKeycap(canvas, p, pressT[p.key] ?: 0f)
            else drawKey(canvas, p, pressedKeys.contains(p.key))
        }
        heldAlternates?.let { drawAlternates(canvas, it) } ?: previewKey?.let { drawPreview(canvas, it) }
    }

    private fun drawKey(c: Canvas, p: Placed, pressed: Boolean) {
        val f = p.face
        // lip: the sliver below the key only
        lipPaint.color = Color.argb(if (dark) 90 else 46, 0, 0, 0)
        path.reset()
        path.addRoundRect(RectF(f.left, f.top + 1 * dp, f.right, f.bottom + 1 * dp), radius, radius, Path.Direction.CW)
        c.save(); c.clipOutPathCompat(f); c.drawPath(path, lipPaint); c.restore()

        facePaint.shader = null
        facePaint.color = fill(p.key.isSpecial, pressed)
        c.drawRoundRect(f, radius, radius, facePaint)
        // sheen over the upper half, glow along the lower edge
        facePaint.shader = LinearGradient(0f, f.top, 0f, f.top + f.height() * 0.55f,
            Color.argb(if (dark) 33 else 102, 255, 255, 255), Color.argb(0, 255, 255, 255), Shader.TileMode.CLAMP)
        c.drawRoundRect(f, radius, radius, facePaint)
        facePaint.shader = LinearGradient(0f, f.top + f.height() * 0.7f, 0f, f.bottom,
            Color.argb(0, 255, 255, 255), Color.argb(if (dark) 18 else 56, 255, 255, 255), Shader.TileMode.CLAMP)
        c.drawRoundRect(f, radius, radius, facePaint)
        facePaint.shader = null
        if (!dark) {
            outlinePaint.color = Color.argb(26, 0, 0, 0)
            c.drawRoundRect(f, radius, radius, outlinePaint)
        }
        // the rim: light caught along the top edge, and again below
        val r = RectF(f).apply { inset(0.5f * dp, 0.5f * dp) }
        rimPaint.shader = LinearGradient(0f, f.top, 0f, f.bottom,
            intArrayOf(Color.argb(if (dark) 153 else 255, 255, 255, 255), Color.argb(if (dark) 31 else 115, 255, 255, 255),
                Color.argb(if (dark) 26 else 102, 255, 255, 255), Color.argb(if (dark) 82 else 204, 255, 255, 255)),
            floatArrayOf(0f, 0.35f, 0.75f, 1f), Shader.TileMode.CLAMP)
        c.drawRoundRect(r, radius, radius, rimPaint)

        // label
        val label = labelFor(p.key)
        val big = p.key.isCharacter && label.length == 1
        textPaint.textSize = (if (big) 23 else if (p.key.action is Action.Space) 15 else if (isGlyph(p.key)) 24 else 17) * sp
        textPaint.color = if (p.key.action is Action.Space) (if (dark) Color.argb(140, 255, 255, 255) else Color.argb(140, 0, 0, 0))
                          else if (dark) Color.WHITE else Color.BLACK
        c.drawText(label, f.centerX(), f.centerY() - (textPaint.descent() + textPaint.ascent()) / 2, textPaint)
    }

    /** Enter and shift show a single arrow symbol, which reads small at text size. */
    private fun isGlyph(k: Key) = k.action is Action.Enter || k.action is Action.Shift

    // MARK: - keycaps

    /**
     * A key with thickness: a darker side below the top face and a soft
     * shadow under it. Pressing sinks the top face onto its base (`t` from 0
     * up to 1, animated), so the side disappears as a real key would.
     */
    private val capDepth = 4f * dp
    private val capPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val capText = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }

    private fun drawKeycap(c: Canvas, p: Placed, t: Float) {
        val f = p.face
        val d = capDepth
        val r = 8f * dp
        val accent = p.key.action == Action.Enter
        val special = p.key.isSpecial && !accent
        // shadow, shrinking as the key goes down
        capPaint.shader = null
        capPaint.color = Color.argb(((if (dark) 110 else 50) * (1 - t * 0.7f)).toInt(), 0, 0, 0)
        c.drawRoundRect(RectF(f.left + 0.5f * dp, f.top + d, f.right - 0.5f * dp, f.bottom + 1.5f * dp * (1 - t)), r, r, capPaint)
        // the side of the key
        capPaint.color = when {
            accent -> Color.rgb(0, 82, 178)
            dark -> Color.rgb(38, 38, 41)
            else -> Color.rgb(160, 163, 172)
        }
        c.drawRoundRect(RectF(f.left, f.top + d, f.right, f.bottom), r, r, capPaint)
        // the top face, lowered by t
        val top = RectF(f.left, f.top + d * t, f.right, f.bottom - d + d * t)
        val (c1, c2) = when {
            accent -> Color.rgb(28, 140, 255) to Color.rgb(10, 122, 245)
            dark && special -> Color.rgb(70, 70, 74) to Color.rgb(62, 62, 66)
            dark -> Color.rgb(80, 80, 84) to Color.rgb(70, 70, 74)
            special -> Color.rgb(222, 224, 230) to Color.rgb(212, 214, 220)
            else -> Color.WHITE to Color.rgb(244, 244, 247)
        }
        capPaint.shader = LinearGradient(0f, top.top, 0f, top.bottom, c1, c2, Shader.TileMode.CLAMP)
        c.drawRoundRect(top, r, r, capPaint)
        capPaint.shader = null
        if (t > 0f) {                              // pressed: a touch darker
            capPaint.color = Color.argb((t * (if (dark) 40 else 22)).toInt(), 0, 0, 0)
            c.drawRoundRect(top, r, r, capPaint)
        }
        // a fine highlight along the top edge
        rimPaint.shader = LinearGradient(0f, top.top, 0f, top.top + 6 * dp,
            Color.argb(if (dark) 70 else 200, 255, 255, 255), Color.argb(0, 255, 255, 255), Shader.TileMode.CLAMP)
        c.drawRoundRect(RectF(top).apply { inset(0.5f * dp, 0.5f * dp) }, r, r, rimPaint)

        val label = labelFor(p.key)
        val big = p.key.isCharacter && label.length == 1
        capText.textSize = (if (big) 22 else if (p.key.action is Action.Space) 14 else if (isGlyph(p.key)) 24 else 17) * sp
        capText.typeface = if (big) Typeface.DEFAULT else Typeface.DEFAULT
        capText.color = when {
            accent -> Color.WHITE
            p.key.action is Action.Space -> if (dark) Color.argb(120, 255, 255, 255) else Color.argb(120, 0, 0, 0)
            dark -> Color.rgb(235, 235, 240)
            else -> Color.rgb(20, 20, 22)
        }
        c.drawText(label, top.centerX(), top.centerY() - (capText.descent() + capText.ascent()) / 2, capText)
    }

    // press animation: down quickly, up a little slower
    private val pressT = HashMap<Key, Float>()
    private var ticking = false
    private var lastFrame = 0L
    private val tick = object : Runnable {
        override fun run() {
            val now = System.nanoTime()
            val dt = (now - lastFrame) / 1_000_000f
            lastFrame = now
            var busy = false
            for (k in (pressT.keys + pressedKeys).toSet()) {
                val target = if (pressedKeys.contains(k)) 1f else 0f
                val cur = pressT[k] ?: 0f
                val next = if (target > cur) minOf(1f, cur + dt / 45f) else maxOf(0f, cur - dt / 110f)
                if (next == 0f && target == 0f) pressT.remove(k) else pressT[k] = next
                if (next != target) busy = true
            }
            invalidate()
            if (busy) postOnAnimation(this) else ticking = false
        }
    }
    private fun animatePress() {
        if (theme != Theme.KEYCAPS) return
        if (!ticking) { ticking = true; lastFrame = System.nanoTime(); postOnAnimation(tick) }
    }

    private fun Canvas.clipOutPathCompat(r: RectF) {
        val p = Path(); p.addRoundRect(r, radius, radius, Path.Direction.CW)
        clipOutPath(p)
    }

    private fun labelFor(k: Key): String {
        k.label?.let { return it }
        return when (val a = k.action) {
            is Action.Character -> if ((shifted || capsLock) && plane == KeyPlane.LETTERS) a.text.uppercase() else a.text
            Action.Backspace -> "⌫"
            Action.Shift -> if (capsLock) "⇪" else if (shifted) "⬆\uFE0E" else "⇧"
            Action.Space -> "Kalaallisut"
            Action.Enter -> enterLabel
            is Action.Plane -> ""
            Action.Gap -> ""
        }
    }

    private fun drawStrip(c: Canvas) {
        val shown = suggestions.take(3)
        if (shown.isEmpty()) return
        val w = width / 3f
        sepPaint.color = if (dark) Color.argb(60, 255, 255, 255) else Color.argb(50, 0, 0, 0)
        for (i in 1 until 3) c.drawLine(i * w, stripH * 0.25f, i * w, stripH * 0.75f, sepPaint)
        // Like the system keyboards, a single suggestion sits in the middle.
        val slots = slotsFor(shown.size)
        for ((i, s) in shown.withIndex()) {
            val slot = slots[i]
            if (pressedSlot == slot) {
                bubblePaint.color = if (dark) Color.argb(50, 255, 255, 255) else Color.argb(30, 0, 0, 0)
                c.drawRoundRect(RectF(slot * w + 4 * dp, 4 * dp, (slot + 1) * w - 4 * dp, stripH - 4 * dp), 8 * dp, 8 * dp, bubblePaint)
            }
            stripPaint.textSize = (if (s.isEmoji) 22 else 17) * sp
            stripPaint.color = if (dark) Color.WHITE else Color.BLACK
            var text = s.word
            while (text.length > 2 && stripPaint.measureText(text) > w - 12 * dp) text = text.dropLast(2) + "…"
            c.drawText(text, slot * w + w / 2, stripH / 2 - (stripPaint.descent() + stripPaint.ascent()) / 2, stripPaint)
        }
    }

    private fun slotsFor(n: Int) = when (n) { 1 -> intArrayOf(1); 2 -> intArrayOf(0, 2); else -> intArrayOf(0, 1, 2) }

    private fun drawPreview(c: Canvas, p: Placed) {
        if (!p.key.isCharacter) return
        val f = p.face
        val bw = maxOf(f.width() * 1.35f, 40 * dp); val bh = rowH * 1.05f
        val bubble = RectF(f.centerX() - bw / 2, f.top - bh - 2 * dp, f.centerX() + bw / 2, f.top - 2 * dp)
        if (bubble.left < 2 * dp) bubble.offset(2 * dp - bubble.left, 0f)
        if (bubble.right > width - 2 * dp) bubble.offset(width - 2 * dp - bubble.right, 0f)
        bubblePaint.color = if (dark) Color.rgb(84, 84, 86) else Color.WHITE
        bubblePaint.setShadowLayer(4 * dp, 0f, 1 * dp, Color.argb(80, 0, 0, 0))
        c.drawRoundRect(bubble, 10 * dp, 10 * dp, bubblePaint)
        bubblePaint.clearShadowLayer()
        textPaint.textSize = 30 * sp
        textPaint.color = if (dark) Color.WHITE else Color.BLACK
        c.drawText(labelFor(p.key), bubble.centerX(), bubble.centerY() - (textPaint.descent() + textPaint.ascent()) / 2, textPaint)
    }

    private fun drawAlternates(c: Canvas, h: Held) {
        val p = h.placed; val alts = alternatesOf(p.key)
        val cw = maxOf(p.face.width(), 36 * dp); val bh = rowH
        var left = p.face.centerX() - cw / 2
        left = left.coerceIn(2 * dp, width - 2 * dp - cw * alts.size)
        val box = RectF(left, p.face.top - bh - 2 * dp, left + cw * alts.size, p.face.top - 2 * dp)
        bubblePaint.color = if (dark) Color.rgb(84, 84, 86) else Color.WHITE
        bubblePaint.setShadowLayer(4 * dp, 0f, 1 * dp, Color.argb(80, 0, 0, 0))
        c.drawRoundRect(box, 10 * dp, 10 * dp, bubblePaint)
        bubblePaint.clearShadowLayer()
        h.altBox = box; h.altWidth = cw
        for ((i, a) in alts.withIndex()) {
            val cell = RectF(box.left + i * cw, box.top, box.left + (i + 1) * cw, box.bottom)
            if (i == h.altIndex) {
                bubblePaint.color = Color.rgb(10, 132, 255)
                c.drawRoundRect(RectF(cell).apply { inset(3 * dp, 3 * dp) }, 8 * dp, 8 * dp, bubblePaint)
            }
            textPaint.textSize = 24 * sp
            textPaint.color = if (i == h.altIndex) Color.WHITE else if (dark) Color.WHITE else Color.BLACK
            c.drawText(a, cell.centerX(), cell.centerY() - (textPaint.descent() + textPaint.ascent()) / 2, textPaint)
        }
    }

    private fun alternatesOf(k: Key): List<String> {
        val up = (shifted || capsLock) && plane == KeyPlane.LETTERS
        return k.alternates.map { if (up) it.uppercase() else it }
    }

    // MARK: - touch

    private class Held(val placed: Placed) {
        var committed = false
        var altIndex = -1
        var altBox: RectF? = null
        var altWidth = 0f
    }

    private val held = HashMap<Int, Held>()
    private val pressedKeys = HashSet<Key>()
    private var previewKey: Placed? = null
    private var heldAlternates: Held? = null
    private var stripPointer = -1
    private var pressedSlot = -1
    private val handler = Handler(Looper.getMainLooper())

    private val repeatBackspace = object : Runnable {
        override fun run() { listener.onBackspace(); handler.postDelayed(this, 90) }
    }

    private fun keyAt(x: Float, y: Float): Placed? {
        if (y < stripH) return null
        // generous: the nearest key in the touched row, so gaps and edges still hit
        val row = placed.filter { y >= it.rect.top && y < it.rect.bottom }.ifEmpty {
            placed.filter { it.rect.bottom == placed.maxOf { p -> p.rect.bottom } }
        }
        return row.minByOrNull { if (x < it.rect.left) it.rect.left - x else if (x > it.rect.right) x - it.rect.right else 0f }
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val i = e.actionIndex
        val id = e.getPointerId(i)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> down(id, e.getX(i), e.getY(i))
            MotionEvent.ACTION_MOVE -> for (k in 0 until e.pointerCount) move(e.getPointerId(k), e.getX(k), e.getY(k))
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> up(id, e.getX(i), e.getY(i))
            MotionEvent.ACTION_CANCEL -> { held.keys.toList().forEach { release(it) }; stripPointer = -1; pressedSlot = -1; invalidate() }
        }
        return true
    }

    private fun down(id: Int, x: Float, y: Float) {
        if (y < stripH) {
            if (suggestions.isNotEmpty()) {
                stripPointer = id
                pressedSlot = (x / (width / 3f)).toInt().coerceIn(0, 2)
                invalidate()
            }
            return
        }
        val p = keyAt(x, y) ?: return
        // Rollover: a new key going down finishes the one before, as on the iPhone.
        for ((oid, h) in held.toList()) if (h.placed.key.isCharacter && heldAlternates !== h) { commit(h); release(oid) }
        val h = Held(p)
        held[id] = h
        pressedKeys.add(p.key)
        animatePress()
        previewKey = p
        performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        listener.onTouchFeedback(p.key)
        when (p.key.action) {
            Action.Backspace -> { listener.onBackspace(); h.committed = true; handler.postDelayed(repeatBackspace, 350) }
            else -> if (p.key.alternates.isNotEmpty()) handler.postDelayed({ showAlternates(h) }, 380)
        }
        invalidate()
    }

    private fun showAlternates(h: Held) {
        if (h.committed || held.values.none { it === h }) return
        heldAlternates = h
        h.altIndex = 0
        previewKey = null
        performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        invalidate()
    }

    private fun move(id: Int, x: Float, y: Float) {
        if (id == stripPointer) {
            val slot = if (y < stripH + 20 * dp) (x / (width / 3f)).toInt().coerceIn(0, 2) else -1
            if (slot != pressedSlot) { pressedSlot = slot; invalidate() }
            return
        }
        val h = held[id] ?: return
        if (heldAlternates === h) {
            val box = h.altBox ?: return
            val n = h.placed.key.alternates.size
            val idx = ((x - box.left) / h.altWidth).toInt().coerceIn(0, n - 1)
            if (idx != h.altIndex) { h.altIndex = idx; invalidate() }
        }
    }

    private fun up(id: Int, x: Float, y: Float) {
        if (id == stripPointer) {
            stripPointer = -1
            val slot = pressedSlot
            pressedSlot = -1
            invalidate()
            val shown = suggestions.take(3)
            val slots = slotsFor(shown.size)
            val i = slots.indexOf(slot)
            if (i >= 0 && i < shown.size) listener.onSuggestion(shown[i])
            return
        }
        val h = held[id] ?: return
        commit(h)
        release(id)
    }

    private fun commit(h: Held) {
        if (h.committed) return
        h.committed = true
        if (heldAlternates === h && h.altIndex >= 0) {
            listener.onCharacter(alternatesOf(h.placed.key)[h.altIndex])
            return
        }
        when (val a = h.placed.key.action) {
            is Action.Character -> listener.onCharacter(a.text)
            Action.Shift -> listener.onShift()
            Action.Space -> listener.onSpace()
            Action.Enter -> listener.onEnter()
            is Action.Plane -> listener.onPlane(a.plane)
            Action.Backspace, Action.Gap -> Unit
        }
    }

    private fun release(id: Int) {
        val h = held.remove(id) ?: return
        if (h.placed.key.action == Action.Backspace) handler.removeCallbacks(repeatBackspace)
        handler.removeCallbacksAndMessages(null)
        if (held.values.any { it.placed.key.action == Action.Backspace }) handler.postDelayed(repeatBackspace, 90)
        pressedKeys.remove(h.placed.key)
        animatePress()
        if (heldAlternates === h) heldAlternates = null
        if (previewKey === h.placed) previewKey = held.values.lastOrNull()?.placed
        invalidate()
    }
}
