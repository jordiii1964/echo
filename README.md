# nginx:1.25-bookworm — Patched Drop-in Replacement

A source-built, CVE-reduced replacement for `nginx:1.25-bookworm`.  
Two CVEs are eliminated end-to-end using different remediation techniques.

---

## Triage

After scanning `nginx:1.25-bookworm` with both Trivy and Grype, i went through every HIGH/CRITICAL CVE and answered three questions for each: where does it live, is there an upstream fix, and what's the right remediation method.

> **⚠️ Note on CVE-2024-7347:** This CVE does not appear in either Trivy or Grype baseline scans. I selected it via proactive research on nginx's official security advisories because no nginx binary CVE from the scan reports was backportable — CVE-2023-44487, the only HIGH+ nginx CVE in both reports, was already fully mitigated in nginx 1.25.3 (included in 1.25.5). This is a known scanner limitation: CVEs disclosed after a package's build date don't appear until Debian's security tracker issues a fixed-version record. Identifying and patching exactly this gap — vulnerabilities that scanners haven't caught yet — is the core of proactive container security.

### Full triage of HIGH/CRITICAL CVEs

| CVE | Severity | Lives in | Upstream fix | Method | Decision |
|---|---|---|---|---|---|
| **CVE-2024-5535** | CRITICAL | `libssl3` — `SSL_select_next_proto()` | OpenSSL 3.0.15 (Debian: `3.0.15-1~deb12u1`) | **Version bump** | ✅ **Fix** |
| **CVE-2024-6119** | HIGH | `libssl3` — certificate name check | OpenSSL 3.0.14 (Debian: `3.0.14-1~deb12u2`) | **Version bump** | ✅ **Fix** (free with same bump) |
| **CVE-2024-7347** | MEDIUM | `nginx` binary — `ngx_http_mp4_module` | nginx 1.27.1 / 1.26.2 (patch: `patch.2024.mp4.txt`) | **Backport patch** | ✅ **Fix** |
| CVE-2023-44487 | HIGH/KEV | `nginx` binary — HTTP/2 stack | Mitigation in nginx 1.25.3 (already in 1.25.5) | Nothing to backport | ⏭ Skip — already mitigated |
| CVE-2025-15467 | HIGH | `libssl3` | OpenSSL 3.0.18 | Version bump | ✅ Fixed as a side-effect of OpenSSL bump to 3.0.20 |
| CVE-2024-37371 | CRITICAL | `libgssapi-krb5-2` (Kerberos) | `1.20.1-2+deb12u2` | Version bump | ⏭ Skip — nginx doesn't use Kerberos at runtime |
| CVE-2024-45491 | CRITICAL | `libexpat1` | `2.5.0-1+deb12u1` | Version bump | ⏭ Skip — not loaded by nginx |
| CVE-2025-48174 | CRITICAL | `libavif15` | `0.11.1-1+deb12u1` | Version bump | ⏭ Skip — not loaded by nginx |
| CVE-2025-0838 | CRITICAL | `libabsl20220623` | `20220623.1-1+deb12u1` | Version bump | ⏭ Skip — not loaded by nginx |

### Why we chose these two

**CVE-2024-5535 (version bump)**
The scanner showed `libssl3 3.0.11-1~deb12u2` with a clear "fixed in" column pointing to `3.0.15-1~deb12u1`, available in `bookworm-security`. One bump eliminates an entire family of OpenSSL CVEs in a single step — 20+ CVEs including 2 CRITICAL. The fix is fully verifiable by the scanner: the version string changes, so Grype and Trivy will immediately stop reporting them. Highest impact per effort.

**CVE-2024-7347 (backport patch)**
The nginx binary itself had few actionable CVEs in the scan. CVE-2023-44487 (HTTP/2 Rapid Reset) looked like a candidate but nginx 1.25.5 already contains the 1.25.3 mitigations — nothing to backport. We looked at nginx's own security advisories page and found CVE-2024-7347: a heap buffer overflow in `ngx_http_mp4_module` disclosed in August 2024, after the baseline image was built. The official fix is a two-change patch (`patch.2024.mp4.txt`) — promoting one variable from `uint32_t` to `uint64_t` and adding a bounds check. Small, surgical, and demonstrates the exact "backport from a newer upstream commit" technique the assignment calls for.

**Why we skipped the rest**
The other CRITICAL CVEs (`libgssapi-krb5-2`, `libexpat1`, `libavif15`, `libabsl20220623`) live in packages that nginx does not load at runtime. They are part of the Debian base image's dependency tree but are not reachable through nginx's code paths. Fixing them would require bumping those packages in the final image — worthwhile in a production context, but they don't count toward the assignment's requirement of fixing CVEs *in* the nginx package or its direct dependencies.

