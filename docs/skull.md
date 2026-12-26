# SKULL.MD - FN Workstation & Wiki Live Unified Blueprint

- Version: wiki-live v7.3.1 (Governance: FN-WIRE v1.0 / QGK-LAYER / v7.7.1)
- Date: 2026-12-26 (Al Jubail, Saudi Arabia | UTC+03:00)
- Owner: Mohammed Alkhaldi (FN / fnpro.space | GitHub: userfn-git)
- Single Contact Line: Yosra

## 1. Disk Isolation
- D:\ (EPIC_M2): Epic Games & Rocket League + NTFS Junctions only.
- C:\Dev\: 4-Tier Dev Architecture (tools, repos, data, core).
- G:\userfn-git\repos\: Active GitHub repositories (5 golden repos).

## 2. Wiki-Live Core Baseline
- Root: G:\userfn-git\repos\wiki-live-core
- Canonical skill: skills/vercel-optimize/SKILL.md
- Duplicate .posit skill removed (155 files) and guarded in .gitignore.

## 3. Ollama Local Port & Security
- Endpoint: 127.0.0.1:21434
- OLLAMA_MODELS: C:\Dev\tools\ollama\models
- Agent: src/yusra_agent.py resolves OLLAMA_HOST dynamically.
- Firewall: IPv4 loopback-only rules (127.0.0.1/32).
- Git SSH: C:/Windows/System32/OpenSSH/ssh.exe with id_ed25519_github.