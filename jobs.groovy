// Job DSL seed script: creates the pipeline jobs from this repository
def repo = 'https://github.com/omerswork1/home-assignment.git'

// job name : folder that holds its Jenkinsfile
['flask-app': 'app', 'nginx-proxy': 'nginx', 'integration-test': 'e2e', 'k8s-deploy': 'k8s'].each { name, folder ->

    pipelineJob(name) {
        definition {
            cpsScm {
                scm {
                    git {
                        remote { url(repo) }
                        branch('main')
                    }
                }
                scriptPath("${folder}/Jenkinsfile")
            }
        }
    }
}
