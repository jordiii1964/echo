# nginx:1.25-bookworm — Patched Drop-in Replacement

A source-built replacement for `nginx:1.25-bookworm` with 2 CVEs fixed — one by version bump, one by backporting a patch from a newer upstream commit.

---

## Build Instructions

```bash
make              # builds .deb from source + assembles the final image (default)
make deb          # compile nginx from source only, output .deb to build/out/
make image        # build the final container image (requires deb)
make test         # run compatibility tests against both images 
make scan         # scan the fixed image with Trivy + Grype and diff against baseline
make scan-baseline # scan the original nginx:1.25-bookworm and save to scans/
make clean        # remove build artifacts and the local Docker image
```

---

## Image Size

| Image | Size |
|---|---|
| `nginx:1.25-bookworm` (original) | **70.6 MB** |
| `nginx-patched:latest` (ours) | **36 MB** |

~49% smaller — no NJS, GeoIP, or Debian meta-packages bundled in.

---

## CVE Table

| CVE ID | Severity | Fix Method | Evidence |
|---|---|---|---|
| **CVE-2024-5535** | CRITICAL | Version bump | OpenSSL 3.0.11 → 3.0.20; `SSL_select_next_proto` buffer overread gone. [NVD](https://nvd.nist.gov/vuln/detail/CVE-2024-5535) · [OpenSSL advisory](https://openssl-library.org/news/secadv/20240627.txt) · confirmed absent in `scans/fixed-grype.txt` |
| **CVE-2024-6119** | HIGH | Version bump | Same OpenSSL upgrade. Certificate name-check bypass eliminated. [NVD](https://nvd.nist.gov/vuln/detail/CVE-2024-6119) |
| **CVE-2024-7347** | MEDIUM | Backport patch | Heap overflow in `ngx_http_mp4_module`. [nginx advisory](https://nginx.org/en/security_advisories.html) · patch in `build/patches/CVE-2024-7347.patch` · VEX in `scans/CVE-2024-7347.vex.json` |

### Before vs. After

| | Baseline | Fixed |
|---|---|---|
| Total CVEs (Grype) | 467 | 130 |
| CRITICAL + HIGH (Trivy) | 41 | 7 |
| OpenSSL CVEs | 20+ | 0 |

---

## Why These Two?

The goal was to pick CVEs where the fix is meaningful — not just removing a number from a scan report, but actually closing a real attack surface in the running container.

**CVE-2024-5535 — version bump**
The scanner showed `libssl3 3.0.11` with a clear "fixed in" version available in `bookworm-security`. OpenSSL is loaded by nginx at runtime — every HTTPS connection goes through it — so this is a real exposure. One version bump eliminates 20+ CVEs including 2 CRITICAL, and the fix is immediately verifiable because the version string changes. Highest impact per effort.

**CVE-2024-7347 — backport patch**
For the backport requirement, I needed a CVE in code nginx actually executes. CVE-2023-44487 (HTTP/2 Rapid Reset) was the obvious candidate from the scan, but 1.25.5 already includes the mitigations from 1.25.3 — nothing left to patch. I went to nginx's own security advisories and found CVE-2024-7347: a heap overflow in `ngx_http_mp4_module`, disclosed in August 2024 after the baseline image was built (which is why scanners never flagged it). The fix is two small, surgical changes. A realistic "ahead of scanner" scenario.

**Why skip the other CRITICALs?**
The scan flagged several other CRITICAL packages — `libgssapi-krb5-2` (Kerberos), `libexpat1` (XML parser), `libavif15` (image codec), `libabsl20220623` (Google base library). These are installed as transitive Debian dependencies, but nginx never loads them at runtime. They're not in nginx's module list, not in its dependency chain, and not reachable through any HTTP request. Bumping them would reduce the scanner number but wouldn't close any real attack surface in this container — which is not the point of the exercise.

---

## Residual Risk

| CVE | Status | Notes |
|---|---|---|
| CVE-2023-44487 (HTTP/2 Rapid Reset) | Still present | 1.25.5 has the 1.25.3 mitigations but Debian hasn't issued a version bump. Enforce `limit_req`/`limit_conn` for HTTP/2; full fix needs nginx 1.26+. |
| CVE-2026-9256 | Still present | Too recent for full details — monitor upstream. |
| ~128 remaining base OS CVEs | Still present | All LOW–MEDIUM. Eliminating them entirely would require a distroless base or mass package bumps. |
| HTTP/3 not built | Known gap | OpenSSL 3.0.x doesn't expose the QUIC API. Would need OpenSSL 3.3+ or BoringSSL. |

**What I'd do next:** tighten HTTP/2 rate-limit defaults, add an OpenSSL 3.3+ build path for QUIC, wire up weekly re-scans in CI.

---

## Compatibility Test

Tests are in `test/compat_test.py`. Both images start side by side; the same HTTP requests go to each. If anything differs — status, headers, body — the test fails.

| Test class | Covers |
|---|---|
| `TestBasicRequests` | GET / (200 + welcome body), GET /missing (404) |
| `TestHeaders` | Server header, Content-Type |
| `TestHTTPMethods` | HEAD /, POST with 1 MB body |
| `TestEncoding` | gzip — status and Content-Encoding |
| `TestEdgeCases` | Malformed request, HTTP/1.0 without Host header |
| `TestCustomConfig` | Custom `nginx.conf` with `/healthz` route |

---

## Surprises & What I'd Do Differently

**What surprised me:**
- Neither Grype nor Trivy flagged a single nginx binary CVE that was actually backportable. CVE-2023-44487 looked like the obvious candidate, but 1.25.5 already shipped the mitigations. I had to go dig through nginx's own security advisories to find something worth patching — which turned out to be a more realistic exercise than using whatever the scanner handed me.
- Scanners genuinely won't reflect a backported fix unless the version string changes. I knew this in theory but seeing it play out concretely — patching the source, rebuilding, rescanning, and watching the CVE still appear — made the VEX workflow feel necessary rather than academic.
- The final image came out ~49% smaller than the original without specifically trying to minimize it. Just building from source without Debian's nginx meta-packages drops a lot of weight.

**What I'd do differently with more time:**
- **Automate VEX triage in CI:** Right now the VEX JSON is manually crafted. I'd integrate this into the pipeline to generate VEX attestations automatically whenever a backported patch is applied.
- **Unlock HTTP/3:** The build skips `--with-http_v3_module` because Debian Bookworm's OpenSSL 3.0.x lacks the QUIC API. I'd compile against OpenSSL 3.3+ to enable HTTP/3.
- **Non-root container hardening:** nginx requires root to bind ports 80/443 by default. For a production Kubernetes environment I'd refactor the container to run entirely as an unprivileged user using `CAP_NET_BIND_SERVICE`.

---

## AI Tool Usage

Claude Code helped me writing the code: triaging 467 CVEs, finding CVE-2024-7347 through nginx's security advisories (also manually checked to make sure), building the scaffolding (Dockerfile, build.sh, Containerfile, Makefile), writing the test suite, and generating the VEX document.

Where it needed correction: heredoc syntax in the Dockerfile broke parsing (moved logic to `build.sh`), hardcoded `amd64` architecture broke on Apple Silicon (fixed to `$(dpkg --print-architecture)`), and two separate Docker builds caused arch mismatches (refactored to a single multi-stage `Containerfile`), pythonic test stracture.

Gemini was used as a second opinion when I suspected Claude Code was overengineering things. I was right — it had generated a manual `rootfs/` directory, copying config files by hand instead of just pulling them from the upstream image with `COPY --from`. That's unnecessary work that also introduces drift risk. The issue was partially addressed; using `COPY --from=upstream` throughout is what I'd do with more time.

Using two models worked well here — having one review the other's output caught things that neither prompting nor testing alone would have surfaced.
