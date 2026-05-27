.PHONY: test clean

BASELINE_IMAGE ?= nginx:1.25-bookworm
PATCHED_IMAGE  ?= nginx-patched:latest

test:
	pip install -q -r requirements.txt
	BASELINE_IMAGE=$(BASELINE_IMAGE) \
	PATCHED_IMAGE=$(PATCHED_IMAGE) \
	pytest compat_test.py -v

clean:
	find . -name '__pycache__' -exec rm -rf {} + 2>/dev/null; true
