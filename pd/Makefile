# Physical design (sky130, OpenLane 2 in Docker): make check | install | smoke | layout | report | png | gui
OL_VER  ?= 2.3.10
VENV    ?= $(HOME)/ol2-venv
OL      ?= $(VENV)/bin/openlane
IMG     ?= ghcr.io/efabless/openlane2:$(OL_VER)
PDK_ROOT?= $(HOME)/.volare
DESIGN  ?= axi_lite_to_apb
TAG     ?= main

PD_DIR  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
ROOT    := $(abspath $(PD_DIR)/..)
RUN     := $(PD_DIR)/$(DESIGN)/runs/$(TAG)
GDS     := $(RUN)/final/gds/$(DESIGN).gds
PNG     := $(PD_DIR)/$(DESIGN)/$(DESIGN)_$(TAG)

.PHONY: help check install smoke layout report png gui clean

help:
	@echo "make check    - check WSL: RAM, disk, python, docker, openlane"
	@echo "make install  - pip install openlane==$(OL_VER) into $(VENV)"
	@echo "make smoke    - pull the Docker image + sky130 PDK, run the built-in smoke test"
	@echo "make layout   - RTL-to-GDS for $(DESIGN) -> $(DESIGN)/runs/$(TAG)/final"
	@echo "make report   - area / timing / power / DRC / LVS table (also saved as report.md)"
	@echo "make png      - render the GDS to $(DESIGN)/$(DESIGN)_$(TAG)_{full,metal,cells,zoom}.png"
	@echo "make gui      - open the last run in KLayout (needs WSLg)"

check:
	@OL_VER=$(OL_VER) VENV=$(VENV) bash $(PD_DIR)/scripts/check_env.sh

install:
	python3 -m venv $(VENV)
	$(VENV)/bin/pip install --upgrade pip
	$(VENV)/bin/pip install openlane==$(OL_VER)
	$(OL) --version

smoke:
	cd $(HOME) && $(OL) --dockerized --smoke-test

# run from the repo root so the container also mounts rtl/
layout:
	cd $(ROOT) && $(OL) --dockerized --run-tag $(TAG) --overwrite pd/$(DESIGN)/config.json
	@$(MAKE) --no-print-directory report

report:
	@python3 $(PD_DIR)/scripts/report.py $(RUN)

png:
	@test -f $(GDS) || (echo "no $(GDS): run make layout first"; exit 1)
	docker run --rm -u $$(id -u):$$(id -g) -v $(ROOT):$(ROOT) -v $(PDK_ROOT):$(PDK_ROOT) -w $(ROOT) $(IMG) \
	  klayout -zz -r $(PD_DIR)/scripts/render.py -rd gds=$(GDS) -rd out=$(PNG) \
	  -rd lyp=$(PDK_ROOT)/sky130A/libs.tech/klayout/tech/sky130A.lyp

gui:
	cd $(ROOT) && $(OL) --dockerized --last-run --flow OpenInKLayout pd/$(DESIGN)/config.json

clean:
	cd $(PD_DIR) && rm -rf ./$(DESIGN)/runs
