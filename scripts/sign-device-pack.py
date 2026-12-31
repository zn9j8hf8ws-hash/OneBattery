#!/usr/bin/env python3
"""Sign a device protocol pack on Linux runners without Apple CryptoKit."""
import base64
import hashlib
import json
import sys
from pathlib import Path

from nacl.signing import SigningKey


def main(argv):
    if len(argv) != 5:
        print("Usage: sign-device-pack.py <private-key> <pack.json> <https-pack-url> <manifest.json>", file=sys.stderr)
        return 2
    private_key_path, pack_path, pack_url, manifest_path = argv[1:]
    if not pack_url.startswith("https://"):
        print("error: 公开协议包地址必须使用 HTTPS", file=sys.stderr)
        return 1
    key_text = Path(private_key_path).read_text(encoding="utf-8").strip()
    seed = base64.b64decode(key_text)
    if len(seed) != 32:
        print("error: 私钥格式无效", file=sys.stderr)
        return 1
    pack_data = Path(pack_path).read_bytes()
    if len(pack_data) > 2 * 1024 * 1024:
        print("error: 协议包超过 2 MiB", file=sys.stderr)
        return 1
    obj = json.loads(pack_data.decode("utf-8"))
    version = obj.get("version")
    generated_from = obj.get("generatedFrom")
    if not isinstance(version, int) or version <= 0 or not isinstance(generated_from, str):
        print("error: 协议包缺少 version 或 generatedFrom", file=sys.stderr)
        return 1
    signing_key = SigningKey(seed)
    signature = signing_key.sign(pack_data).signature
    manifest = {
        "schema": 1,
        "version": version,
        "generatedFrom": generated_from,
        "packURL": pack_url,
        "sha256": hashlib.sha256(pack_data).hexdigest(),
        "signature": base64.b64encode(signature).decode("ascii"),
    }
    Path(manifest_path).write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    print("Manifest:", manifest_path)
    print("SHA256:", manifest["sha256"])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
