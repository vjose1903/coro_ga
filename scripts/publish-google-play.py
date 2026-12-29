#!/usr/bin/env python3
"""Publish a signed AAB to the production track using a short-lived token."""

import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

PACKAGE = "com.inSpot.coro_games"
API = "https://androidpublisher.googleapis.com"
EDIT_PATH = f"/androidpublisher/v3/applications/{PACKAGE}/edits"


def main():
    token = os.environ.get("PLAY_ACCESS_TOKEN")
    if not token:
        raise ValueError("Falta PLAY_ACCESS_TOKEN")
    if len(sys.argv) != 2:
        raise ValueError("Uso: publish-google-play.py archivo.aab")
    bundle = Path(sys.argv[1])
    if not bundle.is_file() or bundle.suffix != ".aab":
        raise ValueError("No se encontró el AAB")
    version = re.search(r"^version:\s*\d+\.\d+\.\d+\+(\d+)\s*$",
                        Path("pubspec.yaml").read_text(), re.MULTILINE)
    if not version:
        raise ValueError("No se encontró el número de compilación en pubspec.yaml")

    def request(method, path, data=None, headers=None):
        request_headers = {"Authorization": f"Bearer {token}"}
        request_headers.update(headers or {})
        if isinstance(data, dict):
            data = json.dumps(data).encode()
            request_headers["Content-Type"] = "application/json"
        req = urllib.request.Request(API + path, data=data, headers=request_headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=600) as response:
                body = response.read()
                return json.loads(body) if body else {}
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode(errors="replace")[:2000]
            raise RuntimeError(f"Google Play respondió HTTP {exc.code}: {detail}") from exc

    edit = request("POST", EDIT_PATH, {})["id"]
    path = f"{EDIT_PATH}/{edit}"
    committing = False
    try:
        with bundle.open("rb") as stream:
            uploaded = request("POST", f"/upload{path}/bundles?uploadType=media", stream, {
                "Content-Type": "application/octet-stream",
                "Content-Length": str(bundle.stat().st_size),
            })
        code = str(uploaded["versionCode"])
        if code != version.group(1):
            raise ValueError(f"El AAB tiene build {code}; se esperaba {version.group(1)}")
        request("PUT", f"{path}/tracks/production", {
            "track": "production",
            "releases": [{"versionCodes": [code], "status": "completed"}],
        })
        committing = True
        request("POST", f"{path}:commit", {})
        print(f"Versión {code} enviada a producción en Google Play.")
    finally:
        # A failed commit can have succeeded remotely; inspect Play before retrying.
        if not committing:
            try:
                request("DELETE", path)
            except (RuntimeError, OSError):
                print("No se pudo cerrar la edición de Google Play.", file=sys.stderr)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, RuntimeError, OSError, KeyError) as exc:
        sys.exit(str(exc))
