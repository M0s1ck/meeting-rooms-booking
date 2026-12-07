#!/usr/bin/env bash
set -euo pipefail

namespace=meeting-backend-dev
pod=meeting-alerts-demo

kubectl -n "$namespace" get deployment meeting-dev -o json |
  DEMO_POD="$pod" python3 -c '
import json, os, sys

template = json.load(sys.stdin)["spec"]["template"]
metadata = template["metadata"]
metadata["name"] = os.environ["DEMO_POD"]
metadata["labels"]["app.kubernetes.io/instance"] = os.environ["DEMO_POD"]
spec = template["spec"]
spec["restartPolicy"] = "Never"
spec["activeDeadlineSeconds"] = 600
container = spec["containers"][0]
container.setdefault("env", []).extend([
    {"name": "SLO_DEMO_FILE", "value": "/tmp/meeting-alert-mode"},
    {"name": "HTTP_READ_TIMEOUT", "value": "105s"},
])
json.dump({"apiVersion": "v1", "kind": "Pod", "metadata": metadata, "spec": spec}, sys.stdout)
' | kubectl -n "$namespace" create -f -

trap 'kubectl -n "$namespace" delete pod "$pod" --ignore-not-found --wait=false' EXIT
kubectl -n "$namespace" wait --for=condition=Ready pod/"$pod" --timeout=90s
ip=$(kubectl -n "$namespace" get pod "$pod" -o jsonpath='{.status.podIP}')

python3 -u - "$namespace" "$pod" "$ip" <<'PY'
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
from datetime import datetime, timedelta, timezone
import json
import socket
import subprocess
import sys
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

namespace, pod, ip = sys.argv[1:]
moscow = timezone(timedelta(hours=3))


def log(message):
    print(datetime.now(moscow).isoformat(timespec="seconds"), message, flush=True)


def open_request(url, **kwargs):
    return urlopen(Request(url, **kwargs), timeout=5)


with open_request(
    f"http://{ip}:8080/dummyLogin",
    data=b'{"role":"user"}',
    headers={"Content-Type": "application/json"},
) as response:
    token = json.load(response)["token"]


def phase(mode, seconds, expected_status):
    subprocess.run(
        ["kubectl", "-n", namespace, "exec", pod, "--", "sh", "-c",
         'printf "%s\\n" "$1" > /tmp/meeting-alert-mode', "sh", mode],
        check=True,
    )
    start = time.monotonic()
    statuses = Counter()
    timings = []
    while time.monotonic() < start + seconds:
        request_start = time.monotonic()
        try:
            with open_request(
                f"http://{ip}:8080/rooms/list",
                headers={"Authorization": f"Bearer {token}"},
            ) as response:
                status = response.status
        except HTTPError as error:
            status = error.code
            error.close()
        elapsed = time.monotonic() - request_start
        statuses[status] += 1
        timings.append(elapsed)
        if len(timings) == 1:
            log(f"{mode}: HTTP {status}, {elapsed:.3f} s")
            if status != expected_status or (mode == "slow" and elapsed < 0.5):
                raise RuntimeError("Unexpected response, check the demo image and configuration")
        time.sleep(max(0, 1 - elapsed))
    log(f"{mode} complete: {dict(statuses)}, median {sorted(timings)[len(timings)//2]:.3f} s")


def hold_connections():
    # One goroutine per incomplete request. The sockets only reach the demo pod.
    with ExitStack() as stack:
        for _ in range(240):
            conn = stack.enter_context(socket.create_connection((ip, 8080), timeout=2))
            conn.sendall(b"GET /rooms/list HTTP/1.1\r\nHost: meeting-demo\r\n")
        log("runtime load: 240 open HTTP connections")
        time.sleep(95)
    log("runtime load: connections closed")


phase("normal", 30, 200)
with ThreadPoolExecutor(max_workers=1) as worker:
    load = worker.submit(hold_connections)
    phase("error", 105, 500)
    load.result()
phase("slow", 105, 200)
phase("normal", 145, 200)
PY
