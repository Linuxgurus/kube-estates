#!/usr/bin/env python3
"""Back up every kube-system Secret named tfstate-default-* to S3, encrypted at rest.

The Kubernetes-only tools (kubectl, aws) are deliberately not required: the pod talks to the
Kubernetes API and S3 with the standard library, and shells out only to openssl for AES-256.
Every uploaded object is read back, decrypted, and parsed again; its serial and lineage must
match the live Secret or the job exits non-zero.
"""
import base64
import datetime
import gzip
import hashlib
import hmac
import json
import os
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
import ssl

SA_DIR = "/var/run/secrets/kubernetes.io/serviceaccount"
ITERATIONS = "200000"


def env(name, default=None):
    value = os.environ.get(name, default)
    if value is None or value == "":
        raise SystemExit(f"missing required environment variable: {name}")
    return value


def kube_get(path):
    token = open(os.path.join(SA_DIR, "token"), encoding="utf-8").read().strip()
    ca = os.path.join(SA_DIR, "ca.crt")
    context = ssl.create_default_context(cafile=ca) if os.path.exists(ca) else ssl.create_default_context()
    request = urllib.request.Request(
        f"https://kubernetes.default.svc{path}",
        headers={"Authorization": f"Bearer {token}", "Accept": "application/json"},
    )
    with urllib.request.urlopen(request, context=context, timeout=30) as response:
        return json.load(response)


def list_tfstate_secrets(namespace, prefix):
    secrets = {}
    continuation = None
    while True:
        query = {"limit": "500"}
        if continuation:
            query["continue"] = continuation
        path = f"/api/v1/namespaces/{urllib.parse.quote(namespace)}/secrets?" + urllib.parse.urlencode(query)
        document = kube_get(path)
        for item in document.get("items", []):
            name = item.get("metadata", {}).get("name", "")
            if not name.startswith(prefix):
                continue
            encoded = (item.get("data") or {}).get("tfstate")
            if not encoded:
                raise RuntimeError(f"{namespace}/{name} has no tfstate data")
            secrets[name] = base64.b64decode(encoded)
        continuation = document.get("metadata", {}).get("continue")
        if not continuation:
            return secrets


def decode_state(raw):
    if raw[:2] == b"\x1f\x8b":
        raw = gzip.decompress(raw)
    text = raw.decode("utf-8")
    document = json.loads(text)
    if not isinstance(document, dict):
        raise ValueError("state is not a JSON object")
    if "serial" not in document or "lineage" not in document:
        raise ValueError("state is missing serial or lineage")
    return text.encode("utf-8"), document


def _openssl(args, data, key):
    child_env = os.environ.copy()
    child_env["TFSTATE_BACKUP_KEY"] = key
    result = subprocess.run(
        ["openssl", "enc", *args, "-aes-256-cbc", "-salt", "-pbkdf2",
         "-iter", ITERATIONS, "-md", "sha256", "-pass", "env:TFSTATE_BACKUP_KEY"],
        input=data, capture_output=True, env=child_env,
    )
    if result.returncode != 0:
        raise RuntimeError(result.stderr.decode("utf-8", errors="replace").strip())
    return result.stdout


def encrypt(data, key):
    return _openssl([], data, key)


def decrypt(data, key):
    return _openssl(["-d"], data, key)


def _sign(key, message):
    return hmac.new(key, message.encode("utf-8"), hashlib.sha256).digest()


