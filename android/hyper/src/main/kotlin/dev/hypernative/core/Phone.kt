package dev.hypernative.core

import java.util.Locale

/**
 * Phone numbers, the same in every client. web/test/phone-cases.json has what each must answer.
 */
internal object Phone {
    /**
     * A country, its code, what comes before a number within the country, what comes before one abroad, and how
     * numbers look. A look may be for some first digits only, and starts with 0 if numbers are written with one.
     */
    private const val TABLE = """
        US|1|1|011|(###) ###-####
        CA|1|1|011|(###) ###-####
        MX|52||00|33,55,56,81:## #### ####|### ### ####
        BR|55|0||##9:(##) #####-####|(##) ####-####
        GB|44|0|00|20,23,24,28,29:0## #### ####|11,1#1,3,8,9:0### ### ####|0#### ######
        IE|353|0|00|1:0# ### ####|0## ### ####
        FR|33|0|00|0# ## ## ## ##
        DE|49|0|00|15,16,17:0### ########|0### ### ### ###
        AT|43|0|00|0### ### ### ###
        CH|41|0|00|0## ### ## ##
        ES|34||00|### ## ## ##
        PT|351||00|### ### ###
        IT|39||00|3:### ### ####|## #### ####
        NL|31|0|00|6:0# ########|0## ### ####
        BE|32|0|00|4:0### ## ## ##|2,3,9:0# ### ## ##|0## ## ## ##
        SE|46|0|00|8:0# ### ### ##|0## ### ## ##
        NO|47||00|4,9:### ## ###|## ## ## ##
        DK|45||00|## ## ## ##
        FI|358|0|00|0## ### ####
        PL|48||00|### ### ###
        CZ|420||00|### ### ###
        TR|90|0|00|0### ### ## ##
        IL|972|0|00|5:0##-###-####|0#-###-####
        AE|971|0|00|5:0## ### ####|0# ### ####
        ZA|27|0|00|0## ### ####
        IN|91|0|00|##### #####
        SG|65||001|#### ####
        HK|852||001|#### ####
        CN|86|0|00|10:0## #### ####|1:### #### ####|0### #### ####
        JP|81|0|010|120:0###-###-###|50,70,80,90:0##-####-####|3,6:0#-####-####|0##-###-####
        KR|82|0|001|2:0#-####-####|0##-####-####
        AU|61|0|0011|4:0### ### ###|13,18:#### ### ###|0# #### ####
        NZ|64|0|00|2:0## ### ####|0# ### ####
    """

    private class Country(line: String) {
        private val parts = line.split("|")
        val name = parts[0]
        val code = parts[1]
        val trunk = parts[2]
        val exit = parts[3]
        private val looks = parts.drop(4).map { it.substringBefore(":", "").split(",") to it.substringAfter(":") }

        fun lookFor(digits: String): String = looks.firstOrNull { (starts, _) ->
            starts.any { start -> start.length <= digits.length && start.indices.all { start[it] == '#' || start[it] == digits[it] } }
        }?.second.orEmpty()

        /** The whole number without its plus, from one within the country. */
        fun whole(number: String): String {
            var rest = number
            while (trunk.isNotEmpty() && rest.startsWith(trunk)) rest = rest.drop(trunk.length)
            return code + rest
        }

        /** How a number within the country looks. */
        fun format(digits: String): String {
            val trunk = if (digits.startsWith(trunk)) trunk else ""
            val rest = digits.drop(trunk.length)
            val look = lookFor(rest)
            val isJoined = look.startsWith("0")
            val space = if (trunk.isEmpty() || rest.isEmpty() || isJoined) "" else " "
            return trunk + space + fill(if (isJoined) look.drop(1) else look, rest)
        }
    }

    private val countries by lazy { TABLE.trim().lines().map { Country(it.trim()) } }

    private fun named(name: String?) = name?.uppercase(Locale.ROOT)?.let { upper -> countries.find { it.name == upper } }
    private fun calledBy(digits: String) = countries.find { digits.startsWith(it.code) }

