import pytest

from config import settings
from utils import start, stop, wait_ready


@pytest.fixture(scope="session", autouse=True)
def nginx_containers():
    start(settings.baseline_image, settings.baseline_port, "compat-baseline")
    start(settings.patched_image, settings.patched_port, "compat-patched")
    try:
        wait_ready(settings.baseline_url)
        wait_ready(settings.patched_url)
        yield
    finally:
        stop("compat-baseline")
        stop("compat-patched")