def s3_request(method, endpoint, bucket, key, region, access_key, secret_key, body=b"", content_type="application/octet-stream"):
    parsed = urllib.parse.urlsplit(endpoint)
    host = parsed.netloc
    base_path = parsed.path.rstrip("/")
    canonical_uri = base_path + "/" + urllib.parse.quote(bucket, safe="-_.~") + "/" + urllib.parse.quote(key, safe="/-_.~")

    now = datetime.datetime.now(datetime.timezone.utc)
    amz_date = now.strftime("%Y%m%dT%H%M%SZ")
    date_stamp = now.strftime("%Y%m%d")
    payload_hash = hashlib.sha256(body).hexdigest()

    headers = {
        "content-type": content_type,
        "host": host,
        "x-amz-content-sha256": payload_hash,
        "x-amz-date": amz_date,
    }
    signed_headers = ";".join(sorted(headers))
    canonical_headers = "".join(f"{name}:{headers[name].strip()}\n" for name in sorted(headers))
    canonical_request = "\n".join([method, canonical_uri, "", canonical_headers, signed_headers, payload_hash])

    scope = f"{date_stamp}/{region}/s3/aws4_request"
    string_to_sign = "\n".join([
        "AWS4-HMAC-SHA256",
        amz_date,
        scope,
        hashlib.sha256(canonical_request.encode("utf-8")).hexdigest(),
    ])
    signing_key = _sign(("AWS4" + secret_key).encode("utf-8"), date_stamp)
    signing_key = _sign(signing_key, region)
    signing_key = _sign(signing_key, "s3")
    signing_key = _sign(signing_key, "aws4_request")
    signature = hmac.new(signing_key, string_to_sign.encode("utf-8"), hashlib.sha256).hexdigest()

    authorization = (
        f"AWS4-HMAC-SHA256 Credential={access_key}/{scope}, "
        f"SignedHeaders={signed_headers}, Signature={signature}"
    )
    url = urllib.parse.urlunsplit((parsed.scheme, host, canonical_uri, "", ""))
    request_headers = {
        "Authorization": authorization,
        "Content-Type": content_type,
        "Host": host,
        "x-amz-content-sha256": payload_hash,
        "x-amz-date": amz_date,
    }
    request = urllib.request.Request(
        url,
        data=body if method in ("PUT", "POST") else None,
        method=method,
        headers=request_headers,
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")[:500]
        raise RuntimeError(f"S3 {method} {key}: HTTP {exc.code}: {detail}") from exc


def backup_one(name, raw, key, cfg, date):
    plaintext, document = decode_state(raw)
    ciphertext = encrypt(plaintext, key)
    digest = hashlib.sha256(plaintext).hexdigest()
    object_key = f"{cfg['prefix']}/{name}/{date}.tfstate.enc"
    meta_key = f"{cfg['prefix']}/{name}/{date}.meta.json"
    meta = {
        "secret": name,
        "namespace": cfg["namespace"],
        "created_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "serial": document["serial"],
        "lineage": document["lineage"],
        "terraform_version": document.get("terraform_version"),
        "sha256": digest,
        "encrypted_bytes": len(ciphertext),
        "encryption": f"openssl aes-256-cbc pbkdf2-hmac-sha256 iter={ITERATIONS}",
        "object_key": object_key,
    }
    meta_bytes = (json.dumps(meta, sort_keys=True, indent=2) + "\n").encode("utf-8")

    def call(method, object_name, body=b"", content_type="application/octet-stream"):
        return s3_request(
            method, cfg["endpoint"], cfg["bucket"], object_name, cfg["region"],
            cfg["access_key"], cfg["secret_key"], body, content_type,
        )

    call("PUT", object_key, ciphertext)
    call("PUT", meta_key, meta_bytes, "application/json")
    status, downloaded = call("GET", object_key)
    if status != 200 or downloaded != ciphertext:
        raise RuntimeError("uploaded ciphertext could not be read back unchanged")
    roundtrip_text, roundtrip_document = decode_state(decrypt(downloaded, key))
    if digest != hashlib.sha256(roundtrip_text).hexdigest():
        raise RuntimeError("decrypted artifact digest differs from source state")
    if roundtrip_document["serial"] != document["serial"] or roundtrip_document["lineage"] != document["lineage"]:
        raise RuntimeError("decrypted serial/lineage differs from source state")
    return object_key, meta


def main():
    cfg = {
        "namespace": env("SOURCE_NAMESPACE", "kube-system"),
        "prefix": env("S3_PREFIX", "tfstate").strip("/"),
        "bucket": env("S3_BUCKET"),
        "region": env("S3_REGION"),
        "endpoint": env("S3_ENDPOINT"),
        "access_key": env("S3_ACCESS_KEY"),
        "secret_key": env("S3_SECRET_KEY"),
    }
    key = env("TFSTATE_BACKUP_KEY")
    secret_prefix = env("SECRET_PREFIX", "tfstate-default-")
    date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")

    secrets = list_tfstate_secrets(cfg["namespace"], secret_prefix)
    if not secrets:
        raise SystemExit(f"no {secret_prefix}* secrets found in {cfg['namespace']} — refusing to report success")

    failures = []
    for name in sorted(secrets):
        try:
            object_key, meta = backup_one(name, secrets[name], key, cfg, date)
            print(
                f"ok {name} serial={meta['serial']} lineage={meta['lineage']} "
                f"-> s3://{cfg['bucket']}/{object_key}",
                flush=True,
            )
        except Exception as exc:  # continue the rest so one bad state does not hide others
            failures.append(name)
            print(f"FAIL {name}: {exc}", file=sys.stderr, flush=True)

    if failures:
        print(f"tfstate backup failed for {len(failures)} secret(s): {', '.join(failures)}", file=sys.stderr)
        return 1
    print(f"backed up and verified {len(secrets)} state secret(s) for {date}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
