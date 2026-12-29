#!/usr/bin/env bash
set -euo pipefail
outputs="$RUNNER_TEMP/stack-outputs.json"
task="$RUNNER_TEMP/task.json"

# ECS task definition revisions are immutable. Register one referencing the ECR digest.
role=$(jq -er .ExecutionRoleArn "$outputs")
jq --arg name "$STACK" --arg image "$IMAGE" --arg role "$role" '
  .family = $name |
  .executionRoleArn = $role |
  .containerDefinitions[0].image = $image |
  .containerDefinitions[0].logConfiguration.options["awslogs-group"] = ("/ecs/" + $name)
' infra/task-definition.json > "$task"
revision=$(aws ecs register-task-definition --cli-input-json "file://$task" \
  --query taskDefinition.taskDefinitionArn --output text)

service=$(aws ecs describe-services --cluster "$STACK" --services "$STACK")
if [[ $(jq -r '.services[0].status' <<< "$service") == ACTIVE ]]; then
  previous=$(jq -er '.services[0].taskDefinition' <<< "$service")
  printf 'Previous task definition: `%s`\n\n' "$previous" >> "$GITHUB_STEP_SUMMARY"
  aws ecs update-service --cluster "$STACK" --service "$STACK" \
    --task-definition "$revision" --query service.taskDefinition
else
  # First release only. No dummy service or placeholder image is needed at bootstrap.
  subnets=$(jq -er .Subnets "$outputs")
  sg=$(jq -er .SecurityGroupId "$outputs")
  aws ecs create-service --cluster "$STACK" --service-name "$STACK" \
    --task-definition "$revision" --launch-type FARGATE --desired-count 1 \
    --network-configuration "awsvpcConfiguration={subnets=[$subnets],securityGroups=[$sg],assignPublicIp=ENABLED}" \
    --deployment-configuration 'minimumHealthyPercent=100,maximumPercent=200,deploymentCircuitBreaker={enable=true,rollback=true}' \
    --query service.taskDefinition
fi

# The standard waiter only checks task counts. Also wait for container health checks.
for attempt in {1..60}; do
  sleep 10
  service=$(aws ecs describe-services --cluster "$STACK" --services "$STACK")
  primary=$(jq -ec '.services[0].deployments[] | select(.status == "PRIMARY")' <<< "$service")
  state=$(jq -r '.rolloutState' <<< "$primary")
  echo "$state: $(jq -r .rolloutStateReason <<< "$primary")"
  if [[ $(jq -r .taskDefinition <<< "$primary") != "$revision" || "$state" == FAILED ]]; then
    echo "Deployment failed or another revision became primary." >&2
    jq '.services[0].events[:3]' <<< "$service" >&2
    exit 1
  fi
  if [[ "$state" == COMPLETED ]]; then break; fi
done
[[ "$state" == COMPLETED ]] || { echo "Deployment timed out" >&2; exit 1; }

# A rollback can ALSO reach steady state. Verify the task actually serving the release.
task_arn=$(aws ecs list-tasks --cluster "$STACK" --service-name "$STACK" \
  --desired-status RUNNING --query 'taskArns[0]' --output text)
aws ecs describe-tasks --cluster "$STACK" --tasks "$task_arn" |
  jq -e --arg revision "$revision" --arg digest "${IMAGE##*@}" '
    .tasks[0] | .lastStatus == "RUNNING" and .healthStatus == "HEALTHY"
    and .taskDefinitionArn == $revision
    and any(.containers[]; .name == "hello" and .imageDigest == $digest)
  '
{
  echo "### Live version $VERSION"
  printf -- '- Commit: `%s`\n' "$GITHUB_SHA"
  printf -- '- Image: `%s`\n' "$IMAGE"
  printf -- '- Task definition: `%s`\n' "$revision"
  printf -- '- Running task: `%s`\n' "$task_arn"
} >> "$GITHUB_STEP_SUMMARY"
