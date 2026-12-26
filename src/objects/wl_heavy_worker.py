import json, subprocess, sys
from pathlib import Path

DEBUG_DIR = Path(r"G:\userfn-git\repos\wiki-live-core\docs\RUST\target\debug")

def find_rust_bin():
    if DEBUG_DIR.exists():
        exes = [p for p in DEBUG_DIR.glob("*.exe") if not p.name.startswith("build-script")]
        if exes:
            return exes[0]
    return DEBUG_DIR / "rust.exe"

def process_payload(raw_json: str):
    clean = raw_json.lstrip("\ufeff").strip()
    data = json.loads(clean)
    rust_bin = find_rust_bin()
    rust_status = "NOT_BUILT"
    rust_out = ""

    if rust_bin.exists():
        try:
            proc = subprocess.run([str(rust_bin)], capture_output=True, text=True, timeout=10)
            rust_status = "OK" if proc.returncode == 0 else f"EXIT_{proc.returncode}"
            rust_out = proc.stdout.strip()
        except Exception as e:
            rust_status = f"ERR:{e}"

    item_count = len(data) if isinstance(data, (list, dict)) else 1
    return {
        "status": "OK",
        "engine": "python_rust_bridge",
        "items_processed": item_count,
        "rust_bridge": {"binary": str(rust_bin), "status": rust_status, "output": rust_out}
    }

if __name__ == "__main__":
    if hasattr(sys.stdin, "reconfigure"):
        sys.stdin.reconfigure(encoding="utf-8-sig")
    raw = sys.stdin.read().lstrip("\ufeff").strip() or '{"ping": "wikilife"}'
    print(json.dumps(process_payload(raw), indent=2, ensure_ascii=False))