#!/usr/bin/env python3
"""Unit tests for modules/storage/backup/tfstate/tfstate_backup.py (no cluster, no network)."""
import gzip
import importlib.util
import json
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, "modules", "storage", "backup", "tfstate", "tfstate_backup.py")
spec = importlib.util.spec_from_file_location("tfstate_backup", SCRIPT)
tb = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tb)

STATE = {"serial": 830, "lineage": "6c158950-3cca-c364-68f2-2a51215bda5c", "terraform_version": "1.13.2", "resources": []}


class FakeS3:
    def __init__(self):
        self.objects = {}
        self.requests = []

    def __call__(self, method, endpoint, bucket, key, region, access_key, secret_key, body=b"", content_type="application/octet-stream"):
        self.requests.append((method, bucket, key, content_type, len(body)))
        assert endpoint == "https://s3.example.test"
        assert access_key == "AK" and secret_key == "SK"
        if method == "PUT":
            self.objects[key] = body
            return 200, b""
        if method == "GET":
            return 200, self.objects[key]
        raise AssertionError(method)


class TfstateBackupTest(unittest.TestCase):
    def setUp(self):
        self.original = tb.s3_request
        self.s3 = FakeS3()
        tb.s3_request = self.s3
        self.cfg = {
            "namespace": "kube-system", "prefix": "tfstate",
            "bucket": "backupstore", "region": "seaweedfs",
            "endpoint": "https://s3.example.test",
            "access_key": "AK", "secret_key": "SK",
        }

    def tearDown(self):
        tb.s3_request = self.original

    def test_gzip_state_roundtrip_and_artifact_layout(self):
        raw = gzip.compress(json.dumps(STATE).encode())
        object_key, meta = tb.backup_one("tfstate-default-core", raw, "test-key", self.cfg, "2026-12-23")
        self.assertEqual(object_key, "tfstate/tfstate-default-core/2026-12-23.tfstate.enc")
        self.assertEqual(meta["serial"], 830)
        self.assertEqual(meta["lineage"], STATE["lineage"])
        self.assertIn("tfstate/tfstate-default-core/2026-12-23.meta.json", self.s3.objects)
        enc = self.s3.objects[object_key]
        self.assertTrue(enc.startswith(b"Salted__"), "artifact must be openssl-encrypted, not plaintext")
        self.assertNotIn(b"resources", enc)

    def test_plain_state_is_normalised_to_json(self):
        plaintext, doc = tb.decode_state(json.dumps(STATE).encode())
        self.assertEqual(json.loads(plaintext)["serial"], 830)
        self.assertEqual(doc["lineage"], STATE["lineage"])

    def test_invalid_state_is_rejected(self):
        with self.assertRaises(Exception):
            tb.decode_state(b'{"serial": 1}')
        with self.assertRaises(Exception):
            tb.decode_state(b"not json")

    def test_roundtrip_verification_catches_wrong_state(self):
        raw = json.dumps(STATE).encode()
        real_encrypt = tb.encrypt
        tb.encrypt = lambda data, key: real_encrypt(json.dumps({**STATE, "serial": 999}).encode(), key)
        try:
            with self.assertRaisesRegex(RuntimeError, "digest|serial/lineage"):
                tb.backup_one("tfstate-default-core", raw, "test-key", self.cfg, "2026-12-23")
        finally:
            tb.encrypt = real_encrypt

    def test_roundtrip_verification_catches_corrupted_upload(self):
        raw = json.dumps(STATE).encode()
        real_call = self.s3.__call__

        def corrupting(method, endpoint, bucket, key, region, access_key, secret_key, body=b"", content_type="application/octet-stream"):
            if method == "PUT" and key.endswith(".tfstate.enc"):
                body = body[:-1] + bytes([body[-1] ^ 0xFF])
            return real_call(method, endpoint, bucket, key, region, access_key, secret_key, body, content_type)

        tb.s3_request = corrupting
        with self.assertRaisesRegex(RuntimeError, "could not be read back"):
            tb.backup_one("tfstate-default-core", raw, "test-key", self.cfg, "2026-12-23")


if __name__ == "__main__":
    unittest.main()
