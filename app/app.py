import docker
from flask import Flask, jsonify, request

app = Flask(__name__)



@app.get("/")
def containers():
    try:
        client = docker.from_env()
        try:
            running = client.api.containers()
        finally:
            client.close()
    except docker.errors.DockerException:
        # no socket (e.g. a K8s node): answer instead of crash-looping
        app.logger.exception("cannot reach the Docker engine")
        return jsonify(error="cannot reach the Docker engine"), 503
    return jsonify(source_ip=request.headers.get("X-Real-IP"), containers=[
        {"id": c["Id"][:12], "name": c["Names"][0].lstrip("/"), "image": c["Image"], "status": c["Status"]}
        for c in running
    ])
