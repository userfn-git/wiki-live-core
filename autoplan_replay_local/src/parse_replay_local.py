import hashlib
import json
import re
import struct
import sys
from datetime import datetime, timezone
from pathlib import Path


def extract_strings(data: bytes, min_len: int = 3) -> list[str]:
    pattern = re.compile(rb"[ -~]{%d,}" % min_len)
    seen: list[str] = []
    for match in pattern.finditer(data):
        text = match.group(0).decode("ascii", errors="ignore").strip()
        if text and text not in seen:
            seen.append(text)
    return seen


def read_ue_string(buf: bytes, offset: int) -> tuple[str | None, int]:
    if offset + 4 > len(buf):
        return None, offset
    length = struct.unpack_from("<i", buf, offset)[0]
    offset += 4
    if length == 0:
        return "", offset
    if length > 0:
        if offset + length > len(buf):
            return None, offset
        raw_str = buf[offset : offset + length]
        offset += length
        return raw_str.rstrip(b"\x00").decode("latin1", errors="ignore"), offset
    char_count = abs(length)
    byte_len = char_count * 2
    if offset + byte_len > len(buf):
        return None, offset
    raw_str = buf[offset : offset + byte_len]
    offset += byte_len
    return raw_str.rstrip(b"\x00\x00").decode("utf-16-le", errors="ignore"), offset


def parse_ue_properties(buf: bytes, start_offset: int) -> tuple[dict[str, object], int]:
    props: dict[str, object] = {}
    pos = start_offset
    while pos + 4 <= len(buf):
        prop_name, next_pos = read_ue_string(buf, pos)
        if not prop_name or prop_name == "None":
            pos = next_pos
            break
        if next_pos + 4 > len(buf):
            break
        type_name, val_pos = read_ue_string(buf, next_pos)
        if type_name is None or val_pos + 8 > len(buf):
            break
        size_bytes, array_idx = struct.unpack_from("<ii", buf, val_pos)
        data_pos = val_pos + 8
        if size_bytes < 0 or data_pos + size_bytes > len(buf):
            break
        raw_val = buf[data_pos : data_pos + size_bytes]
        pos = data_pos + size_bytes

        if type_name == "IntProperty" and size_bytes == 4:
            val: object = struct.unpack_from("<i", raw_val, 0)[0]
        elif type_name == "QWordProperty" and size_bytes == 8:
            val = struct.unpack_from("<q", raw_val, 0)[0]
        elif type_name == "FloatProperty" and size_bytes == 4:
            val = round(struct.unpack_from("<f", raw_val, 0)[0], 6)
        elif type_name == "BoolProperty" and size_bytes >= 1:
            val = bool(raw_val[0])
        elif type_name == "ByteProperty":
            if size_bytes == 1:
                val = raw_val[0]
            else:
                enum_name, _ = read_ue_string(raw_val, 0)
                val = enum_name if enum_name else raw_val.hex()
        elif type_name == "StrProperty" and size_bytes >= 4:
            s_val, _ = read_ue_string(raw_val, 0)
            val = s_val if s_val is not None else raw_val.hex()
        elif type_name == "NameProperty" and size_bytes >= 4:
            n_val, _ = read_ue_string(raw_val, 0)
            val = n_val if n_val is not None else raw_val.hex()
        else:
            val = {
                "type": type_name,
                "array_index": array_idx,
                "size_bytes": size_bytes,
                "hex_preview": raw_val[:32].hex(),
            }

        props[prop_name] = val

    return props, pos


def build_summary(props: dict[str, object]) -> dict[str, object]:
    summary_keys = [
        "ReplayName",
        "ReplayID",
        "Id",
        "MapName",
        "Date",
        "MatchType",
        "GameMode",
        "GameTags",
        "Mutators",
        "TeamSize",
        "MaxChannels",
        "MaxScore",
        "RespawnTime",
        "PrimaryPlayerTeam",
        "NumFrames",
        "RecordFPS",
        "KeyframeDelay",
        "TotalSecondsPlayed",
        "Team0Score",
        "Team1Score",
        "bUnlimitedTime",
        "bOvertime",
        "bForfeit",
        "bRanked",
        "UnfairBots",
        "PlayerStats",
        "Goals",
        "Highlights",
        "Highligths",
        "BuildVersion",
        "BuildID",
        "Changelist",
        "ReplayVersion",
        "LicenseVersion",
        "NetVersion",
    ]
    return {k: props[k] for k in summary_keys if k in props}


def parse_replay_file(replay_path: Path, out_dir: Path) -> Path:
    raw = replay_path.read_bytes()
    sha256 = hashlib.sha256(raw).hexdigest()
    stat = replay_path.stat()

    header_info: dict[str, object] = {
        "file_name": replay_path.name,
        "base_name": replay_path.stem,
        "source_path": str(replay_path),
        "size_bytes": len(raw),
        "sha256": sha256,
        "last_write_utc": datetime.fromtimestamp(stat.st_mtime, tz=timezone.utc).isoformat(),
        "parsed_utc": datetime.now(timezone.utc).isoformat(),
    }

    parsed_props: dict[str, object] = {}
    after_props_offset = 0

    if len(raw) >= 16:
        part1_len, part1_crc = struct.unpack_from("<II", raw, 0)
        ver_major, ver_minor = struct.unpack_from("<II", raw, 8)
        header_info["part1_length"] = part1_len
        header_info["part1_crc"] = f"0x{part1_crc:08X}"
        header_info["engine_version_words"] = [ver_major, ver_minor]

        if len(raw) >= 20:
            label_len = struct.unpack_from("<I", raw, 16)[0]
            if 0 < label_len < 256 and 20 + label_len <= len(raw):
                label_bytes = raw[20 : 20 + label_len]
                header_info["label"] = label_bytes.rstrip(b"\x00").decode("latin1", errors="ignore")
                prop_start = 20 + label_len
                parsed_props, after_props_offset = parse_ue_properties(raw, prop_start)

    sample_slice = raw[: min(len(raw), 131072)]
    strings = extract_strings(sample_slice, min_len=3)

    payload = {
        "parser": "local-open-replay-header-parser/1.2",
        "header": header_info,
        "match_summary": build_summary(parsed_props),
        "properties": parsed_props,
        "after_properties_offset": after_props_offset,
        "header_strings_sample": strings[:160],
    }

    out_dir.mkdir(parents=True, exist_ok=True)
    out_file = out_dir / f"{replay_path.stem}.parsed.json"
    out_file.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    return out_file


def main() -> int:
    if len(sys.argv) < 3:
        print("Usage: parse_replay_local.py <replay_file> <out_dir>")
        return 1

    replay_path = Path(sys.argv[1])
    out_dir = Path(sys.argv[2])
    if not replay_path.exists():
        print(f"MISSING_REPLAY: {replay_path}")
        return 2

    result_path = parse_replay_file(replay_path, out_dir)
    print(f"PARSED_OK: {result_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
