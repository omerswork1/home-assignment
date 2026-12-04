FROM jenkins/jenkins:lts-jdk21
COPY --from=docker:cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=docker:cli /usr/local/libexec/docker/cli-plugins/docker-buildx /usr/local/libexec/docker/cli-plugins/docker-buildx
COPY --from=registry.k8s.io/kubectl:v1.36.1 /bin/kubectl /usr/local/bin/kubectl
COPY --from=alpine/helm:3.18.4 /usr/bin/helm /usr/local/bin/helm
RUN jenkins-plugin-cli --plugins job-dsl workflow-aggregator git credentials-binding
