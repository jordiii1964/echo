import socket
import subprocess
import time

import requests

from config import settings


def stop(name: str) -> None:
    subprocess.run(["docker", "rm", "-f", name], capture_output=True)


def start(image: str, port: int, name: str, extra_args: list[str] | None = None) -> None:
    stop(name)
    cmd = ["docker", "run", "-d", "--rm", "--name", name, f"-p{port}:80"]
    if extra_args:
        cmd.extend(extra_args)
    cmd.append(image)
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(f"docker run {image}: {result.stderr}")


def wait_ready(url: str, timeout: int | None = None) -> None:
    deadline = time.monotonic() + (timeout or settings.startup_timeout)
    last_err = None
    while time.monotonic() < deadline:
        try:
            requests.get(f"{url}/", timeout=2)
            return
        except requests.RequestException as e:
            last_err = e
            time.sleep(0.2)
    raise TimeoutError(f"{url} not ready after {timeout}s: {last_err}")


def get_pair(path: str, **kwargs):
    baseline = requests.get(f"{settings.baseline_url}{path}", **kwargs)
    patched = requests.get(f"{settings.patched_url}{path}", **kwargs)
    return baseline, patched


def request_pair(method: str, path: str, **kwargs):
    baseline = requests.request(method, f"{settings.baseline_url}{path}", **kwargs)
    patched = requests.request(method, f"{settings.patched_url}{path}", **kwargs)
    return baseline, patched


def raw_request(port: int, raw: bytes) -> int:
    with socket.create_connection(("localhost", port), timeout=5) as sock:
        sock.sendall(raw)
        sock.shutdown(socket.SHUT_WR)
        data = b""
        try:
            sock.settimeout(3)
            while chunk := sock.recv(512):
                data += chunk
                if b"\r\n" in data:
                    break
        except (socket.timeout, OSError):
            pass
    if not data:
        return 0
    try:
        return int(data.split(b" ")[1])
    except (IndexError, ValueError):
        return 0
