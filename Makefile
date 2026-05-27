.PHONY: all deb image scan scan-fixed test clean help

NGINX_VERSION  := 1.25.5
IMAGE_NAME     := nginx-patched
IMAGE_TAG      := latest
DEB_OUT        := build/out/nginx_$(NGINX_VERSION)-echo1_$(shell dpkg --print-architecture 2>/dev/null || echo amd64).deb

all: image

# ── Step 1: compile nginx from source and produce the .deb ──────────────────
# Runs inside a debian:bookworm-slim build container; output is exported via
# --output to build/out/. The build container installs libssl-dev from
# bookworm-security, so the resulting binary links against OpenSSL 3.0.14+.
deb:
	mkdir -p build/out
	docker build \
		--file build/Dockerfile \
		--target export \
		--output type=local,dest=build/out \
		build/

# ── Step 2: assemble the final container image from the .deb ────────────────
image:
	docker build \
		--file Containerfile \
		--tag $(IMAGE_NAME):$(IMAGE_TAG) \
		.

# ── Scanning ────────────────────────────────────────────────────────────────
# Scan the unmodified upstream image and save reports to scans/.
scan-baseline:
	mkdir -p scans
	trivy image nginx:$(NGINX_VERSION)-bookworm > scans/baseline-trivy.txt 2>&1
	grype     nginx:$(NGINX_VERSION)-bookworm > scans/baseline-grype.txt 2>&1

# Scan our patched image and diff against the baseline.
scan-fixed: image
	mkdir -p scans
	trivy image $(IMAGE_NAME):$(IMAGE_TAG) > scans/fixed-trivy.txt 2>&1
	grype     $(IMAGE_NAME):$(IMAGE_TAG) > scans/fixed-grype.txt 2>&1
	@echo ""
	@echo "── Trivy diff (CVEs removed) ──────────────────"
	@diff scans/baseline-trivy.txt scans/fixed-trivy.txt | grep '^<' | head -30 || true
	@echo ""
	@echo "── Trivy diff (VEX suppression) ───────────────"
	trivy image --vex scans/CVE-2024-7347.vex.json $(IMAGE_NAME):$(IMAGE_TAG) \
		> scans/fixed-vex-trivy.txt 2>&1 || true

scan: scan-fixed

# ── Tests ───────────────────────────────────────────────────────────────────
test: image
	$(MAKE) -C test test \
		BASELINE_IMAGE=nginx:$(NGINX_VERSION)-bookworm \
		PATCHED_IMAGE=$(IMAGE_NAME):$(IMAGE_TAG)

# ── Housekeeping ────────────────────────────────────────────────────────────
clean:
	rm -rf build/out scans/fixed*.txt
	docker rmi $(IMAGE_NAME):$(IMAGE_TAG) 2>/dev/null || true
	$(MAKE) -C test clean

help:
	@echo "Targets:"
	@echo "  make          — build .deb + final image (default)"
	@echo "  make deb      — compile nginx from source, produce .deb in build/out/"
	@echo "  make image    — build final container image (requires deb)"
	@echo "  make test     — run Python compatibility test suite"
	@echo "  make scan     — scan fixed image and diff against baseline"
	@echo "  make clean    — remove build artifacts and docker image"
