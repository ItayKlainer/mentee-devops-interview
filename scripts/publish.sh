#!/usr/bin/env bash
set -euo pipefail
: "${STACK:?Set the AWS_STACK_NAME repository variable}"

outputs=$(aws cloudformation describe-stacks --stack-name "$STACK" \
  --query 'Stacks[0].Outputs' --output json |
  jq -er 'map({key: .OutputKey, value: .OutputValue}) | from_entries')
repo=$(jq -er '.RepositoryUri' <<< "$outputs")
registry=${repo%%/*}
aws ecr get-login-password | docker login --username AWS --password-stdin "$registry"

lookup_digest() {
  aws ecr describe-images --repository-name "$STACK" --image-ids "imageTag=$VERSION" \
    --query 'imageDetails[0].imageDigest' --output text
}

# On retries the tag is already immutable. Confirm it contains this exact release.
if digest=$(lookup_digest 2>&1); then
  docker pull "$repo@$digest"
  bash scripts/smoke.sh "$repo@$digest" "$VERSION" "$GITHUB_SHA"
elif [[ "$digest" == *ImageNotFoundException* ]]; then
  docker tag "hello:$VERSION" "$repo:$VERSION"
  docker push "$repo:$VERSION"
  digest=$(lookup_digest)
else
  echo "$digest" >&2
  exit 1
fi

[[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]
echo "IMAGE=$repo@$digest" >> "$GITHUB_ENV"
echo "$outputs" > "$RUNNER_TEMP/stack-outputs.json"
