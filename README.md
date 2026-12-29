# Hello World on ECS Fargate

A Python WSGI service served by Gunicorn on port 8080. `GET /` returns the
message, version and Git commit. ECS checks `GET /health`, which returns the
health status and version.

## First deployment

1. Get the GitHub OIDC subject for this public repository on `main`. Copy
   the command's output into the stack's **GitHubSubject**.

   ```bash
   curl -fsSL https://api.github.com/repos/ItayKlainer/mentee-devops-interview |
     jq -er '"repo:\(.owner.login)@\(.owner.id)/\(.name)@\(.id):ref:refs/heads/main"'
   ```

   [GitHub's OIDC reference](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims)
   explains the ID-based subject. Legacy repositories may use
   `repo:OWNER/REPO:ref:refs/heads/main`. Use the exact subject, without wildcards.

2. In **CloudFormation → Create stack → With new resources** in **eu-west-2**,
   upload [infra/bootstrap.yml](infra/bootstrap.yml). The account must already
   have the GitHub OIDC provider for `sts.amazonaws.com` and the IAM permissions
   boundary `candidate-exam-boundary`.

   | Field | Value |
   | --- | --- |
   | Stack name | A unique lowercase name starting with `exam-`, e.g. `exam-itay-hello` |
   | VpcId | An existing VPC with internet access |
   | SubnetIds | Public subnets in that VPC with a route to an internet gateway, preferably in two AZs |
   | GitHubSubject | The value from step 1 |
   | DemoCidr | Leave blank to block inbound traffic or use your public IPv4 with `/32` for the demo |

   Review the named IAM roles, acknowledge the named-IAM capability and create
   the stack. Wait for `CREATE_COMPLETE`. The stack creates the ECR repository,
   ECS cluster, log group, security group, GitHub deploy role and task execution
   role. The application itself needs no AWS credentials.

3. Under **GitHub → Settings → Secrets and variables → Actions → Variables**,
   add these **repository variables**.

   | Name | Value |
   | --- | --- |
   | `AWS_STACK_NAME` | The exact stack name |
   | `AWS_ROLE_ARN` | The stack's `DeployRoleArn` output |

4. Push this directory as the repository root, including `.github/workflows`.
   The [workflow](.github/workflows/release.yml) runs on every push to `main`.
   Pull requests run unit tests only. Protect `main` and review workflow changes
   because commits on this branch can assume the deployment role.

## What ships

1. Run unit tests. Read the major and minor from [VERSION](VERSION). The first
   commit of a new version line is patch zero. Count first-parent commits since
   that change, so a merge adds one patch. A retry keeps its version. Avoid
   force-pushes and reusing version lines. Bump the file for a feature or a
   breaking change. A security fix to the pinned Python base digest gets a patch.
2. Build for Linux x86-64 and run the container locally on the hosted runner.
   Check both endpoints and the commit. The Dockerfile embeds the same version
   and commit in the app and OCI labels. The dependency layer stays cacheable
   across code changes. A shared BuildKit cache can be added if builds grow.
3. Use OIDC for temporary AWS credentials. Push the tested image to private ECR
   under an immutable SemVer tag. A retry verifies any existing tag before reuse.
   Superseded builds keep their images but skip deployment.
4. Render [the task definition](infra/task-definition.json) with `repository@sha256:…`.
   The first run creates a one-task Fargate service. Later runs update it to a
   new revision. ECS starts a replacement and checks its health before draining
   the old task. The workflow checks the primary deployment, running revision,
   health and image digest, then records the result in the Actions summary.

## Prove the live version and roll back

- Open the GitHub Actions run summary. Compare the digest with **ECS → cluster →
  service → Tasks → running task → hello** and with the matching ECR tag.
- In the running task's **Logs** tab, each Gunicorn worker prints its version
  and commit at startup. This works even when inbound access is disabled.
- If you supplied a demo CIDR, copy the running task's public IPv4 address and
  run `curl -fsS http://TASK_PUBLIC_IP:8080/`. Refresh the IP after each rollout.
  With ingress disabled, use the running digest and matching ECR tag as proof.
- A failed unit test, image build or smoke test stops before ECR publication.
  The ECS deployment circuit breaker rolls back a failed rollout if a completed
  deployment exists. There is no earlier revision on the first launch.
- For a manual rollback, open the ECS service, choose **Update service**, select
  the previous successful task definition revision from the Actions summary and
  update. Verify the digest again. Keep that image in ECR. Revert the change in
  Git before the next release so the next push carries the fix.
- For startup failures, check ECS service events, stopped-task reasons and
  CloudWatch Logs under `/ecs/<stack-name>`. A workflow timeout alone does
  not cancel an in-progress ECS deployment.

## Local checks

Run from this directory. These commands use no AWS credentials.

```bash
python3 -m unittest discover -s tests -v
docker build --platform linux/amd64 --provenance=false \
  --build-arg APP_VERSION=1.0.0 --build-arg GIT_SHA=local -t hello:local .
DOCKER_DEFAULT_PLATFORM=linux/amd64 bash scripts/smoke.sh hello:local 1.0.0 local
```

## Production changes

The demo gives the task a public IP for outbound image pulls and logging. It
has no stable endpoint, TLS or high availability. For real traffic, put at
least two tasks across AZs in private subnets behind an HTTPS ALB, restrict
inbound access to the ALB security group, and provide NAT or VPC endpoints for
ECR, S3 and Logs. Add authentication, alarms for error rate and latency, a
scan threshold and traffic shifting with automatic rollback.

## Cleanup

The service runs and incurs charges until removed. After the demo, delete the
ECS service and wait for the tasks to stop. Retire unused task definitions,
empty the ECR repository once rollback is no longer needed, then delete the
stack. The shared OIDC provider and permissions boundary are outside this stack.
