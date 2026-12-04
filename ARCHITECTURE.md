# Architecture

Everything runs on one machine with Docker Desktop. Code lives on GitHub and images on Docker Hub.
The project has two separate parts: a **CI part** (Jenkins and plain Docker) and a **Kubernetes part**
(autoscaling with KEDA). Both use the same two images.

![Architecture: build and publish, run and test, Kubernetes autoscaling](architecture.svg)

The sections below show each part in more detail.

## 1. Build and publish

```mermaid
flowchart LR
    GH[("GitHub repo")]
    HUB[("Docker Hub")]

    subgraph J["Jenkins (container, localhost:8083)"]
        SEED["seed job<br/>runs jobs.groovy"]
        P1["flask-app<br/>build, test, push"]
        P2["nginx-proxy<br/>build, test, push"]
        P3["integration-test<br/>run, verify, clean up"]
        P4["k8s-deploy<br/>deploy to Kubernetes"]
    end
    K8S["Kubernetes cluster"]

    GH -->|"jobs.groovy"| SEED
    SEED -.->|creates| P1
    SEED -.->|creates| P2
    SEED -.->|creates| P3
    SEED -.->|creates| P4
    GH -->|"code and Jenkinsfile"| P1
    GH -->|"code and Jenkinsfile"| P2
    P1 -->|flask-containers| HUB
    P2 -->|nginx-proxy| HUB
    HUB -->|"pull latest"| P3
    GH -->|"k8s/ files"| P4
    P4 -->|"kubectl and helm"| K8S
    HUB -->|"pull images"| K8S
```

Jenkins has no Docker engine of its own. It mounts the host's `/var/run/docker.sock`, so the images it
builds and the containers it starts are on the host, next to Jenkins and not inside it.

## 2. Request path

This is what `integration-test` runs and checks.

```mermaid
flowchart LR
    CURL["test request<br/>(curl container, host network)"]

    subgraph HOST["Host machine"]
        subgraph NET["Docker network: e2e"]
            NGINX["e2e-nginx<br/>port 80"]
            FLASK["e2e-flask<br/>port 5000<br/>name on the network: flask"]
        end
        ENGINE["Docker engine"]
    end

    CURL -->|"127.0.0.1:8085"| NGINX
    NGINX -->|"http://flask:5000<br/>+ X-Real-IP, X-Forwarded-For"| FLASK
    FLASK -->|"docker.sock: list running containers"| ENGINE
```

- Only Nginx publishes a port, and only on `127.0.0.1`. Flask is not reachable from outside the network.
- Nginx **overwrites** the IP headers, so a client cannot fake its source IP.
- Flask answers with JSON: the running containers and the `source_ip` it received from Nginx.

## 3. Kubernetes and autoscaling

Docker Desktop cluster (kind type, 3 nodes). The `k8s-deploy` job (or `k8s/deploy.ps1`) installs
everything below. The job reaches the cluster at `host.docker.internal`, using a kubeconfig stored in
Jenkins as a secret file.

```mermaid
flowchart TB
    subgraph DEMO["namespace: demo"]
        NGINX["nginx<br/>Deployment, 1 pod"]
        FLASK["flask<br/>Deployment, 1 to 5 pods"]
        RABBIT["rabbitmq cluster<br/>StatefulSet, 2 to 3 pods<br/>queue: tasks"]
        LOAD["load jobs<br/>(started by hand)"]
        HPA1["HPA for flask"]
        HPA2["HPA for rabbitmq"]
    end

    KEDA["KEDA<br/>namespace: keda"]
    METRICS["metrics-server<br/>namespace: kube-system"]

    NGINX -->|"flask:5000"| FLASK
    LOAD -->|messages| RABBIT
    KEDA -->|"reads queue length"| RABBIT
    KEDA -.->|"creates, and feeds the queue length"| HPA1
    KEDA -.->|creates| HPA2
    METRICS -->|"CPU usage"| HPA2
    HPA1 ==>|scales| FLASK
    HPA2 ==>|scales| RABBIT
```

| Target | Signal | Rule | Pods |
|---|---|---|---|
| `flask` | messages waiting in `tasks` | 1 pod per 10 messages | 1 to 5 |
| `rabbitmq` | CPU | above 70% of the requested CPU | 2 to 3 |

- `flask` and `rabbitmq` are not connected as application code: the app does not consume the queue. The
  queue length is only the signal that scales it.
- In Kubernetes the app answers 503, because the pods have no Docker engine to query.
- The RabbitMQ password is generated at deploy time and kept in a Kubernetes Secret, not in Git.

## Where things are defined

| Part | Files |
|---|---|
| Jenkins itself | `jenkins/Dockerfile`, `jenkins/compose.yaml` |
| Job creation | `jobs.groovy` |
| Application | `app/` |
| Proxy | `nginx/` |
| End-to-end test | `e2e/Jenkinsfile` |
| Kubernetes | `k8s/` (`app.yaml`, `rabbitmq.yaml`, `keda.yaml`) |
| Kubernetes deployment | `k8s/Jenkinsfile` (job `k8s-deploy`), `k8s/deploy.ps1` |

Setup steps and known limits are in the [README](README.md).
