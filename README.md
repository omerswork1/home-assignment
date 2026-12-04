# DevOps home assignment

Local Jenkins builds a Flask app and an Nginx reverse proxy, pushes both to Docker Hub and tests them
together. A local Kubernetes cluster runs them with RabbitMQ, and KEDA scales the app and the queue.

Diagrams of how the parts connect are in [ARCHITECTURE.md](ARCHITECTURE.md).

| Path | Content |
|---|---|
| `jobs.groovy` | Job DSL script that creates the four pipeline jobs |
| `jenkins/` | Jenkins in Docker (image and compose file) |
| `app/` | Flask app that lists the running containers, its test and Jenkinsfile |
| `nginx/` | Nginx proxy that sets the source IP headers, and its Jenkinsfile |
| `e2e/` | Pipeline that runs both containers and verifies a request |
| `k8s/` | Kubernetes manifests, deploy pipeline and script, load generators |

## Part 1: Jenkins

Requirements: Docker Desktop and a Docker Hub account.

```powershell
cd jenkins
docker compose up -d --build
docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

1. Open http://localhost:8083, finish the setup wizard.
2. Add a *Username with password* credential with ID `dockerhub` (Docker Hub user and a Read & Write token).
3. In *Manage Jenkins > Security*, turn off script security for Job DSL scripts.
4. Create a freestyle job with this repository (branch `*/main`) and the build step
   *Process Job DSLs* on `jobs.groovy`. Run it once.
5. Run `flask-app`, then `nginx-proxy`, then `integration-test`.

The fourth job, `k8s-deploy`, needs the cluster and one more credential. See Part 2.

`integration-test` publishes only Nginx, on `127.0.0.1:8085` of the Jenkins machine. It checks that the
answer lists the containers and that Nginx overwrote a fake `X-Real-IP` header with the real source IP.

The images are pushed to `<your Docker Hub user>/flask-containers` and `.../nginx-proxy`.
The Kubernetes manifests use `omersal123/...`.

### See the app in a browser

The pipeline removes its containers after the test. To keep them running:

```powershell
docker network create web
docker run -d --name flask --network web -v /var/run/docker.sock:/var/run/docker.sock omersal123/flask-containers:latest
docker run -d --name web-nginx --network web -p 127.0.0.1:8086:80 omersal123/nginx-proxy:latest
```

Open http://localhost:8086 to get the running containers and your source IP as JSON. Flask listens on
port 5000 inside the network and is not published. The container must be named `flask`, because Nginx
forwards to `http://flask:5000`.

Remove them:

```powershell
docker rm -f web-nginx flask
docker network rm web
```

## Part 2: Kubernetes and KEDA

Requirements: `kubectl`, `helm`, and the cluster. Create it in Docker Desktop by enabling Kubernetes
in the settings and choosing the **kind** cluster type (3 nodes were used here). Its context is `docker-desktop`.

Deploy in one of two ways: with the `k8s-deploy` Jenkins job, or with a script.

### Option A: from Jenkins

The Jenkins image includes `kubectl` and `helm`. The job needs a kubeconfig that reaches the cluster from
inside the Jenkins container. Create it outside the repository:

```powershell
$f = "$env:TEMP\jenkins-kubeconfig"
kubectl config view --minify --flatten --raw --context docker-desktop | Out-File -Encoding ascii $f
$port = ([uri](kubectl --kubeconfig $f config view -o jsonpath='{.clusters[0].cluster.server}')).Port
$cluster = kubectl --kubeconfig $f config view -o jsonpath='{.clusters[0].name}'
kubectl --kubeconfig $f config set-cluster $cluster --server="https://host.docker.internal:$port" --tls-server-name=localhost
```

Add it in Jenkins as a *Secret file* credential with ID `kubeconfig`, delete the local copy
(`Remove-Item $f`), and run `k8s-deploy`.

### Option B: with the script

```powershell
powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1
```

Either way installs metrics-server and KEDA, then deploys Flask, Nginx and a RabbitMQ cluster into the
namespace `demo`.

The services are internal to the cluster. To send a request through Nginx (see the 503 limit below):

```powershell
kubectl --context docker-desktop -n demo port-forward svc/nginx 8086:80
```

| Target | KEDA trigger | Pods |
|---|---|---|
| `flask` (application) | length of the `tasks` queue, 10 messages per pod | 1 to 5 |
| `rabbitmq` (queue) | CPU above 70% of the request | 2 to 3 |

### See it scale

Watch in one terminal:

```powershell
kubectl --context docker-desktop -n demo get hpa -w
```

Application, in a second terminal:

```powershell
# up: puts 100 messages in the queue
kubectl --context docker-desktop -n demo replace --force -f k8s\load-queue.yaml
# down: empties the queue (takes under a minute)
kubectl --context docker-desktop -n demo exec rabbitmq-0 -- rabbitmqctl purge_queue tasks
```

Queue:

```powershell
# up during the 3 minutes of load, down a few minutes after it ends
kubectl --context docker-desktop -n demo replace --force -f k8s\load-cpu.yaml
```

Remove everything: `kubectl --context docker-desktop delete namespace demo`

## Design notes and limits

This is a local lab, not a production setup.

- **Docker socket:** Jenkins and the Flask container mount `/var/run/docker.sock` and run as root. That
  gives full control of the host.
- **The `kubeconfig` credential has full admin access** to the cluster. Production would use a service
  account with limited permissions.
- **Job DSL script security is off**, so anyone who can change `jobs.groovy` can run code in Jenkins.
- **The app in Kubernetes answers 503 on `/`.** Pods there have no Docker engine to query, so the
  probes only check the TCP port.
- **The app does not consume messages.** The queue length is the scaling signal, and the demo empties the
  queue by purging it.
- **The `tasks` queue is a classic queue on `rabbitmq-0`.** The cluster shares access to it, but its
  messages are not replicated. A quorum queue would be the production choice.
- **RabbitMQ keeps at least 2 pods:** after growing to 3 members, 2 must be running to keep a majority.
- Scale-down waits 15 seconds instead of the default 300, to keep the
  demo short. Production values would be higher, to avoid pods being removed and recreated repeatedly.
- `latest` image tags are used by the test job and the manifests.
