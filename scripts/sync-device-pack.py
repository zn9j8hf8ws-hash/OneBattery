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



def _match_fingerprint(match):
    parts = [
        str(match.get("vendorId", "")).lower(),
        str(match.get("productId", "")).lower(),
        str(match.get("usagePage") or "").lower(),
        str(match.get("usage") or "").lower(),
        "" if match.get("inputBytes") is None else str(match.get("inputBytes")),
        "" if match.get("outputBytes") is None else str(match.get("outputBytes")),
        str(match.get("productNameContains") or "").lower(),
        str(match.get("productNameEquals") or "").lower(),
        "" if match.get("interfaceNumber") is None else str(match.get("interfaceNumber")),
        "" if match.get("locationID") is None else str(match.get("locationID")),
        "" if match.get("featureBytes") is None else str(match.get("featureBytes")),
        str(match.get("physicalIDEquals") or "").lower(),
    ]
    return "|".join(parts)


def _hex_id(value):
    return isinstance(value, str) and len(value) == 4 and all(c in "0123456789abcdefABCDEF" for c in value)


def validate_pack(pack):
    if pack.get("schema") != 3:
        raise ValueError("协议包 schema 必须为 3")
    if not isinstance(pack.get("version"), int) or pack["version"] <= 0:
        raise ValueError("协议包版本无效")
    if not isinstance(pack.get("generatedFrom"), str) or len(pack["generatedFrom"]) > 200:
        raise ValueError("协议包来源字段无效")
    devices = pack.get("devices")
    if not isinstance(devices, list) or not (1 <= len(devices) <= 2000):
        raise ValueError("协议包设备数量异常")
    fingerprints = set()
    for device in devices:
        match = device.get("match") or {}
        if not _hex_id(match.get("vendorId")) or not (
            match.get("productId") == "*" or _hex_id(match.get("productId"))
        ):
            raise ValueError(f"设备 VID/PID 无效: {device.get('id')}")
        fp = _match_fingerprint(match)
        if fp in fingerprints:
            raise ValueError(f"协议包包含相同匹配条件: {device.get('id')}")
        fingerprints.add(fp)
    families = pack.get("families")
    if not isinstance(families, list) or not (1 <= len(families) <= 200):
        raise ValueError("协议包声明式家族数量异常")
    family_ids = set()
    for family in families:
        if not isinstance(family, dict) or family.get("schema") != 1:
            raise ValueError("声明式协议 schema 无效")
        fid = family.get("id")
        if not isinstance(fid, str) or not fid or len(fid) > 80 or fid in family_ids:
            raise ValueError(f"声明式协议 ID 无效或重复: {fid}")
        family_ids.add(fid)
        if family.get("verificationLevel") != "C":
            raise ValueError(f"在线协议只能以 C 级接入: {fid}")
        if not isinstance(family.get("source"), dict):
            raise ValueError(f"声明式协议缺少来源: {fid}")
        collections = family.get("collections")
        family_devices = family.get("devices")
        reads = family.get("reads")
        reports = family.get("reports") or {}
        if not isinstance(collections, list) or not collections:
            raise ValueError(f"声明式协议缺少集合: {fid}")
        if not isinstance(family_devices, list) or not family_devices:
            raise ValueError(f"声明式协议缺少设备: {fid}")
        if not isinstance(reads, list) or not reads:
            raise ValueError(f"声明式协议缺少读取定义: {fid}")
        for collection in collections:
            if not _hex_id(collection.get("usagePage")) or not _hex_id(collection.get("usage")):
                raise ValueError(f"声明式协议集合无效: {fid}")
        for read in reads:
            transport = read.get("transport")
            if transport not in ("output", "feature", "featureGet", "listen"):
                raise ValueError(f"声明式协议包含非只读传输: {fid}")
            if transport != "listen" and not read.get("request"):
                raise ValueError(f"声明式协议缺少请求: {fid}")
            reply = read.get("reply") or {}
            if not reply.get("match") and not reply.get("rules") and not reply.get("variants"):
                raise ValueError(f"声明式协议回复匹配无效: {fid}")
            variants = reply.get("variants")
            percents = []
            if isinstance(variants, list):
                percents = [v.get("percent") for v in variants if isinstance(v, dict)]
            elif isinstance(reply.get("percent"), dict):
                percents = [reply["percent"]]
            if not percents:
                raise ValueError(f"声明式协议缺少电量解析: {fid}")
            for percent in percents:
                if not isinstance(percent, dict):
                    raise ValueError(f"声明式协议电量解析无效: {fid}")
                pmin, pmax = percent.get("min"), percent.get("max")
                if not isinstance(pmin, int) or not isinstance(pmax, int) or not (0 <= pmin <= pmax <= 100):
                    raise ValueError(f"声明式协议电量范围无效: {fid}")
        input_len = (reports.get("input") or {}).get("length")
        output_len = (reports.get("output") or {}).get("length")
        feature_len = (reports.get("feature") or {}).get("length")
        interface = family.get("interface")
        for device in family_devices:
            if not _hex_id(device.get("vendorId")) or not _hex_id(device.get("productId")):
                raise ValueError(f"声明式协议设备 ID 无效: {fid}")
            if not isinstance(device.get("name"), str) or not device.get("name"):
                raise ValueError(f"声明式协议设备名称无效: {fid}")
            for collection in collections:
                match = {
                    "vendorId": device["vendorId"].upper(),
                    "productId": device["productId"].upper(),
                    "usagePage": collection["usagePage"].upper(),
                    "usage": collection["usage"].upper(),
                    "inputBytes": input_len,
                    "outputBytes": output_len,
                    "productNameEquals": device.get("productString"),
                    "interfaceNumber": interface,
                    "featureBytes": feature_len,
                }
                fp = _match_fingerprint(match)
                if fp in fingerprints:
                    raise ValueError(f"协议包包含相同匹配条件: {fid}")
                fingerprints.add(fp)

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

    validate_pack(pack)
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
