package main

import (
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/gruntwork-io/terratest/modules/k8s"
	"github.com/stretchr/testify/require"
)

func isGrafanaK8sMonitoringNotInstalled(t *testing.T) bool {
	options := k8s.NewKubectlOptions("", "", "grafana")
	err := k8s.RunKubectlContextE(t, t.Context(), options, "get", "helmrelease", "grafana-k8s-monitoring")
	if err != nil {
		fmt.Println(err.Error())
		t.Log("Grafana k8s-monitoring helm chart not installed")
		return true
	}
	t.Log("Grafana k8s-monitoring helm chart installed")
	return false
}

func TestAlloyLogDaemonSet(t *testing.T) {
	t.Parallel()
	if isGrafanaK8sMonitoringNotInstalled(t) {
		t.Skip("Skipping test")
	} else {
		ctx := t.Context()
		options := k8s.NewKubectlOptions("", "", "grafana")
		k8s.WaitUntilDaemonSetAvailableContext(t, ctx, options, "grafana-k8s-monitoring-alloy-logs", 60, 5*time.Second)

		// Query random log pod for position files
		out, err := k8s.RunKubectlAndGetOutputContextE(t, ctx, options, "exec", "daemonset/grafana-k8s-monitoring-alloy-logs", "-c", "alloy", "--", "find", "/srv/alloy/data", "-name", "positions.yml")
		require.NoError(t, err)

		// Expected position files
		expected := []string{
			"/srv/alloy/data/node_logs.feature/loki.source.journal.worker/positions.yml",
			"/srv/alloy/data/loki.source.file.worker_nodes_logs/positions.yml",
			"/srv/alloy/data/pod_logs.feature/loki.source.file.pod_logs/positions.yml",
		}

		// Check for unexpected or missing position files
		require.ElementsMatch(t, expected, strings.Fields(out), "Found unexpected or misisng position files")
	}
}

func TestAlloyNodeExporterDaemonSet(t *testing.T) {
	t.Parallel()
	if isGrafanaK8sMonitoringNotInstalled(t) {
		t.Skip("Skipping test")
	} else {
		options := k8s.NewKubectlOptions("", "", "grafana")
		k8s.WaitUntilDaemonSetAvailableContext(t, t.Context(), options, "grafana-k8s-monitoring-node-exporter", 60, 5*time.Second)
	}
}

func TestKubeStateMetricsDeployment(t *testing.T) {
	t.Parallel()
	if isGrafanaK8sMonitoringNotInstalled(t) {
		t.Skip("Skipping test")
	} else {
		options := k8s.NewKubectlOptions("", "", "grafana")
		k8s.WaitUntilDeploymentAvailableContext(t, t.Context(), options, "grafana-k8s-monitoring-kube-state-metrics", 60, 5*time.Second)
	}
}

func TestAlloyOperatorDeployment(t *testing.T) {
	t.Parallel()
	if isGrafanaK8sMonitoringNotInstalled(t) {
		t.Skip("Skipping test")
	} else {
		options := k8s.NewKubectlOptions("", "", "grafana")
		k8s.WaitUntilDeploymentAvailableContext(t, t.Context(), options, "grafana-k8s-monitoring-alloy-operator", 60, 5*time.Second)
	}
}

func TestAlloySingletonDeployment(t *testing.T) {
	t.Parallel()
	if isGrafanaK8sMonitoringNotInstalled(t) {
		t.Skip("Skipping test")
	} else {
		options := k8s.NewKubectlOptions("", "", "grafana")
		k8s.WaitUntilDeploymentAvailableContext(t, t.Context(), options, "grafana-k8s-monitoring-alloy-singleton", 60, 5*time.Second)
	}
}

func TestAlloyStatefulSet(t *testing.T) {
	t.Parallel()
	if isGrafanaK8sMonitoringNotInstalled(t) {
		t.Skip("Skipping test")
	} else {
		options := k8s.NewKubectlOptions("", "", "grafana")
		k8s.WaitUntilPodAvailableContext(t, t.Context(), options, "grafana-k8s-monitoring-alloy-0", 60, 5*time.Second) // terratest doesn't have an equivalent for StatefulSet
	}
}
