#!/usr/bin/env python3
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def aws(args, env):
    result = subprocess.run(
        ["aws", "--no-cli-pager", *args],
        env=env,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "AWS CLI failed")
    return result.stdout


def aws_environment(region, role_arn):
    env = os.environ.copy()
    if role_arn:
        credentials = json.loads(
            aws(
                [
                    "--region", region, "sts", "assume-role",
                    "--role-arn", role_arn,
                    "--role-session-name", "ApplyBlasterConfigmap",
                    "--output", "json",
                ],
                env,
            )
        )["Credentials"]
        env.update({
            "AWS_ACCESS_KEY_ID": credentials["AccessKeyId"],
            "AWS_SECRET_ACCESS_KEY": credentials["SecretAccessKey"],
            "AWS_SESSION_TOKEN": credentials["SessionToken"],
        })
    return env


def read_configmap(region, role_arn, bucket, key):
    if not bucket:
        return None

    env = aws_environment(region, role_arn)
    try:
        listing = json.loads(
            aws(
                [
                    "--region", region, "s3api", "list-objects-v2",
                    "--bucket", bucket, "--prefix", key,
                    "--max-keys", "1", "--no-paginate", "--output", "json",
                ],
                env,
            )
        )
    except RuntimeError as error:
        if "(NoSuchBucket)" in str(error):
            return None
        raise

    if not any(item["Key"] == key for item in listing.get("Contents", [])):
        return None

    with tempfile.TemporaryDirectory(prefix="eks-aws-auth-") as directory:
        path = Path(directory) / "configmap"
        aws(
            [
                "--region", region, "s3api", "get-object",
                "--bucket", bucket, "--key", key, str(path),
            ],
            env,
        )
        return path.read_bytes()


def fingerprint(content):
    return "missing" if content is None else hashlib.sha256(content).hexdigest()


def main():
    mode = sys.argv[1]
    if mode == "query":
        query = json.load(sys.stdin)
    elif mode == "apply":
        query = {
            "region": os.environ["AWS_AUTH_REGION"],
            "role_arn": os.environ["AWS_AUTH_ROLE_ARN"],
            "bucket": os.environ["AWS_AUTH_BUCKET"],
            "key": os.environ["AWS_AUTH_KEY"],
        }
    else:
        raise ValueError(f"Unknown mode: {mode}")

    content = read_configmap(query["region"], query["role_arn"], query["bucket"], query["key"])
    digest = fingerprint(content)
    if mode == "query":
        print(json.dumps({"sha256": digest}))
        return

    if digest != os.environ["AWS_AUTH_EXPECTED_SHA256"]:
        raise RuntimeError("The S3 ConfigMap changed since planning; create a new plan before applying")

    if content is None:
        content = os.environ["AWS_AUTH_DEFAULT_CONFIGMAP"].encode()
    with tempfile.TemporaryDirectory(prefix="eks-aws-auth-") as directory:
        kubeconfig = Path(directory) / "kubeconfig"
        configmap = Path(directory) / "configmap"
        kubeconfig.write_text(os.environ["AWS_AUTH_KUBECONFIG"])
        configmap.write_bytes(content)
        subprocess.run(["kubectl", "--kubeconfig", str(kubeconfig), "apply", "-f", str(configmap)], check=True)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
