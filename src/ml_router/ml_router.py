import json, sys, urllib.request
from pathlib import Path

ROOT       = Path(r"G:\userfn-git\repos\wiki-live-core")
REGISTRY   = Path(__file__).parent / "branch_registry.json"
MANIFEST   = ROOT / "src" / "bridge" / "bridge_manifest.json"
OLLAMA_URL = "http://127.0.0.1:11434"

def load_json(path: Path, default=None):
    if not path.exists():
        return default if default is not None else {}
    return json.loads(path.read_text(encoding="utf-8-sig"))

def route_branch(branch_id: str):
    data = load_json(REGISTRY, {"paths": {}})
    for path_id, cfg in data["paths"].items():
        if branch_id in cfg["branches"]:
            return {"status": "OK", "path": path_id, "branch": branch_id, "ml_role": cfg["ml_role"]}
    return {"status": "FAIL", "error": f"Unknown branch: {branch_id}"}

def detect_ollama_model():
    try:
        with urllib.request.urlopen(f"{OLLAMA_URL}/api/tags", timeout=3) as resp:
            models = [m["name"] for m in json.loads(resp.read().decode("utf-8")).get("models", [])]
            for preferred in ("wikilife-yusra", "qwen2.5-coder:7b"):
                for m in models:
                    if m.startswith(preferred):
                        return m
            return models[0] if models else None
    except Exception:
        return None

def analyze_all(branch_id: str):
    route = route_branch(branch_id)
    if route["status"] != "OK":
        return route

    inc_doc = load_json(ROOT / "logs" / "incidents.json", {"total_incidents": 0, "incidents": []})
    mem_doc = load_json(ROOT / "logs" / "ml_learning_memory.json", {"total_events": 0, "events": []})
    rep_doc = load_json(ROOT / "logs" / "last_run_report.json", {"overall_status": "UNKNOWN", "checks": []})

    context = {
        "incidents_recent": inc_doc.get("incidents", [])[-3:],
        "learning_recent": mem_doc.get("events", [])[-3:],
        "last_report_status": rep_doc.get("overall_status", "UNKNOWN")
    }

    model = detect_ollama_model()
    if not model:
        return {"status": "OK", "route": route, "context": context, "ollama_status": "OFFLINE"}

    prompt = (
        f"You are WikiLife ML Router ({branch_id} - {route['ml_role']}). "
        f"Give a 2-line status summary from this unified JSON context:\n"
        f"{json.dumps(context, ensure_ascii=False)}"
    )
    payload = json.dumps({
        "model": model, "prompt": prompt, "stream": False,
        "keep_alive": "10m", "options": {"num_predict": 120, "temperature": 0.2}
    }).encode("utf-8")
    req = urllib.request.Request(f"{OLLAMA_URL}/api/generate", data=payload, headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=120) as resp:
            ai_text = json.loads(resp.read().decode("utf-8")).get("response", "").strip()
            return {"status": "OK", "route": route, "model": model, "context": context, "analysis": ai_text}
    except Exception as e:
        return {"status": "FAIL", "error": f"Ollama request failed: {e}"}

if __name__ == "__main__":
    branch = sys.argv[1] if len(sys.argv) > 1 else "PATH03-BR07"
    print(json.dumps(analyze_all(branch), indent=2, ensure_ascii=False))