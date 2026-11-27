# Rebuild the full document set.
# Requires: tectonic, python3 + matplotlib, poppler-utils (pdftocairo).
DOCS = scrubber_thesis scrubber_technical_doc scrubber_report scrubber_thesis_gr scrubber_defense
FIGS = fig_sbu_mbu fig_mbu_distance fig_multiplicity fig_direction fig_column \
       fig_word fig_heatmap fig_vectors fig_atlas fig_timeseries

all: figures gr_abstract.pdf $(addsuffix .pdf,$(DOCS))

figures:
	python3 cernfigs_pro.py
	# normalize matplotlib PDFs (raw output disturbs TeX line spacing)
	for f in $(addsuffix .pdf,$(FIGS)); do \
	  pdftocairo -pdf $$f /tmp/n_$$f && mv /tmp/n_$$f $$f; done

gr_abstract.pdf: gr_abstract.tex
	tectonic $<

scrubber_thesis.pdf: scrubber_thesis.tex gr_abstract.pdf
	tectonic $<

%.pdf: %.tex
	tectonic $<

clean:
	rm -f $(addsuffix .pdf,$(DOCS)) gr_abstract.pdf

.PHONY: all figures clean