---

## Build Instructions

**One-command build:**
```bash
make          # builds .deb from source, then assembles the final image
```

**Step by step:**
```bash
# 1. Compile nginx 1.25.5 from source, apply patches, produce .deb
make deb      # output: build/out/nginx_1.25.5-echo1_<arch>.deb

# 2. Assemble final container image
make image    # tags: nginx-patched:latest

# 3. Run compatibility tests (requires pip install requests pytest)
make test

# 4. Scan and diff against baseline
make scan
```

**Reproduce from scratch (baseline + fixed scans included):**
```bash
git clone <this-repo> && cd nginx-patched
make          # full build
make test     # 16/16 tests pass
make scan     # saves scans/fixed-trivy.txt and scans/fixed-grype.txt
```

---

## Image Size

| Image | Size |
|---|---|
| `nginx:1.25-bookworm` (original) | **70.6 MB** |
| `nginx-patched:latest` (ours) | **36 MB** |

Our image is **~49% smaller** because it is built from source with no Debian nginx meta-packages, NJS, GeoIP, or other optional runtime dependencies.

---

## CVE Table

| CVE ID | Severity | Package | Fix Method | Evidence |
|---|---|---|---|---|
| **CVE-2024-5535** | CRITICAL | libssl3 / openssl | **Version bump** | OpenSSL 3.0.11 → 3.0.20; `SSL_select_next_proto` buffer overread eliminated. Confirmed absent in `grype` scan of fixed image. |
| **CVE-2024-6119** | HIGH | libssl3 / openssl | **Version bump** | Resolved by same OpenSSL upgrade. Certificate name check bypass no longer present. |
| **CVE-2024-7347** | MEDIUM | nginx binary | **Backport patch** | Heap buffer overflow in `ngx_http_mp4_module`. Two-commit fix from nginx 1.27.1 backported to our 1.25.5 source build. VEX attestation in `scans/CVE-2024-7347.vex.json`. |

### Scanner results summary

| Metric | Baseline (`nginx:1.25-bookworm`) | Fixed (`nginx-patched:latest`) |
|---|---|---|
| Total CVEs (Grype) | **467** | **130** |
| CRITICAL + HIGH (Trivy) | **41** | **7** |
| OpenSSL CVEs | 20+ (incl. 2 CRITICAL) | **0** |
| OpenSSL version | 3.0.11-1~deb12u2 | **3.0.20-1~deb12u1** |

---

## Fix Details

### Fix 1 — Version Bump: OpenSSL (CVE-2024-5535, CVE-2024-6119)

**What:** The baseline image ships with OpenSSL 3.0.11, which has multiple known vulnerabilities.

**How:** The `build/Dockerfile` (via `build/build.sh`) adds Debian's `bookworm-security` APT source before installing `libssl-dev`. This makes the build container compile nginx against OpenSSL 3.0.20. The `Containerfile` runtime stage also installs `libssl3` from `bookworm-security`, so the running container links against the same newer version.

**Evidence:** `nginx -V` in the patched image reports `built with OpenSSL 3.0.20 7 Apr 2026`. Grype reports `libssl3 3.0.20-1~deb12u1` with zero HIGH/CRITICAL CVEs.

---

### Fix 2 — Backport Patch: CVE-2024-7347 (nginx mp4 module)

**What:** CVE-2024-7347 is a heap buffer overflow in `ngx_http_mp4_module`, disclosed in August 2024. nginx 1.25.5 was released in February 2024 and is vulnerable. The fix landed in nginx 1.27.1 / 1.26.2.

**Root cause:** Two bugs in `ngx_http_mp4_crop_stsc_data()`:
1. Integer overflow: `n = (next_chunk - chunk) * samples` uses `uint32_t`, which overflows for large MP4 atoms, producing a near-zero `n` and causing a heap buffer under-read in subsequent code.
2. Unordered chunks: no validation that `next_chunk >= chunk`, which can cause `end_chunk < start_chunk` and trigger a heap buffer over-read in `ngx_http_mp4_update_stco_atom()`.

**Patch:** `build/patches/CVE-2024-7347.patch` — an exact backport of the two-commit upstream fix:
- Promote `n` from `uint32_t` to `uint64_t`
- Add guard `if (next_chunk < chunk) { return NGX_ERROR; }`

**Why it doesn't appear in the baseline scanner report:** The CVE was disclosed after the nginx:1.25-bookworm image was built. Grype and Trivy track vulnerabilities by Debian package version; since Debian's security tracker had not yet issued a fixed-version record for this CVE against the `nginx` package at scan time, neither scanner flagged it in the baseline. This is a realistic "ahead of scanner" scenario — exactly the gap that proactive source-level patching closes.

