package com.allaat.engine

import java.io.File

/**
 * Differential driver, the Kotlin twin of the Swift `kalpredict` tool:
 *   golden <kal.dfa> --batch|--accepts|--correct|--forgiving < queries
 * prints the same lines, so the two can be diffed word for word.
 */
fun main(args: Array<String>) {
    val p = Predictor(KalDFA.map(File(args[0])))
    val mode = args.getOrElse(1) { "--batch" }
    val queries = generateSequence(::readLine).filter { it.isNotEmpty() }.toList()
    val t0 = System.nanoTime()
    val out = StringBuilder()
    for (q in queries) {
        when (mode) {
            "--accepts" -> out.append(q).append('\t').append(if (p.isValid(q)) 1 else 0)
            "--correct" -> out.append(q).append('\t').append(
                if (p.isValid(q)) "(valid)" else p.corrections(q, sentenceStart = false, limit = 3).joinToString("|") { it.word })
            "--forgiving" -> out.append(q).append('\t').append(
                p.completeForgiving(q, 3, null).joinToString("|") { it.word })
            else -> out.append(q).append('\t').append(
                p.complete(q, 8).joinToString("|") { it.word + ":" + (if (it.fromMorphology) 1 else 0) })
        }
        out.append('\n')
    }
    print(out)
    System.err.println("${queries.size} queries in ${(System.nanoTime() - t0) / 1_000_000} ms")
}
