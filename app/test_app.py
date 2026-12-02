import unittest
from unittest.mock import patch

import docker

from app import app


class ContainersTest(unittest.TestCase):
    @patch("app.docker.from_env")
    def test_lists_running_containers(self, from_env):
        from_env.return_value.api.containers.return_value = [
            {"Id": "a" * 64, "Names": ["/web"], "Image": "nginx", "Status": "Up 1 minute"}
        ]
        response = app.test_client().get("/", headers={"X-Real-IP": "10.0.0.7"})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["containers"][0]["name"], "web")
        self.assertEqual(response.json["source_ip"], "10.0.0.7")

    @patch("app.docker.from_env", side_effect=docker.errors.DockerException)
    def test_engine_unreachable(self, _):
        self.assertEqual(app.test_client().get("/").status_code, 503)


if __name__ == "__main__":
    unittest.main()
