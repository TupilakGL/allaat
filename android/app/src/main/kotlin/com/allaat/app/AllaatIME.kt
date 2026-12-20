package com.allaat.app

import android.content.Context
import android.inputmethodservice.InputMethodService
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.InputType
import android.view.View
import android.view.inputmethod.EditorInfo
import com.allaat.engine.EmojiHints
import com.allaat.engine.KalDFA
import com.allaat.engine.PersonalLexicon
import com.allaat.engine.PlaceNames
import com.allaat.engine.Predictor
import com.allaat.engine.Suggestion
import com.allaat.engine.complete
import com.allaat.engine.completeForgiving
import com.allaat.engine.corrections
import java.io.FileInputStream
import java.nio.channels.FileChannel
import java.util.concurrent.Executors

/**
 * The Allaat keyboard service — the Android twin of KeyboardPanel.swift's
 * typing logic: suggestions while a word is typed, spelling fixes once
 * typing pauses, learning on the phone, place names, emoji hints.
 *
 * Nothing leaves the phone: the app has no internet permission.
 */
class AllaatIME : InputMethodService(), KeyboardView.Listener {

    companion object {
        /** Loaded once per process; the language file is memory-mapped from the APK. */
        @Volatile private var shared: Predictor? = null
        private val loader = Executors.newSingleThreadExecutor()

        fun predictor(context: Context): Predictor? {
            shared?.let { return it }
            synchronized(this) {
                shared?.let { return it }
                val p = try {
                    val fd = context.assets.openFd("kal.dfa")
                    val buf = FileInputStream(fd.fileDescriptor).channel.use { ch ->
                        ch.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.length)
                    }
                    PlaceNames.loadStreets(context.assets.open("streets.txt").bufferedReader().readText())
                    EmojiHints.load(context.assets.open("emoji-hints.tsv").bufferedReader().readText())
                    Predictor(KalDFA(buf))
                } catch (e: Exception) { android.util.Log.e("Allaat", "engine", e); null }
                shared = p
                return p
            }
        }
    }

    private var view: KeyboardView? = null
    private var predictor: Predictor? = null
    private var lexicon: PersonalLexicon? = null
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    private val prefs by lazy { getSharedPreferences(MainActivity.PREFS, MODE_PRIVATE) }
    private val placeNamesEnabled get() = prefs.getBoolean(MainActivity.PLACE_NAMES, true)
    private val forgiveSlips get() = prefs.getBoolean(MainActivity.FORGIVE_SLIPS, true)
    private val learningEnabled get() = prefs.getBoolean(MainActivity.LEARNING, true)

    // field state
    private var allowsSuggestions = true
    private var allowsLearning = true
    private var autoCaps = true
    private var shifted = false
    private var capsLock = false
    private var lastContext: String? = null
    private var lastKeyWasSpace = false
    private var justPicked: String? = null
    private var correctionTask: Runnable? = null

    override fun onCreate() {
        super.onCreate()
        loader.execute {
            val p = predictor(this)
            val lex = PersonalLexicon(java.io.File(filesDir, "lexicon.tsv"))
            main.post { predictor = p; lexicon = lex; lastContext = null; refresh(applyAutoCap = false) }
        }
    }

    override fun onCreateInputView(): View {
        val v = KeyboardView(this, this)
        view = v
        return v
    }

    override fun onStartInputView(info: EditorInfo, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        val cls = info.inputType and InputType.TYPE_MASK_CLASS
        val variation = info.inputType and InputType.TYPE_MASK_VARIATION
        val password = cls == InputType.TYPE_CLASS_TEXT && variation in setOf(
            InputType.TYPE_TEXT_VARIATION_PASSWORD, InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
            InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD) ||
            cls == InputType.TYPE_CLASS_NUMBER && variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
        val address = cls == InputType.TYPE_CLASS_TEXT && variation in setOf(
            InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS, InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS,
            InputType.TYPE_TEXT_VARIATION_URI)
        val noSuggestions = info.inputType and InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS != 0
        val incognito = info.imeOptions and EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING != 0
        allowsSuggestions = !password && !address && cls == InputType.TYPE_CLASS_TEXT
        allowsLearning = allowsSuggestions && !noSuggestions && !incognito
        autoCaps = !password && !address

        view?.plane = when (cls) {
            InputType.TYPE_CLASS_NUMBER, InputType.TYPE_CLASS_PHONE, InputType.TYPE_CLASS_DATETIME -> KeyPlane.NUMBERS
            else -> KeyPlane.LETTERS
        }
        val newline = info.inputType and InputType.TYPE_TEXT_FLAG_MULTI_LINE != 0 ||
            info.imeOptions and EditorInfo.IME_FLAG_NO_ENTER_ACTION != 0
        view?.enterLabel = if (newline) "↵" else when (info.imeOptions and EditorInfo.IME_MASK_ACTION) {
            EditorInfo.IME_ACTION_SEARCH -> "⌕"
            EditorInfo.IME_ACTION_SEND -> "➤"
            EditorInfo.IME_ACTION_GO, EditorInfo.IME_ACTION_NEXT -> "→"
            EditorInfo.IME_ACTION_DONE -> "✓"
            else -> "↵"
        }
        view?.theme = if (prefs.getString(MainActivity.THEME, "keycaps") == "flatglass")
            KeyboardView.Theme.FLAT_GLASS else KeyboardView.Theme.KEYCAPS
        capsLock = false
        lastContext = null
        justPicked = null
        lastKeyWasSpace = false
        refresh(applyAutoCap = true)
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        super.onFinishInputView(finishingInput)
        correctionTask?.let { main.removeCallbacks(it) }
        lexicon?.save()
    }

    override fun onUpdateSelection(oldSelStart: Int, oldSelEnd: Int, newSelStart: Int, newSelEnd: Int,
                                   candidatesStart: Int, candidatesEnd: Int) {
        super.onUpdateSelection(oldSelStart, oldSelEnd, newSelStart, newSelEnd, candidatesStart, candidatesEnd)
        // The text changed under us (cursor moved, field replaced): re-read it.
        refresh(applyAutoCap = true)
    }

    // MARK: - text

    private fun contextBefore(): String =
        currentInputConnection?.getTextBeforeCursor(80, 0)?.toString() ?: ""

    private fun insert(s: String) { currentInputConnection?.commitText(s, 1) }

    /** Deletes the last character as the user sees it (an emoji may be several code units). */
    private fun deleteBackward() {
        val ic = currentInputConnection ?: return
        val sel = ic.getSelectedText(0)
        if (!sel.isNullOrEmpty()) { ic.commitText("", 1); return }
        val before = ic.getTextBeforeCursor(16, 0)?.toString() ?: ""
        if (before.isEmpty()) { ic.deleteSurroundingText(1, 0); return }
        val it = java.text.BreakIterator.getCharacterInstance()
        it.setText(before)
        val start = it.preceding(before.length).coerceAtLeast(0)
        ic.deleteSurroundingText(before.length - start, 0)
    }

    private fun deleteChars(n: Int) { if (n > 0) currentInputConnection?.deleteSurroundingText(n, 0) }

    // MARK: - keys

    override fun onTouchFeedback(key: Key) {
        val am = getSystemService(AUDIO_SERVICE) as AudioManager
        if (Settings.System.getInt(contentResolver, Settings.System.SOUND_EFFECTS_ENABLED, 0) != 0) {
            am.playSoundEffect(when (key.action) {
                Action.Backspace -> AudioManager.FX_KEYPRESS_DELETE
                Action.Space -> AudioManager.FX_KEYPRESS_SPACEBAR
                Action.Enter -> AudioManager.FX_KEYPRESS_RETURN
                else -> AudioManager.FX_KEYPRESS_STANDARD
            }, -1f)
        }
    }

    override fun onCharacter(text: String) {
        lastKeyWasSpace = false
        justPicked = null
        if (text.isNotEmpty() && !isWordChar(text[0])) learnFinishedWord()
        insert(if (shifted || capsLock) text.uppercase() else text)
        if (shifted && !capsLock) setShift(false)
        refresh(applyAutoCap = true)
    }

    override fun onBackspace() {
        // A suggestion picked and deleted straight away was the wrong one.
        justPicked?.let { w ->
            val ctx = contextBefore()
            if (ctx.endsWith("$w ") || ctx.endsWith(w)) lexicon?.undoPick(w)
        }
        justPicked = null
        lastKeyWasSpace = false
        deleteBackward()
        refresh(applyAutoCap = true)
    }

    override fun onShift() {
        when {
            shifted && !capsLock -> capsLock = true
            capsLock -> { capsLock = false; shifted = false }
            else -> shifted = true
        }
        view?.shifted = shifted; view?.capsLock = capsLock
    }

    override fun onSpace() {
        justPicked = null
        learnFinishedWord()
        val ctx = lastContext ?: contextBefore()
        // Double space types ". " — only when the previous key really was the space bar.
        val c = ctx.dropLast(1).lastOrNull()
        if (lastKeyWasSpace && ctx.endsWith(" ") && c != null && (c.isLetter() || c.isDigit())) {
            deleteChars(1); insert(". ")
        } else insert(" ")
        lastKeyWasSpace = true
        refresh(applyAutoCap = true)
    }

    override fun onEnter() {
        justPicked = null
        lastKeyWasSpace = false
        learnFinishedWord()
        val info = currentInputEditorInfo
        val action = (info?.imeOptions ?: 0) and EditorInfo.IME_MASK_ACTION
        val multiLine = (info?.inputType ?: 0) and InputType.TYPE_TEXT_FLAG_MULTI_LINE != 0
        val noAction = (info?.imeOptions ?: 0) and EditorInfo.IME_FLAG_NO_ENTER_ACTION != 0
        if (!multiLine && !noAction && action != EditorInfo.IME_ACTION_NONE && action != EditorInfo.IME_ACTION_UNSPECIFIED) {
            currentInputConnection?.performEditorAction(action)
        } else insert("\n")
        refresh(applyAutoCap = true)
    }

    override fun onPlane(plane: KeyPlane) { view?.plane = plane }

    private fun setShift(on: Boolean) { shifted = on; view?.shifted = on }

    // MARK: - learning

    private fun learnFinishedWord() {
        val ctx = lastContext ?: contextBefore()
        val w = currentWord(ctx)
        if (w.isNotEmpty()) learn(w, ctx.dropLast(w.length), 1.0)
    }

    private fun learn(word: String, before: String, weight: Double) {
        val lex = lexicon ?: return; val p = predictor ?: return
        if (!allowsLearning || !learningEnabled) return
        val start = shouldCapitalise(before)
        val form = p.learnableForm(word, start)
        if (form != null) lex.learn(form, weight)
        else p.unknownForm(word, start)?.let { lex.learn(it, weight, unknown = true) }
    }

    private fun userKnows(word: String, sentenceStart: Boolean): Boolean {
        val lex = lexicon ?: return false
        val form = predictor?.unknownForm(word, sentenceStart) ?: return false
        return lex.knows(form)
    }

    private val activeLexicon get() = if (learningEnabled && allowsLearning) lexicon else null

    // MARK: - prediction

    private fun isWordChar(ch: Char) = ch.isLetter() || ch == '-' || ch == '\''
    private fun currentWord(ctx: String) = ctx.takeLastWhile(::isWordChar)
    private fun previousWord(ctx: String): String {
        if (!ctx.endsWith(" ")) return ""
        return ctx.trimEnd(' ').takeLastWhile(::isWordChar)
    }
    private fun shouldCapitalise(before: String) =
        before.isEmpty() || before.endsWith(". ") || before.endsWith("? ") || before.endsWith("! ") || before.endsWith("\n")

    private fun autoCapitalise(ctx: String) {
        if (capsLock) return
        val info = currentInputEditorInfo
        val should = autoCaps && info != null &&
            (currentInputConnection?.getCursorCapsMode(info.inputType) ?: 0) != 0
        if (should != shifted) setShift(should)
    }

    private fun show(s: List<Suggestion>) { view?.suggestions = s }

    private fun refresh(applyAutoCap: Boolean) {
        val ctx = contextBefore()
        if (applyAutoCap) autoCapitalise(ctx)
        if (ctx == lastContext) return
        lastContext = ctx
        correctionTask?.let { main.removeCallbacks(it) }
        val p = predictor
        if (p == null || !allowsSuggestions) return show(emptyList())
        val lex = activeLexicon
        val w = currentWord(ctx)
        if (w.isNotEmpty()) {
            val before = ctx.dropLast(w.length)
            val start = shouldCapitalise(before)
            var s = if (forgiveSlips) p.completeForgiving(w, 5, lex) else p.complete(w, 5, lex)
            s = (lex?.demoteUndone(s) ?: s).take(3)
            if (placeNamesEnabled) s = PlaceNames.boost(s, w, before, 3)
            if (s.isEmpty() && p.learnableForm(w, start) == null && !userKnows(w, start) && !EmojiHints.isListedWord(w)) {
                showCorrectionsLater(w, start, replacingPrevious = false, context = ctx)
            }
            val e = EmojiHints.emoji(w)
            if (e != null && (p.learnableForm(w, true) != null || EmojiHints.isListedWord(w))) s = s.take(2) + Suggestion.emoji(e)
            return show(s)
        }
        val prev = previousWord(ctx)
        val street = if (placeNamesEnabled) PlaceNames.continuation(ctx, "") else null
        if (prev.isEmpty()) return show(street?.let { listOf(Suggestion(it)) } ?: emptyList())
        val trailing = ctx.length - ctx.trimEnd(' ').length
        val prevStart = shouldCapitalise(ctx.dropLast(trailing + prev.length))
        if (p.learnableForm(prev, prevStart) == null && !userKnows(prev, prevStart) && !EmojiHints.isListedWord(prev) &&
            !(placeNamesEnabled && PlaceNames.isStreetWord(prev))) {
            showCorrectionsLater(prev, prevStart, replacingPrevious = true, context = ctx)
        }
        var s: List<Suggestion> = emptyList()
        if (street != null) s = listOf(Suggestion(street))
        EmojiHints.emoji(prev)?.let { s = listOf(Suggestion.emoji(it)) + s.take(2) }
        show(s)
    }

    /** Spelling search costs ~15 ms: it waits for a pause and runs off the main thread. */
    private fun showCorrectionsLater(word: String, sentenceStart: Boolean, replacingPrevious: Boolean, context: String) {
        val p = predictor ?: return
        val task = Runnable {
            worker.execute {
                val fixes = p.corrections(word, sentenceStart, 3)
                main.post {
                    if (lastContext != context) return@post
                    val shown = activeLexicon?.demoteUndone(fixes) ?: fixes
                    if (shown.isNotEmpty()) show(if (replacingPrevious) shown.map { it.copy(replacesPrevious = true) } else shown)
                }
            }
        }
        correctionTask = task
        main.postDelayed(task, 120)
    }

    override fun onSuggestion(s: Suggestion) {
        lastKeyWasSpace = false
        val ctx = contextBefore()
        val w = currentWord(ctx)
        if (s.replacesPrevious) {
            val spaces = ctx.length - ctx.trimEnd(' ').length
            val prev = previousWord(ctx)
            deleteChars(spaces + prev.length)
            insert(s.word + " ".repeat(maxOf(spaces, 1)))
            val before = ctx.dropLast(spaces + prev.length)
            predictor?.unknownForm(prev, shouldCapitalise(before))?.let { lexicon?.rejected(it) }
            learn(s.word, before, 2.0)
            justPicked = s.word
            refresh(applyAutoCap = true)
            return
        }
        if (s.isEmoji) {
            if (w.isNotEmpty()) { learnFinishedWord(); insert(" ") }
            insert(s.word + " ")
            refresh(applyAutoCap = true)
            return
        }
        learn(s.word, ctx.dropLast(w.length), 2.0)
        deleteChars(w.length)
        insert(s.word + " ")
        setShift(false)
        justPicked = s.word
        refresh(applyAutoCap = false)
    }
}