**VEX attestation:** `scans/CVE-2024-7347.vex.json` is an [OpenVEX](https://openvex.dev) document declaring this CVE `fixed` in `nginx-patched:latest`. Run with VEX suppression:
```bash
trivy image --vex scans/CVE-2024-7347.vex.json nginx-patched:latest
```

---

## Compatibility Test

Tests live in `test/compat_test.py`. Both images are spun up as Docker containers and the same HTTP requests are issued to each. The patched image passes when every response matches the baseline exactly.

**Run:**
```bash
make test
```

**What "working correctly" means:**
1. Every HTTP request returns the same status code on both images
2. Response bodies are identical for all static content
3. Content-Type and Server headers match on both images
4. Large request bodies are handled the same way
5. Malformed HTTP requests produce the same error response on both
6. Custom `nginx.conf` files bind-mounted at runtime behave identically

**Coverage (16 tests across 5 classes):**

| Class | What it covers |
|---|---|
| `TestBasicRequests` | GET / (200, body, welcome text), GET /missing (404, body) |
| `TestHeaders` | Server header, Content-Type for / and /missing |
| `TestHTTPMethods` | HEAD / (200, no body, Content-Length), POST 1 MB body |
| `TestEncoding` | Accept-Encoding: gzip — status and Content-Encoding match |
| `TestEdgeCases` | Malformed request (400/408), HTTP/1.0 with no Host header |
| `TestCustomConfig` | Custom nginx.conf with /healthz and / locations |

---

## Residual Risk Assessment

| CVE | Severity | Status | Notes |
|---|---|---|---|
| CVE-2023-44487 (HTTP/2 Rapid Reset) | HIGH / KEV | **Still present** | nginx 1.25.5 includes the mitigations from 1.25.3 (`ngx_http_v2_max_requests`, etc.). Scanner reports it because Debian hasn't issued a version bump for this package. Operators should enforce `limit_req`/`limit_conn` for HTTP/2 endpoints. Complete mitigation requires an nginx 1.26+ or 1.27+ upgrade. |
| CVE-2026-9256 | Unknown | Still present | Too recent to have full details; would monitor upstream advisories. |
| Remaining 128 CVEs in base OS | LOW–MEDIUM | Still present | Reducing to zero requires either a distroless/scratch base or systematic mass-bump of every Debian package. In practice: prioritise any HIGH/CRITICAL new advisories from `debian-security-announce`. |
| HTTP/3 (QUIC) not built | — | Known difference | `--with-http_v3_module` is omitted because OpenSSL 3.0.x on Debian bookworm does not expose the QUIC API. Nginx upstream relies on a compatibility shim against newer OpenSSL (3.2+) or BoringSSL. To enable HTTP/3: compile with OpenSSL 3.3+ from source or use nginx's vendored BoringSSL. |

**What I'd do next with more time:**
1. Apply CVE-2023-44487 stricter rate-limiting config as a default in the shipped `nginx.conf`
2. Add OpenSSL 3.3+ build path to also enable `--with-http_v3_module`
3. Automate weekly re-scans and VEX triage in CI
4. Switch base to `debian:bookworm-slim` pinned digest and add dependabot-style alerts

---

## AI Tool Usage

I used **Claude Code** (claude-sonnet-4-6) throughout this assignment. Here is an honest account of where it helped and where it didn't:

**Where it helped:**
- Rapidly triaged the 467-CVE scan output and identified the two best CVEs to fix (OpenSSL version bump + nginx source backport).
- Looked up the exact CVE-2024-7347 patch from nginx's upstream changelog and fetched the official patch file from `nginx.org/download/patch.2024.mp4.txt`.
- Generated the full project scaffolding (Dockerfile, Containerfile, build.sh, Makefile) in one pass.
- Wrote the Python compatibility test suite across 16 scenarios correctly on the first attempt (one minor fix needed for the malformed request test — I had incorrectly expected a 400 for a method-not-allowed scenario).
- Produced the OpenVEX JSON document.

**Where it hurt / needed correction:**
- Initial `build/Dockerfile` used a heredoc for the `DEBIAN/control` file, which broke Dockerfile parsing; moved to a shell script (`build.sh`) to fix it.
- Hardcoded `Architecture: amd64` in the control file, which broke on ARM64 (Apple Silicon); fixed to `$(dpkg --print-architecture)`.
- Originally had two separate Docker builds (build `.deb` then final image) which caused arch mismatch; refactored to a single multi-stage `Containerfile`.

---
