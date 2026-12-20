package com.allaat.app

import android.app.Activity
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.provider.Settings
import android.text.method.LinkMovementMethod
import android.text.Html
import android.view.Gravity
import android.view.View
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView

/**
 * Allaat's app: how to turn the keyboard on, its settings, and the credits.
 * Built from plain framework views — no libraries — so the app stays small.
 */
class MainActivity : Activity() {

    companion object {
        const val PREFS = "allaat"
        const val PLACE_NAMES = "placeNames"
        const val FORGIVE_SLIPS = "forgiveSlips"
        const val LEARNING = "learning"
        const val THEME = "theme"
    }

    private val dp get() = resources.displayMetrics.density
    private val dark get() = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    private val fg get() = if (dark) Color.WHITE else Color.rgb(17, 17, 17)
    private val muted get() = if (dark) Color.rgb(160, 160, 165) else Color.rgb(100, 100, 105)
    private lateinit var status: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        actionBar?.hide()                    // the page has its own title
        val prefs = getSharedPreferences(PREFS, MODE_PRIVATE)
        window.decorView.setBackgroundColor(if (dark) Color.rgb(16, 16, 18) else Color.rgb(242, 242, 247))

        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding((20 * dp).toInt(), (48 * dp).toInt(), (20 * dp).toInt(), (32 * dp).toInt())
        }
        fun text(s: String, size: Float = 16f, color: Int = fg, bold: Boolean = false, top: Int = 0) =
            TextView(this).apply {
                this.text = s; textSize = size; setTextColor(color)
                if (bold) typeface = Typeface.DEFAULT_BOLD
                setPadding(0, (top * dp).toInt(), 0, (4 * dp).toInt())
            }.also { col.addView(it) }
        fun button(s: String, onClick: () -> Unit) = Button(this).apply {
            this.text = s; isAllCaps = false; setOnClickListener { onClick() }
        }.also { col.addView(it) }
        fun switch(s: String, key: String, default: Boolean) = Switch(this).apply {
            this.text = s; textSize = 16f; setTextColor(fg)
            isChecked = prefs.getBoolean(key, default)
            setPadding(0, (8 * dp).toInt(), 0, (8 * dp).toInt())
            setOnCheckedChangeListener { _, on -> prefs.edit().putBoolean(key, on).apply() }
        }.also { col.addView(it) }

        text("Allaat", 34f, bold = true)
        text("Kalaallisut naqitassat · Grønlandsk tastatur · Greenlandic keyboard", 15f, muted)

        text("Aallarnerneq · Kom i gang · Get started", 13f, muted, bold = true, top = 24)
        status = text("", 15f)
        button("1. Allaat atuutilerseruk · Turn on Allaat") { startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)) }
        button("2. Allaat toqqaruk · Choose Allaat") {
            (getSystemService(INPUT_METHOD_SERVICE) as InputMethodManager).showInputMethodPicker()
        }
        col.addView(EditText(this).apply {
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or
                android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE
            hint = "Misiliiguk · Prøv her · Try it here"
            setTextColor(fg); setHintTextColor(muted)
            minLines = 2
        })

        text("Toqqaavik · Keyboard", 13f, muted, bold = true, top = 24)
        text("Isikkua · Udseende · Theme", 15f, top = 4)
        col.addView(android.widget.RadioGroup(this).apply {
            orientation = android.widget.RadioGroup.HORIZONTAL
            val current = prefs.getString(THEME, "keycaps")
            for ((id, label) in listOf("keycaps" to "Keycaps", "flatglass" to "Flat Glass")) {
                addView(android.widget.RadioButton(this@MainActivity).apply {
                    text = label; textSize = 16f; setTextColor(fg); tag = id
                    this.id = View.generateViewId()
                    setPadding(0, 0, (24 * dp).toInt(), 0)
                    isChecked = id == current
                })
            }
            setOnCheckedChangeListener { g, checked ->
                prefs.edit().putString(THEME, g.findViewById<View>(checked).tag as String).apply()
            }
        })
        switch("Sumiiffiit aqqi · Place names", PLACE_NAMES, true)
        switch("Kukkunerit isumagisakkit · Forgive slips", FORGIVE_SLIPS, true)
        switch("Oqaatsit ilikkarlugit · Learn my words", LEARNING, true)
        text("Allaat oqaatsit allattakkatit telefonimi ilikkarpai, internetimullu attaveqarneq ajorpoq. · " +
            "Allaat lærer dine ord på telefonen og har ingen adgang til internettet. · " +
            "Allaat learns your words on the phone and has no internet access.", 13f, muted)

        text("Qujaffigisat · Credits", 13f, muted, bold = true, top = 24)
        col.addView(TextView(this).apply {
            textSize = 13f; setTextColor(muted)
            movementMethod = LinkMovementMethod.getInstance()
            text = Html.fromHtml(
                "Word suggestions use <a href=\"https://oqaasileriffik.gl\">Oqaasileriffik</a>'s Kukkuniiaat and " +
                "<a href=\"https://github.com/giellalt/lang-kal\">lang-kal</a> (Giellatekno), GPL-3.0.<br>" +
                "Street names © <a href=\"https://www.openstreetmap.org/copyright\">OpenStreetMap contributors</a>, ODbL.<br>" +
                "© 2026 Kristian Kuluk Albrecht Ol Frederiksen · allaat.com", Html.FROM_HTML_MODE_COMPACT)
        })

        // Edge to edge: keep clear of the status bar, navigation bar and keyboard.
        val scroll = ScrollView(this).apply { addView(col) }
        scroll.setOnApplyWindowInsetsListener { v, insets ->
            val bars = insets.getInsets(android.view.WindowInsets.Type.systemBars() or android.view.WindowInsets.Type.ime())
            v.setPadding(0, bars.top, 0, bars.bottom)
            insets
        }
        setContentView(scroll)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) updateStatus()            // back from the keyboard picker
    }

    override fun onResume() {
        super.onResume()
        updateStatus()
    }

    private fun updateStatus() {
        val imm = getSystemService(INPUT_METHOD_SERVICE) as InputMethodManager
        val enabled = imm.enabledInputMethodList.any { it.packageName == packageName }
        val current = Settings.Secure.getString(contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)?.startsWith(packageName) == true
        status.text = when {
            current -> "✓ Allaat atorneqarpoq · Allaat er i brug · Allaat is in use"
            enabled -> "Allaat atuutilerpoq – maanna toqqaruk (2). · Allaat er slået til – vælg det nu (2)."
            else -> "Allaat suli atuutinngilaq (1). · Allaat er ikke slået til endnu (1)."
        }
        status.visibility = View.VISIBLE
    }
}
