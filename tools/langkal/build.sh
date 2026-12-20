#!/bin/bash
# Build the Kalaallisut analyser from giellalt/lang-kal source with foma only.
#
# GiellaLT normally builds via autotools + giella-core + hfst. None of that is
# needed: lang-kal's phonology is an xfst script, so foma alone suffices.
#
#   ./tools/langkal/build.sh /path/to/workdir
#
# Produces  $WORK/analyser.foma  (analysis:surface transducer).

set -euo pipefail
WORK="${1:-/tmp/langkal}"
mkdir -p "$WORK"; cd "$WORK"

# ---------------------------------------------------------------- foma
# macOS ships Bison 2.3 (2008, kept for licensing reasons). foma's grammar
# needs Bison 3, so two directives are rewritten. Both are cosmetic: the
# destructors only free memory when a *parse error* occurs, which cannot
# happen for grammars we compile successfully.
if [ ! -x foma-src/foma/foma ]; then
  git clone --depth 1 -q https://github.com/mhulden/foma.git foma-src
  cd foma-src/foma
  sed -i '' 's/^%define api\.pure full$/%pure-parser/' regex.y
  sed -i '' 's/^%destructor.*$/\/* removed: bison 2.3 lacks typed destructors *\//' regex.y
  make -j"$(sysctl -n hw.ncpu)"
  cd "$WORK"
fi
FOMA="$WORK/foma-src/foma/foma"

# ---------------------------------------------------------------- lang-kal
[ -d lang-kal ] || git clone --depth 1 -q https://github.com/giellalt/lang-kal.git
M=lang-kal/src/fst/morphology

# Three upstream bugs that hfst-lexc tolerates and foma does not.
# Worth reporting to giellalt; patched here so the build is reproducible.
#   1-2. lower-side strings starting with an unescaped '>' (should be '%>')
sed -i '' 's/:>usannikuu/:%>usannikuu/; s/:>tsattar/:%>tsattar/' \
    "$M/affixes/derivations-inflections.lexc"
#   3. affixes/propernouns.lexc ends with a comment and no trailing newline,
#      so the comment runs into EOF. Handled by the `echo` in the loop below.

# ---------------------------------------------------------------- lexicon
# Order matters only in that root.lexc (which holds Multichar_Symbols) is first.
FILES="root.lexc
stems/abbreviations.lexc stems/acronyms.lexc stems/nouns.lexc stems/numerals.lexc
stems/particles.lexc stems/pronouns.lexc stems/propernouns.lexc stems/verbs.lexc
affixes/derivations-inflections.lexc affixes/nv_and_vn.lexc affixes/noun_to_noun.lexc
affixes/numerals.lexc affixes/symbols.lexc affixes/propernouns.lexc"
: > lexicon.lexc
for f in $FILES; do cat "$M/$f"; echo; done >> lexicon.lexc

echo "==> compiling lexicon ($(wc -l < lexicon.lexc) lines)"
printf 'read lexc %s/lexicon.lexc\nsave stack %s/lexicon.foma\nquit\n' "$WORK" "$WORK" | "$FOMA" -q

echo "==> compiling phonology"
printf 'source %s/phonology.xfscript\nsave stack %s/phonology.foma\nquit\n' "$M" "$WORK" | "$FOMA" -q

echo "==> composing"
cat > compose.foma <<FOMAEOF
load stack $WORK/lexicon.foma
define Lex ;
load stack $WORK/phonology.foma
define Rules ;
regex Lex .o. Rules ;
save stack $WORK/analyser.foma
quit
FOMAEOF
"$FOMA" -q -f compose.foma

echo "==> done: $WORK/analyser.foma"
gzip -dc "$WORK/analyser.foma" | sed -n '3p' | awk '{printf "    %s states, %s arcs\n",$3,$2}'
cat <<'NOTE'

NOTE: the composed analyser carries flag diacritics (@C.*@, @D.*@, @U.*@) on
BOTH sides, because the phonology passes them through as identities. foma's
`eliminate flags` overflows its internal stack on a network this size, so the
downstream pipeline treats any @...@ symbol as epsilon instead (see
tools/flagcheck.c). That skips flag CONSTRAINTS, so the result overgenerates.
NOTE
