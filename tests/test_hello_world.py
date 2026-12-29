import json
import unittest
from unittest.mock import Mock, patch

import hello_world


class ServiceTests(unittest.TestCase):
    def request(self, path, method="GET"):
        start_response = Mock()
        body = b"".join(hello_world.app(
            {"PATH_INFO": path, "REQUEST_METHOD": method}, start_response
        ))
        status, headers = start_response.call_args.args
        self.assertEqual(dict(headers)["Content-Type"], "application/json")
        return int(status.split()[0]), body

    def test_version_and_commit(self):
        with patch.multiple(hello_world, VERSION="1.2.3", REVISION="abc123"):
            status, body = self.request("/")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {
            "message": "Hello, world!", "version": "1.2.3", "commit": "abc123"
        })

    def test_health(self):
        with patch.object(hello_world, "VERSION", "1.2.3"):
            status, body = self.request("/health")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {"status": "ok", "version": "1.2.3"})

    def test_unknown_path(self):
        self.assertEqual(self.request("/missing")[0], 404)

    def test_unsupported_method(self):
        self.assertEqual(self.request("/", "POST")[0], 405)

    def test_head(self):
        self.assertEqual(self.request("/", "HEAD"), (200, b""))
