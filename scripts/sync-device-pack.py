#!/usr/bin/env python3
"""Build a signed-pack-ready device protocol pack from declarative upstream families.

Only families with explicit hardware-verification evidence are imported.
No upstream executable code is downloaded or executed; only JSON metadata is parsed.
"""
import hashlib
import io
import json
import os
import re
import sys
import tarfile
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASE_PACK = ROOT / "Resources" / "device-pack.json"
LOCAL_FAMILIES = ROOT / "Resources" / "declarative-families"
SOURCES_FILE = ROOT / "scripts" / "protocol-sources.json"
OUT_DIR = Path(os.environ.get("DEVICE_PACK_OUT_DIR", ROOT / "build" / "device-pack-sync"))
OUT_PACK = OUT_DIR / "device-pack.json"
REPORT = OUT_DIR / "report.json"

TOKEN = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN") or ""

NEGATIVE = re.compile(
    r"未验证|待验证|未实测|未测试|未确认|没有硬件|无实机|待实机|尚未|"
    r"推测|候选|可能|未拿到|没有抓包|"
    r"unverified|not\s+verified|not\s+tested|untested|no\s+hardware|"
    r"pending|candidate|\blikely\b|unconfirmed|needs?\s+.{0,20}verif|"
    r"待.{0,12}(?:验证|实测|复核|确认)",
    re.I,
)
POSITIVE = re.compile(
    r"实机验证|实机确认|实机测试|真机验证|已验证|硬件验证|硬件确认|"
    r"实测|抓包验证|抓包确认|用户确认|贡献者确认|"
    r"hardware[-\s]?(?:verified|confirmed|tested)|"
    r"verified\s+on\s+hardware|tested\s+on\s+(?:the\s+)?(?:device|hardware|unit)|"
    r"confirmed\s+on\s+(?:the\s+)?(?:device|hardware|unit)|"
    r"measured\s+on\s+(?:the\s+)?(?:device|hardware|unit)|"
    r"on-hand|owner\s+(?:capture|confirmed|tested)|user\s+(?:confirmed|tested|verified)|"
    r"contributor\s+(?:confirmed|tested|verified)|\d{1,3}\s*%",
    re.I,
)


def log(message):
    print(message, flush=True)


def request(url, accept=None):
    headers = {"User-Agent": "OneBattery-protocol-sync"}
    if TOKEN:
        headers["Authorization"] = f"Bearer {TOKEN}"
    if accept:
        headers["Accept"] = accept
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=45) as response:
        return response.read(), response.headers


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def digest(value):
    return hashlib.sha256(canonical(value).encode("utf-8")).hexdigest()


def evidence_text(family):
    source = family.get("source") or {}
    return " | ".join(
        str(source.get(key, "")) for key in ("project", "origin", "evidence", "url")
    )


def is_hardware_verified(family):
    text = evidence_text(family)
    if NEGATIVE.search(text):
        return False, "包含未验证/待验证表述"
    if not POSITIVE.search(text):
        return False, "没有明确实机验证证据"
    return True, "有实机验证证据"


def load_local_families():
    result = {}
    for path in sorted(LOCAL_FAMILIES.glob("*.json")):
        family = json.loads(path.read_text(encoding="utf-8"))
        result[family["id"]] = family
    return result


def track_sources():
    tracked = []
    if not SOURCES_FILE.exists():
        return tracked
    data = json.loads(SOURCES_FILE.read_text(encoding="utf-8"))
    for source in data.get("sources", []):
        entry = dict(source)
        try:
            raw, _ = request(f"https://api.github.com/repos/{source['repo']}")
            meta = json.loads(raw)
            entry["stars"] = meta.get("stargazers_count")
            entry["pushedAt"] = meta.get("pushed_at")
            entry["archived"] = meta.get("archived", False)
        except Exception as error:  # metadata failure must not block syncing
            entry["metadataError"] = str(error)
        tracked.append(entry)
    return tracked


def fetch_archive(repo, ref):
    url = f"https://codeload.github.com/{repo}/tar.gz/{ref}"
    data, _ = request(url)
    families = []
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        for member in archive.getmembers():
            if not member.isfile() or "/engine/families/builtin/" not in member.name:
                continue
            if not member.name.endswith(".json"):
                continue
            stream = archive.extractfile(member)
            if stream is None:
                continue
            try:
                families.append(json.loads(stream.read().decode("utf-8")))
            except Exception:
                continue
    return families


def repo_head(repo):
    try:
        raw, _ = request(f"https://api.github.com/repos/{repo}/commits/main")
        return json.loads(raw).get("sha", "main")
    except Exception:
        return "main"


def main():
    base_pack = json.loads(BASE_PACK.read_text(encoding="utf-8"))
    local = load_local_families()
    tracked = track_sources()
    sources_doc = json.loads(SOURCES_FILE.read_text(encoding="utf-8")) if SOURCES_FILE.exists() else {"sources": []}
    report = {
        "generatedAt": datetime.now(timezone.utc).isoformat(),
        "localFamilies": len(local),
        "trackedSources": tracked,
        "imports": [],
        "skipped": [],
    }

    merged = dict(local)
    added = []
    updated = []
    for source in sources_doc.get("sources", []):
        if not source.get("autoImport") or source.get("format") != "myfinder-families":
            continue
        repo = source["repo"]
        head = repo_head(repo)
        try:
            upstream = fetch_archive(repo, head)
        except Exception as error:
            report.setdefault("fetchErrors", []).append({"repo": repo, "error": str(error)})
            continue
        report.setdefault("upstreams", []).append({
            "repo": repo, "commit": head, "families": len(upstream),
        })
        for family in upstream:
            fid = family.get("id")
            if not fid:
                continue
            if not family.get("devices"):
                report["skipped"].append({"id": fid, "reason": "没有设备记录"})
                continue
            existing = local.get(fid)
            if existing is not None and digest(existing) == digest(family):
                continue
            verified, reason = is_hardware_verified(family)
            if not verified:
                report["skipped"].append({"id": fid, "reason": reason})
                continue
            if existing is None:
                added.append({"id": fid, "repo": repo, "commit": head})
            else:
                updated.append({"id": fid, "repo": repo, "commit": head})
            merged[fid] = family

    now = datetime.now(timezone.utc)
    version = max(int(base_pack.get("version", 0)) + 1, int(now.strftime("%Y%m%d")) * 100 + 1)
    pack = {
        "schema": 3,
        "version": version,
        "generatedFrom": "OneBattery monthly device protocol update",
        "devices": base_pack.get("devices", []),
        "disabled": base_pack.get("disabled", []),
        "families": [merged[key] for key in sorted(merged)],
    }

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    OUT_PACK.write_text(
        json.dumps(pack, ensure_ascii=False, separators=(",", ":")) + "\n",
        encoding="utf-8",
    )
    report["version"] = version
    report["families"] = len(merged)
    report["added"] = added
    report["updated"] = updated
    report["packBytes"] = OUT_PACK.stat().st_size
    REPORT.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")

    log(f"协议数据同步完成：v{version}，家族 {len(merged)}，新增 {len(added)}，更新 {len(updated)}")
    for item in added:
        log(f"  新增 {item['id']}")
    for item in updated:
        log(f"  更新 {item['id']}")
    log(f"包体积：{report['packBytes']} 字节")
    return 0


if __name__ == "__main__":
    sys.exit(main())
