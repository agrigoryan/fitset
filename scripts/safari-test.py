"""Run the browser fixture through an already running Safari WebDriver."""

import json
import pathlib
import time
import urllib.request

base = "http://127.0.0.1:4445"


def call(path, data=None, method=None):
    """Return the WebDriver value, leaving transport errors for the report."""
    body = None if data is None else json.dumps(data).encode()
    request = urllib.request.Request(
        base + path,
        data=body,
        headers={"Content-Type": "application/json"},
        method=method,
    )
    with urllib.request.urlopen(request) as response:
        return json.load(response)["value"]


result = {}
try:
    session = call(
        "/session", {"capabilities": {"alwaysMatch": {"browserName": "safari"}}}
    )["sessionId"]
    try:
        call(
            "/session/" + session + "/url",
            {"url": "http://127.0.0.1:8765/tests/browser.html"},
        )
        for _ in range(100):
            result = call(
                "/session/" + session + "/execute/sync",
                {"script": "return window.testResult", "args": []},
            )
            if result and result.get("status") != "running":
                break
            time.sleep(0.1)
    finally:
        call("/session/" + session, method="DELETE")
except Exception as error:
    result = {"status": "blocked", "error": str(error)}
    if hasattr(error, "read"):
        result["detail"] = error.read().decode()
pathlib.Path("docs/evidence/safari.json").write_text(
    json.dumps(result, indent=2) + "\n"
)
print(json.dumps(result, indent=2))
