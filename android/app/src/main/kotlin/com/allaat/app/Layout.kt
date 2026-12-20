package com.allaat.app

/** What a key does (KeyLayout.swift). */
sealed class Action {
    data class Character(val text: String) : Action()
    object Backspace : Action()
    object Shift : Action()
    object Space : Action()
    object Enter : Action()
    data class Plane(val plane: KeyPlane) : Action()
    object Gap : Action()
}

enum class KeyPlane { LETTERS, NUMBERS, SYMBOLS }

class Key(val action: Action, val width: Float = 1f, val label: String? = null, val alternates: List<String> = emptyList()) {
    val isCharacter get() = action is Action.Character
    /** Function keys are drawn darker (the flat look). */
    val isSpecial get() = action !is Action.Character && action !is Action.Space && action !is Action.Gap
}

/**
 * The Greenlandic keyboard, as on the iPhone: QWERTY with the middle row
 * indented, æ ø å under a long press on a and o. The bottom row follows
 * Android's custom instead — comma and full stop beside the space bar, as
 * on Samsung's and Google's keyboards — and has no globe key: Android has
 * its own keyboard switcher.
 */
object Layout {
    val accents = mapOf("a" to listOf("å", "æ"), "o" to listOf("ø"))

    private fun chars(s: String) = s.map { Key(Action.Character(it.toString()), alternates = accents[it.toString()] ?: emptyList()) }

    fun rows(plane: KeyPlane): List<List<Key>> = when (plane) {
        KeyPlane.LETTERS -> letters
        KeyPlane.NUMBERS -> numbers
        KeyPlane.SYMBOLS -> symbols
    }

    private val letters = listOf(
        chars("qwertyuiop"),
        listOf(Key(Action.Gap, 0.5f)) + chars("asdfghjkl") + listOf(Key(Action.Gap, 0.5f)),
        listOf(Key(Action.Shift, 1.5f)) + chars("zxcvbnm") + listOf(Key(Action.Backspace, 1.5f)),
        bottom(KeyPlane.NUMBERS, "123"),
    )

    private val numbers = listOf(
        chars("1234567890"),
        chars("-/:;()") + listOf(Key(Action.Character("kr")), Key(Action.Character("&")), Key(Action.Character("@")), Key(Action.Character("\""))),
        listOf(Key(Action.Plane(KeyPlane.SYMBOLS), 1.5f, "#+=")) + chars("?!'%*") + listOf(Key(Action.Backspace, 1.5f)),
        bottom(KeyPlane.LETTERS, "ABC"),
    )

    private val symbols = listOf(
        chars("[]{}#%^*+="),
        chars("_\\|~<>") + listOf(Key(Action.Character("€")), Key(Action.Character("$")), Key(Action.Character("£")), Key(Action.Character("·"))),
        listOf(Key(Action.Plane(KeyPlane.NUMBERS), 1.5f, "123")) + chars("?!'§°") + listOf(Key(Action.Backspace, 1.5f)),
        bottom(KeyPlane.LETTERS, "ABC"),
    )

    private fun bottom(plane: KeyPlane, label: String) = listOf(
        Key(Action.Plane(plane), 1.5f, label),
        Key(Action.Character(","), 1f, alternates = listOf("!", "?")),
        Key(Action.Space, 5f),
        Key(Action.Character("."), 1f, alternates = listOf("?", "!")),
        Key(Action.Enter, 1.5f),
    )
}
