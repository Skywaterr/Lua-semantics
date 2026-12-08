import base64
import json
import os
from pathlib import Path
import time
import urllib.error
import urllib.request

API_BASE = "https://api.lura.ph/v1"
API_KEY = os.environ.get("LURAPH_API_KEY")

if not API_KEY:
    raise RuntimeError("Set LURAPH_API_KEY in your environment before running.")

INPUT_DIR = Path(".")
OUTPUT_DIR = Path("./scripts_out")

# Replace with exact options required by your selected node (or set enforceSettings: False).
OBFUSCATE_OPTIONS = {
    "TARGET_VERSION": "Lua 5.1",
    "INTENSE_VM_STRUCTURE": False,
    "ENABLE_GC_FIXES": False,
    "ENABLE_FFI_LIBRARY": False,
    "ENABLE_COMPATIBILITY_MODE": False,
    "HARDCODE_GLOBALS": False,
    "OPTIMIZATION_LEVEL": "Level 2",
    "STATIC_ENVIRONMENT": False,
    "SMALL_INTEGERS": False,
    "VM_COMPRESSION": False,
    "DISABLE_LINE_INFORMATION": False,
    "USE_DEBUG_LIBRARY": False,
}


def api_request(endpoint: str, method: str = "GET", payload: dict | None = None):
    headers = {"Luraph-API-Key": API_KEY}
    body = None
    if payload is not None:
        headers["Content-Type"] = "application/json"
        body = json.dumps(payload).encode("utf-8")

    req = urllib.request.Request(f"{API_BASE}{endpoint}", data=body, headers=headers, method=method)
    print("Made request", req)
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            print(resp.status)
            raw = resp.read().decode("utf-8")
            print("status", resp.status, "ct", resp.headers.get("Content-Type"))
            if not raw:
                print("Returning None")
                return resp
            try:
                print("Returning json")
                return json.loads(raw)
            except json.JSONDecodeError:
                print("Returning raw")
                return raw
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {exc.code} on {endpoint}: {err_body}") from exc


def get_recommended_node() -> str:
    data = api_request("/obfuscate/nodes")
    node_id = data.get("recommendedId") if isinstance(data, dict) else None
    if not node_id:
        raise RuntimeError(f"Unexpected /obfuscate/nodes response: {data}")
    return node_id


def submit_job(file_name: str, content_bytes: bytes, node_id: str) -> str:
    payload = {
        "fileName": file_name,
        "node": node_id,
        "script": base64.b64encode(content_bytes).decode("ascii"),
        "options": OBFUSCATE_OPTIONS,
        "useTokens": False,
        "enforceSettings": False,
    }

    while True:
        try:
            res = api_request("/obfuscate/new", method="POST", payload=payload)
            job_id = res.get("jobId") if isinstance(res, dict) else None
            if not job_id:
                raise RuntimeError(f"Missing jobId in response: {res}")
            return job_id
        except RuntimeError as exc:
            if "HTTP 429 " in str(exc):
                time.sleep(5)
                continue
            raise


def fetch_obfuscated_script(job_id: str, overall_timeout: float = 300.0) -> str:
    status_path = f"/obfuscate/status/{job_id}"
    download_path = f"/obfuscate/download/{job_id}"

    deadline = time.monotonic() + overall_timeout
    while True:
        info = api_request(status_path)
        if info.status == 200:
            break

        if isinstance(info, dict):
            err = info.get("error")
            if err:
                raise RuntimeError(f"Job {job_id} failed: {err}")
            break  # JSON body with no error -> finished

        # 200 + empty body = done
        if time.monotonic() > deadline:
            raise RuntimeError(
                f"Job {job_id} not done after {overall_timeout:.0f}s "
                f"(status kept returning an empty body)"
            )
        time.sleep(5)

    # raw script text, not JSON
    return api_request(download_path)

def main() -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    if not INPUT_DIR.exists():
        print(f"Input directory not found: {INPUT_DIR}")
        return

    lua_files = sorted(p for p in INPUT_DIR.iterdir() if p.is_file() and p.suffix == ".lua")
    if not lua_files:
        print(f"No .lua files found in {INPUT_DIR}")
        return

    node_id = get_recommended_node()

    for path in lua_files:
        file_name = path.name
        if len(file_name) > 255:
            print(f"Skipping {file_name}: exceeds 255-character fileName limit.")
            continue

        content = path.read_bytes()
        if len(content) > 50 * 1024 * 1024:
            print(f"Skipping {file_name}: exceeds 50MB limit.")
            continue

        print(f"Submitting {file_name} on node {node_id}...")
        job_id = submit_job(file_name, content, node_id)
        print(f"Queued {file_name} -> jobId: {job_id}")

        result = fetch_obfuscated_script(job_id)
        out_path = OUTPUT_DIR / file_name
        if isinstance(result, bytes):
            print("Got bytes")
            out_path.write_bytes(result)
        else:
            print("Got text")
            out_path.write_text(result, encoding="utf-8")
        print(f"Saved {out_path}")


if __name__ == "__main__":
    main()