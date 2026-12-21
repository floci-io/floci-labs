"""Check failure handling without Docker or a running Floci instance."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ShellLabsTest(unittest.TestCase):
    def run_lab(self, script, commands, **env):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            log = folder / "calls"
            for name, body in commands.items():
                command = folder / name
                command.write_text('#!/bin/bash\nprintf "%s\\n" "' + name + ' $*" >> "$CALL_LOG"\n' + body)
                command.chmod(0o755)
            result = subprocess.run(
                ["bash", str(ROOT / script)],
                env={**os.environ, "PATH": tmp + os.pathsep + os.environ["PATH"],
                     "CALL_LOG": str(log), "CLUSTER": "regression-test", **env},
                capture_output=True, text=True, timeout=10,
            )
            return result, log.read_text()

    def test_eks_missing_list_entry_fails(self):
        result, calls = self.run_lab("labs/eks-hello-cluster/run.sh", {
            "curl": "exit 0\n",
            "aws": '''case "$*" in
  *cluster.status*) echo ACTIVE ;;
  *cluster.arn*) echo arn:aws:eks:us-east-1:123456789012:cluster/regression-test ;;
  *tags.env*) echo dev ;;
  *list-clusters*) echo other-cluster ;;
esac
''',
        })
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("cluster missing", result.stdout)
        self.assertIn("--resource-arn arn:aws:eks:us-east-1:123456789012:cluster/regression-test", calls)

    def test_teardown_does_not_use_ambient_kubeconfig(self):
        result, calls = self.run_lab("labs/eks-hello-cluster/teardown.sh", {
            "aws": "exit 0\n", "kubectl": "exit 99\n",
        }, KUBECONFIG="/tmp/unrelated-cluster")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("kubectl", calls)
        self.assertIn("wait cluster-deleted", calls)

    def test_teardown_reports_api_failure(self):
        result, calls = self.run_lab("labs/eks-hello-cluster/teardown.sh", {
            "aws": "echo 'AccessDeniedException' >&2; exit 1\n",
        })
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("AccessDeniedException", result.stderr)
        self.assertNotIn("wait cluster-deleted", calls)

    def test_ec2_cleans_up_on_docker_failure(self):
        result, calls = self.run_lab("labs/ec2-open-ports-in-flight/demo.sh", {
            "curl": "exit 0\n",
            "docker": "exit 1\n",
            "aws": '''case "$*" in
  *create-security-group*) echo sg-owned ;;
  *run-instances*) echo i-owned ;;
esac
''',
        })
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("terminate-instances --instance-ids i-owned", calls)
        self.assertIn("wait instance-terminated --instance-ids i-owned", calls)
        self.assertIn("delete-security-group --group-id sg-owned", calls)


if __name__ == "__main__":
    unittest.main()
