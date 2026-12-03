# Installs everything on the local Docker Desktop cluster. Safe to run again.
# The context is always passed explicitly, so another configured cluster is never touched.
$ErrorActionPreference = 'Stop'
$dir = $PSScriptRoot

function Invoke-Kubectl {
    kubectl --context docker-desktop -n demo @args
    if ($LASTEXITCODE) { throw "kubectl failed: $args" }
}
function Invoke-Helm {
    helm --kube-context docker-desktop @args
    if ($LASTEXITCODE) { throw "helm failed: $args" }
}

# metrics-server feeds the CPU trigger. The insecure TLS flag is needed on local clusters only.
Invoke-Helm upgrade --install metrics-server metrics-server --repo https://kubernetes-sigs.github.io/metrics-server/ -n kube-system --set 'args={--kubelet-insecure-tls}' --wait --timeout 5m
Invoke-Helm upgrade --install keda keda --repo https://kedacore.github.io/charts -n keda --create-namespace --wait --timeout 8m

if (-not (kubectl --context docker-desktop get namespace demo --ignore-not-found -o name)) {
    Invoke-Kubectl create namespace demo
}
# Random password, generated once and kept only in the cluster
if (-not (Invoke-Kubectl get secret rabbitmq --ignore-not-found -o name)) {
    $pass = [guid]::NewGuid().ToString('N')
    $cookie = [guid]::NewGuid().ToString('N')
    Invoke-Kubectl create secret generic rabbitmq --from-literal=username=demo --from-literal=password=$pass `
        --from-literal=cookie=$cookie --from-literal=uri="amqp://demo:$pass@rabbitmq.demo.svc.cluster.local:5672"
}

Invoke-Kubectl apply -f "$dir\rabbitmq.yaml"
Invoke-Kubectl rollout status statefulset/rabbitmq --timeout=6m
Invoke-Kubectl exec rabbitmq-0 '--' rabbitmqctl await_startup
# Declared from rabbitmq-0, so the queue lives on the one node that is never scaled away
Invoke-Kubectl exec rabbitmq-0 '--' sh -c 'rabbitmqadmin -u $RABBITMQ_DEFAULT_USER -p $RABBITMQ_DEFAULT_PASS declare queue --name tasks --type classic --durable true'

Invoke-Kubectl apply -f "$dir\app.yaml"
Invoke-Kubectl apply -f "$dir\keda.yaml"
Invoke-Kubectl rollout status deployment/flask --timeout=3m
Invoke-Kubectl rollout status deployment/nginx --timeout=3m
Invoke-Kubectl get 'pods,scaledobjects'
