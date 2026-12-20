# Building lang-kal from source

`build.sh` compiles the Kalaallisut analyser from
[giellalt/lang-kal](https://github.com/giellalt/lang-kal) using **foma alone** —
no autotools, no giella-core, no hfst. lang-kal's phonology is an xfst script,
so the whole thing reduces to: compile lexicon, compile rules, compose.

```bash
./tools/langkal/build.sh /tmp/langkal
```

Result: 172,188-state lexicon ∘ 20,573-state phonology → **188,592-state analyser**.
Verified: `illu` → `illu+N+Abs+Sg`.

## Why this was needed

The `.oxt` ships `kal.foma` built in **2012**. The upstream source is fourteen
years newer, and rebuilding is the only way to change what the analyser knows —
which is what adding new stems requires.

## Four things that had to be fixed

| | |
|---|---|
| macOS Bison is 2.3 (2008) | foma's grammar needs Bison 3; two directives rewritten |
| `:>usannikuu`, `:>tsattar` | unescaped `>` in lower-side strings (should be `%>`) |
| `affixes/propernouns.lexc` | ends with a comment and **no trailing newline**, so the comment runs into EOF |
| flag diacritics | survive composition on both sides; see below |

The three lang-kal issues are genuine upstream bugs — hfst-lexc tolerates them,
foma does not. They are worth reporting to giellalt.

## The flag-diacritic problem

The phonology passes `@C.*@` / `@D.*@` / `@U.*@` through as identity pairs, so
they end up on the **surface** side. Until they are removed, no multi-morpheme
word matches: `illu` (one morpheme) analyses fine while `illoqarfik` does not.

foma's `eliminate flags` overflows its internal net stack on a network this
size, both as a command and as the `.f` operator. The workaround in
`tools/flagcheck.c` treats any `@...@` symbol as epsilon during the surface
projection. That makes multi-morpheme words work, but **skips the constraints
the flags encode**, so the result overgenerates — with flags stripped, the
analyser accepts `asdfgh`. Resolving this properly is the main obstacle to
adopting the 2026 build wholesale.

## What a rebuild would and would not fix

Measured against the 2,190 dictionary words the shipped FST rejects:

| word | 2012 (shipped) | 2026 (rebuilt) |
|---|---|---|
| `ministeri` | rejected | **accepted** |
| `borgmesteri` | rejected | **accepted** |
| `ministerimi` | accepted | accepted |
| `Aappilattoq` | rejected | **accepted** |
| `Aappilattumi` | rejected | rejected |
| `Akunnaami` | rejected | rejected |

So upstream has since added the **loanword citation forms** — but Greenlandic
**place names still do not inflect**. `LEXICON ateq` has `Xxx` guesser entries
"til automatisk analyse af navne og steder med vokal der ikke findes i FST'en",
which cover *analysis* of unknown names, not generation of their case forms.

## Why the stems were not added automatically

Making place names inflect means adding each to `stems/propernouns.lexc` with a
continuation class. That class is a **declension**, not a spelling rule: the
existing geo classes (`Z1geo_oqsZmorf`, `Z1geopropZ`, `Z1geoSZmorf`,
`Zateq_oqsZmorf`) are populated mostly with *Danish* names and split by endings
like `-berg`, `-vej`, `-sted`, `-nd`. There is no suffix→class mapping that
would be right for Kalaallisut toponyms.

Assigning 2,190 of them by heuristic would generate confidently wrong
inflections — worse than offering the uninflected form, because a keyboard that
suggests a malformed word teaches it. This is lexicographic work, and it belongs
upstream with Oqaasileriffik, who maintain lang-kal and would benefit from the
additions themselves. It is worth raising in the same conversation as licensing.
