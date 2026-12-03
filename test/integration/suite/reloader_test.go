package main

import (
	"testing"
	"time"

	"github.com/gruntwork-io/terratest/modules/k8s"
)

const (
	ReloaderNamespace  = "reloader"
	ReloaderDeployment = "reloader-reloader"
)

// Verify Flux successfully deploys the Reloader controller
// and the Deployment becomes available.
func TestReloaderDeployment(t *testing.T) {
	t.Parallel()

	options := k8s.NewKubectlOptions(
		"",
		"",
		ReloaderNamespace,
	)

	k8s.WaitUntilDeploymentAvailableContext(
		t,
		t.Context(),
		options,
		ReloaderDeployment,
		60,
		5*time.Second,
	)
}
