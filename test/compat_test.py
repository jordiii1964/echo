from pathlib import Path

import requests

from config import settings
from utils import start, stop, wait_ready, get_pair, request_pair, raw_request


class TestBasicRequests:
    """Verifies status codes and response bodies match on both images for common paths."""

    def test_root_200(self):
        baseline, patched = get_pair("/")
        assert baseline.status_code == 200, f"baseline status {baseline.status_code}"
        assert patched.status_code == 200, f"patched status {patched.status_code}"

    def test_root_body_matches(self):
        baseline, patched = get_pair("/")
        assert baseline.text == patched.text

    def test_root_contains_welcome(self):
        baseline, patched = get_pair("/")
        for name, resp in [("baseline", baseline), ("patched", patched)]:
            assert "Welcome to nginx" in resp.text, f"{name}: missing welcome text"

    def test_404_status_matches(self):
        baseline, patched = get_pair("/does-not-exist")
        assert baseline.status_code == patched.status_code == 404

    def test_404_body_matches(self):
        baseline, patched = get_pair("/does-not-exist")
        assert baseline.text == patched.text


class TestHeaders:
    """Verifies HTTP response headers are identical on both images."""

    def test_server_header_present(self):
        baseline, patched = get_pair("/")
        for name, resp in [("baseline", baseline), ("patched", patched)]:
            server = resp.headers.get("Server", "")
            assert server.startswith("nginx"), f"{name}: unexpected Server header: {server!r}"

    def test_content_type_html(self):
        baseline, patched = get_pair("/")
        for name, resp in [("baseline", baseline), ("patched", patched)]:
            ct = resp.headers.get("Content-Type", "")
            assert "text/html" in ct, f"{name}: Content-Type={ct!r}"

    def test_content_type_matches(self):
        for path in ["/", "/does-not-exist"]:
            baseline, patched = get_pair(path)
            assert baseline.headers.get("Content-Type") == patched.headers.get("Content-Type"), (
                f"Content-Type mismatch for {path}: "
                f"baseline={baseline.headers.get('Content-Type')!r} "
                f"patched={patched.headers.get('Content-Type')!r}"
            )


class TestHTTPMethods:
    """Verifies HEAD and POST behave identically on both images."""

    def test_head_root_200(self):
        baseline, patched = request_pair("HEAD", "/")
        assert baseline.status_code == patched.status_code == 200
        assert len(baseline.content) == 0
        assert len(patched.content) == 0

    def test_head_content_length_present(self):
        baseline, patched = request_pair("HEAD", "/")
        assert "Content-Length" in baseline.headers
        assert "Content-Length" in patched.headers

    def test_large_post_status_matches(self):
        payload = b"x" * (1 << 20)
        baseline = requests.post(f"{settings.baseline_url}/", data=payload, timeout=10)
        patched = requests.post(f"{settings.patched_url}/", data=payload, timeout=10)
        assert baseline.status_code == patched.status_code


class TestEncoding:
    """Verifies gzip encoding negotiation behaves identically on both images."""

    def test_gzip_same_status(self):
        baseline, patched = get_pair("/", headers={"Accept-Encoding": "gzip"})
        assert baseline.status_code == patched.status_code

    def test_gzip_content_encoding(self):
        baseline, patched = get_pair("/", headers={"Accept-Encoding": "gzip"})
        baseline_enc = baseline.headers.get("Content-Encoding", "identity")
        patched_enc = patched.headers.get("Content-Encoding", "identity")
        assert baseline_enc == patched_enc, (
            f"Content-Encoding mismatch: baseline={baseline_enc!r} patched={patched_enc!r}"
        )


class TestEdgeCases:
    """Verifies both images handle malformed and non-standard requests the same way."""

    def test_malformed_request_returns_400(self):
        baseline_code = raw_request(settings.baseline_port, b"GARBAGE\r\n\r\n")
        patched_code = raw_request(settings.patched_port, b"GARBAGE\r\n\r\n")
        assert baseline_code == patched_code
        assert baseline_code in (400, 408, 0)

    def test_missing_host_header(self):
        baseline_code = raw_request(settings.baseline_port, b"GET / HTTP/1.0\r\n\r\n")
        patched_code = raw_request(settings.patched_port, b"GET / HTTP/1.0\r\n\r\n")
        assert baseline_code == patched_code


FIXTURES_DIR = Path(__file__).parent / "fixtures"


class TestCustomConfig:
    """Verifies a custom nginx.conf bind-mounted at runtime works identically on both images."""

    def test_custom_config_responses(self):
        baseline_port, patched_port = 18082, 18083
        custom_baseline, custom_patched = "compat-custom-base", "compat-custom-patched"
        cfg_path = str(FIXTURES_DIR / "custom.conf")

        start(settings.baseline_image, baseline_port, custom_baseline,
              extra_args=["-v", f"{cfg_path}:/etc/nginx/nginx.conf:ro"])
        start(settings.patched_image, patched_port, custom_patched,
              extra_args=["-v", f"{cfg_path}:/etc/nginx/nginx.conf:ro"])
        try:
            wait_ready(f"http://localhost:{baseline_port}")
            wait_ready(f"http://localhost:{patched_port}")

            for path, expected_body in [("/healthz", "ok\n"), ("/", "hello\n")]:
                baseline = requests.get(f"http://localhost:{baseline_port}{path}", timeout=5)
                patched = requests.get(f"http://localhost:{patched_port}{path}", timeout=5)
                assert baseline.status_code == patched.status_code == 200
                assert baseline.text == patched.text == expected_body
        finally:
            stop(custom_baseline)
            stop(custom_patched)