    /** Only the digits, in any of the scripts that phone keypads have, and a plus in front of them. */
    fun digits(text: String): String = buildString {
        for (character in text) {
            if (isEmpty() && (character == '+' || character == '\uFF0B')) {
                append('+')
            } else {
                zeros.find { character in it..it + 9 }?.let { append(character - it) }
            }
        }
    }

    private val zeros = listOf('0', '\u0660', '\u06F0', '\uFF10')
    private fun threes(digits: String) = digits.chunked(3).joinToString(" ")

    /** Fills in a look. What doesn't fit follows at the end. */
    private fun fill(look: String, digits: String): String {
        val text = StringBuilder()
        var between = ""
        var used = 0
        for (character in look) {
            if (used == digits.length) return text.toString()
            if (character == '#') {
                text.append(between).append(digits[used++])
                between = ""
            } else {
                between += character
            }
        }
        return text.toString() + digits.drop(used)
    }

    private val twos = Regex("^(2[07]|3[0-469]|4[013-9]|5[1-8]|6[0-6]|8[1246]|9[0-58])")

    private fun abroad(digits: String): String {
        val country = calledBy(digits)
        val length = country?.code?.length ?: if (digits.startsWith("7")) 1 else if (twos.containsMatchIn(digits)) 2 else 3
        val rest = digits.drop(length)
        return digits.take(length) + (if (rest.isEmpty()) "" else " ") + (country?.format(rest) ?: threes(rest))
    }

    private fun look(digits: String, country: Country?): String {
        if (digits.startsWith("+")) return "+" + abroad(digits.drop(1))
        if (country == null) return threes(digits)
        if (country.exit.isNotEmpty() && digits.startsWith(country.exit)) {
            val rest = digits.drop(country.exit.length)
            return country.exit + (if (rest.isEmpty()) "" else " ") + abroad(rest)
        }
        return country.format(digits)
    }

    /**
     * Formats a number while it is typed, and says where the cursor goes: after the same digit, or if it [skips],
     * before the next one. It never adds, drops or moves a digit.
     */
    fun format(text: String, cursor: Int, country: String?, skips: Boolean = false): Pair<String, Int> {
        val formatted = look(digits(text), named(country))
        val before = digits(text.take(cursor)).length
        var count = 0
        var at = 0
        while (at < formatted.length) {
            val isDigit = formatted[at] in '0'..'9' || formatted[at] == '+'
            if (count == before && (isDigit || !skips)) break
            if (isDigit) count++
            at++
        }
        return formatted to at
    }

    /** What the server gets: `+`, the country's code and the number, or only the digits if the country isn't known. */
    fun sent(text: String, country: String?): String {
        val digits = digits(text)
        val home = named(country)
        var rest = when {
            digits.startsWith("+") -> digits.drop(1)
            home == null -> return digits
            home.exit.isNotEmpty() && digits.startsWith(home.exit) -> digits.drop(home.exit.length)
            else -> return home.whole(digits).let { if (it == home.code) "" else "+$it" }
        }
        calledBy(rest)?.let { rest = it.whole(rest.drop(it.code.length)) }
        return if (rest.isEmpty()) "" else "+$rest"
    }

    /** How a number from the server looks: as people in the country write it, or with its code if it is from another one. */
    fun shown(value: String, country: String?): String {
        val home = named(country)
        if (home != null && value.startsWith("+" + home.code)) {
            val number = value.drop(1 + home.code.length)
            val text = home.format((if (home.lookFor(number).startsWith("0")) "0" else "") + number)
            if (sent(text, country) == value) return text
        }
        return format(value, 0, country).first
    }
}

internal val Element.isPhone get() = tag == "text-field" && this["kind"] == "phone"

/** An input's value as the server gets it. */
internal fun Element.normalized(value: String): String = if (isPhone) Phone.sent(value, this["country"]) else value
