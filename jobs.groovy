// Job DSL seed script: creates the pipeline jobs from this repository
def repo = 'https://github.com/omerswork1/home-assignment.git'

pipelineJob('flask-app') {
    definition {
        cpsScm {
            scm {
                git {
                    remote { url(repo) }
                    branch('main')
                }
            }
            scriptPath('app/Jenkinsfile')
        }
    }
}
