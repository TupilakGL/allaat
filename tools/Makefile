# Kukkuniiaat .oxt -> compact mmap-able, morphologically weighted Greenlandic automaton
#
#   make all        full pipeline (needs ~3 GB RAM, ~20 min)
#   make verify     correctness checks against the reference automaton
#   make swift      build the Swift engine and diff it against the C reference
#   make demo       sample predictions + benchmark

CC     ?= cc
CFLAGS ?= -O2 -I.
OXT    ?= ../Kukkuniiaat.oxt
B      ?= ../build
SWIFT  ?= ../KalaallisutEngine

BINS = $(B)/wdet $(B)/wmin $(B)/build_wkaldfa $(B)/wverify $(B)/wcost \
       $(B)/det $(B)/minimize $(B)/build_freqbin $(B)/build_bigrambin \
       $(B)/kalcheck $(B)/check $(B)/difftest $(B)/complete_api $(B)/test_kaldfa $(B)/predict $(B)/kalbatch

.PHONY: all verify swift demo tools clean distclean
all: $(B)/kal.dfa $(B)/kal.frq $(B)/kal.bg
tools: $(BINS)

$(B)/%: %.c fomanet.h dfa.h kaldfa.h kalfreq.h kalbigram.h kalcase.h kalpredict.h morphcost.h
	@mkdir -p $(B)
	$(CC) $(CFLAGS) -o $@ $<

# 1. unpack the foma transducer out of the OpenOffice extension
$(B)/kal.net: $(OXT)
	@mkdir -p $(B)
	unzip -p $(OXT) lib/foma/kal.foma | gzip -dc > $@

# 2. Weighted determinization of the surface side. Every analysis symbol has a
#    morphological cost (morphcost.h); a word's weight is its cheapest analysis.
#    Costs are pushed forward in the transducer first, and the residual cost
#    distinguishing parallel analyses is capped at WCAP (in the half units of
#    morphcost.h: 4 = 2 whole units) — enough precision to rank, at a size
#    that fits; 12 units does not terminate in memory, 0 loses the ranking.
WCAP ?= 4
$(B)/kal.wraw: $(B)/kal.net $(B)/wdet
	$(B)/wdet $< $@ $(WCAP)

# 3. weight pushing + weighted Moore minimization
$(B)/kal.wmin: $(B)/kal.wraw $(B)/wmin
	$(B)/wmin $< $@

# 4. pack into KALDFA03: the plain automaton plus per-state copy records
#    carrying the weights (see build_wkaldfa.c)
$(B)/kal.dfa: $(B)/kal.wmin $(B)/build_wkaldfa
	$(B)/build_wkaldfa $< $@

# Unweighted reference automaton, for the acceptance difftest in `make verify`.
$(B)/dfa.raw: $(B)/kal.net $(B)/det
	$(B)/det $< $@
$(B)/dfa.min: $(B)/dfa.raw $(B)/minimize
	$(B)/minimize $< $@

# Prediction source: Kukkuniiaat's analyser from the .oxt, nothing else. kal.frq and
# kal.bg are built empty, and the app ranks completions by morphology and by the
# word-ranking data in data/ai-prediction (tools/aidata).
FREQ_IN   = $(B)/empty.txt
BIGRAM_IN = $(B)/empty.txt

$(B)/empty.txt:
	@mkdir -p $(B); : > $@

$(B)/kal.frq: $(FREQ_IN) $(B)/build_freqbin
	$(B)/build_freqbin $(FREQ_IN) $@

# 6. next-word bigrams, with ids resolved against kal.frq
$(B)/kal.bg: $(BIGRAM_IN) $(B)/kal.frq $(B)/build_bigrambin
	$(B)/build_bigrambin $(BIGRAM_IN) $(B)/kal.frq $@

verify: $(B)/kal.dfa $(B)/difftest $(B)/test_kaldfa $(B)/check $(B)/wverify
	$(B)/test_kaldfa $(B)/kal.dfa
	@test -f $(B)/kal.wmin && $(B)/wverify $(B)/kal.wmin $(B)/kal.dfa testdata/prefixes.txt || \
	  echo "  (skipping wverify: $(B)/kal.wmin not present — run 'make all')"
	@test -f $(B)/dfa.min && $(B)/difftest $(B)/dfa.min $(B)/kal.dfa || \
	  echo "  (skipping difftest: $(B)/dfa.min not present — run 'make $(B)/dfa.min')"

# The Swift port must agree with the C reference exactly, not approximately.
swift: $(B)/kal.dfa $(B)/kal.frq $(B)/kal.bg $(B)/kalbatch $(B)/kalcheck
	cd $(SWIFT) && swift build -c release
	cd $(SWIFT) && swift test -c release -Xswiftc -enable-testing
	@echo "--- differential test: C vs Swift"
	@sed -n 's/^P	//p' testdata/prefixes.txt > /tmp/kal_pref.txt
	@$(B)/kalbatch $(B)/kal.dfa $(B)/kal.frq $(B)/kal.bg < /tmp/kal_pref.txt > /tmp/kal_c.txt
	@$(SWIFT)/.build/release/kalpredict $(B)/kal.dfa $(B)/kal.frq $(B)/kal.bg --batch < /tmp/kal_pref.txt > /tmp/kal_s.txt
	@diff -q /tmp/kal_c.txt /tmp/kal_s.txt >/dev/null \
	  && echo "  identical on $$(wc -l < /tmp/kal_c.txt) prefixes" \
	  || (echo "  MISMATCH"; diff /tmp/kal_c.txt /tmp/kal_s.txt | head; exit 1)

demo: $(B)/kal.dfa $(B)/kal.frq $(B)/kal.bg $(B)/predict
	$(B)/predict $(B)/kal.dfa $(B)/kal.frq $(B)/kal.bg mee oqarp atuarf Angut europ qimm

clean:
	rm -f $(BINS)
distclean: clean
	rm -f $(B)/kal.net $(B)/kal.wraw $(B)/kal.wmin $(B)/dfa.raw $(B)/dfa.min $(B)/kal.dfa $(B)/kal.frq $(B)/kal.bg
