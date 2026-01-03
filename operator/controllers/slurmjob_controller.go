package controllers

import (
	"context"
	"fmt"
	"time"

	"github.com/go-logr/logr"
	batchv1 "k8s.io/api/batch/v1"
	corev1 "k8s.io/api/core/v1"
	"k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"

	slunkv1alpha1 "github.com/slunk/slunk-operator/api/v1alpha1"
)

const (
	slurmJobFinalizer = "slurmjob.slunk.io/finalizer"
	requeueueInterval = 30 * time.Second
)

// SlurmJobReconciler reconciles a SlurmJob object
type SlurmJobReconciler struct {
	client.Client
	Scheme *runtime.Scheme
	Log    logr.Logger
}

// +kubebuilder:rbac:groups=slunk.io,resources=slurmjobs,verbs=get;list;watch;create;update;patch;delete
// +kubebuilder:rbac:groups=slunk.io,resources=slurmjobs/status,verbs=get;update;patch
// +kubebuilder:rbac:groups=slunk.io,resources=slurmjobs/finalizers,verbs=update
// +kubebuilder:rbac:groups=slunk.io,resources=slurmclusters,verbs=get;list;watch
// +kubebuilder:rbac:groups=batch,resources=jobs,verbs=get;list;watch;create;update;patch;delete
// +kubebuilder:rbac:groups=core,resources=pods,verbs=get;list;watch;create;delete
// +kubebuilder:rbac:groups=core,resources=pods/exec,verbs=create

// Reconcile handles SlurmJob reconciliation
func (r *SlurmJobReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	log := r.Log.WithValues("slurmjob", req.NamespacedName)
	log.Info("Reconciling SlurmJob")

	// Fetch the SlurmJob instance
	job := &slunkv1alpha1.SlurmJob{}
	err := r.Get(ctx, req.NamespacedName, job)
	if err != nil {
		if errors.IsNotFound(err) {
			return ctrl.Result{}, nil
		}
		return ctrl.Result{}, err
	}

	// Handle deletion
	if !job.DeletionTimestamp.IsZero() {
		return r.reconcileDelete(ctx, log, job)
	}

	// Add finalizer if not present
	if !controllerutil.ContainsFinalizer(job, slurmJobFinalizer) {
		controllerutil.AddFinalizer(job, slurmJobFinalizer)
		if err := r.Update(ctx, job); err != nil {
			return ctrl.Result{}, err
		}
	}

	// Get the referenced SlurmCluster
	cluster := &slunkv1alpha1.SlurmCluster{}
	err = r.Get(ctx, types.NamespacedName{
		Name:      job.Spec.ClusterRef.Name,
		Namespace: job.Namespace,
	}, cluster)
	if err != nil {
		log.Error(err, "Failed to get SlurmCluster")
		return r.updateJobStatus(ctx, job, slunkv1alpha1.JobPhaseFailed, "", "Cluster not found")
	}

	// Check cluster readiness
	if cluster.Status.Phase != slunkv1alpha1.ClusterPhaseRunning {
		log.Info("Cluster not ready, requeuing")
		return ctrl.Result{RequeueAfter: requeueueInterval}, nil
	}

	// Handle job based on phase
	switch job.Status.Phase {
	case "", slunkv1alpha1.JobPhasePending:
		return r.submitJob(ctx, log, job, cluster)
	case slunkv1alpha1.JobPhaseSubmitting:
		return r.checkSubmission(ctx, log, job, cluster)
	case slunkv1alpha1.JobPhaseQueued, slunkv1alpha1.JobPhaseRunning:
		return r.monitorJob(ctx, log, job, cluster)
	case slunkv1alpha1.JobPhaseCompleting:
		return r.completeJob(ctx, log, job)
	case slunkv1alpha1.JobPhaseCompleted, slunkv1alpha1.JobPhaseFailed, slunkv1alpha1.JobPhaseCancelled:
		return r.cleanupJob(ctx, log, job)
	}

	return ctrl.Result{}, nil
}

func (r *SlurmJobReconciler) reconcileDelete(ctx context.Context, log logr.Logger, job *slunkv1alpha1.SlurmJob) (ctrl.Result, error) {
	log.Info("Deleting SlurmJob")

	// Cancel job in Slurm if running
	if job.Status.SlurmJobID != "" && job.Status.Phase != slunkv1alpha1.JobPhaseCompleted {
		log.Info("Cancelling Slurm job", "jobId", job.Status.SlurmJobID)
		// Would exec into slurmctld pod and run scancel
	}

	// Remove finalizer
	controllerutil.RemoveFinalizer(job, slurmJobFinalizer)
	if err := r.Update(ctx, job); err != nil {
		return ctrl.Result{}, err
	}

	return ctrl.Result{}, nil
}

func (r *SlurmJobReconciler) submitJob(ctx context.Context, log logr.Logger, job *slunkv1alpha1.SlurmJob, cluster *slunkv1alpha1.SlurmCluster) (ctrl.Result, error) {
	log.Info("Submitting job to Slurm")

	// Create a K8s Job to submit to Slurm
	submitJob := r.buildSubmitJob(job, cluster)
	if err := controllerutil.SetControllerReference(job, submitJob, r.Scheme); err != nil {
		return ctrl.Result{}, err
	}

	if err := r.Create(ctx, submitJob); err != nil {
		if !errors.IsAlreadyExists(err) {
			return ctrl.Result{}, err
		}
	}

	now := metav1.Now()
	job.Status.SubmitTime = &now

	return r.updateJobStatus(ctx, job, slunkv1alpha1.JobPhaseSubmitting, "", "")
}

func (r *SlurmJobReconciler) checkSubmission(ctx context.Context, log logr.Logger, job *slunkv1alpha1.SlurmJob, cluster *slunkv1alpha1.SlurmCluster) (ctrl.Result, error) {
	log.Info("Checking job submission status")

	// Check K8s submit job status
	submitJobName := fmt.Sprintf("%s-submit", job.Name)
	k8sJob := &batchv1.Job{}
	err := r.Get(ctx, types.NamespacedName{Name: submitJobName, Namespace: job.Namespace}, k8sJob)
	if err != nil {
		return ctrl.Result{RequeueAfter: requeueueInterval}, nil
	}

	// Check if submission completed
	if k8sJob.Status.Succeeded > 0 {
		// Would parse job ID from logs
		job.Status.SlurmJobID = "12345" // Placeholder
		return r.updateJobStatus(ctx, job, slunkv1alpha1.JobPhaseQueued, job.Status.SlurmJobID, "")
	}

	if k8sJob.Status.Failed > 0 {
		return r.updateJobStatus(ctx, job, slunkv1alpha1.JobPhaseFailed, "", "Submission failed")
	}

	return ctrl.Result{RequeueAfter: requeueueInterval}, nil
}

func (r *SlurmJobReconciler) monitorJob(ctx context.Context, log logr.Logger, job *slunkv1alpha1.SlurmJob, cluster *slunkv1alpha1.SlurmCluster) (ctrl.Result, error) {
	log.Info("Monitoring job", "jobId", job.Status.SlurmJobID)

	// Would exec into slurmctld and run scontrol show job
	// For now, simulate state transitions
	state := job.Status.State

	switch state {
	case "PENDING":
		job.Status.State = "RUNNING"
		now := metav1.Now()
		job.Status.StartTime = &now
		return r.updateJobStatus(ctx, job, slunkv1alpha1.JobPhaseRunning, job.Status.SlurmJobID, "")
	case "RUNNING":
		// Check completion
		return ctrl.Result{RequeueAfter: requeueueInterval}, nil
	case "COMPLETED":
		return r.updateJobStatus(ctx, job, slunkv1alpha1.JobPhaseCompleting, job.Status.SlurmJobID, "")
	case "FAILED", "CANCELLED", "TIMEOUT":
		phase := slunkv1alpha1.JobPhaseFailed
		if state == "CANCELLED" {
			phase = slunkv1alpha1.JobPhaseCancelled
		} else if state == "TIMEOUT" {
			phase = slunkv1alpha1.JobPhaseTimeout
		}
		return r.updateJobStatus(ctx, job, phase, job.Status.SlurmJobID, state)
	}

	return ctrl.Result{RequeueAfter: requeueueInterval}, nil
}

func (r *SlurmJobReconciler) completeJob(ctx context.Context, log logr.Logger, job *slunkv1alpha1.SlurmJob) (ctrl.Result, error) {
	log.Info("Completing job", "jobId", job.Status.SlurmJobID)

	now := metav1.Now()
	job.Status.CompletionTime = &now
	exitCode := int32(0)
	job.Status.ExitCode = &exitCode

	return r.updateJobStatus(ctx, job, slunkv1alpha1.JobPhaseCompleted, job.Status.SlurmJobID, "")
}

func (r *SlurmJobReconciler) cleanupJob(ctx context.Context, log logr.Logger, job *slunkv1alpha1.SlurmJob) (ctrl.Result, error) {
	// Handle TTL cleanup
	if job.Spec.TTLSecondsAfterFinished != nil && job.Status.CompletionTime != nil {
		ttl := time.Duration(*job.Spec.TTLSecondsAfterFinished) * time.Second
		if time.Since(job.Status.CompletionTime.Time) > ttl {
			log.Info("TTL expired, deleting job")
			if err := r.Delete(ctx, job); err != nil {
				return ctrl.Result{}, err
			}
		}
	}

	return ctrl.Result{}, nil
}

func (r *SlurmJobReconciler) updateJobStatus(ctx context.Context, job *slunkv1alpha1.SlurmJob, phase slunkv1alpha1.JobPhase, jobID string, message string) (ctrl.Result, error) {
	job.Status.Phase = phase
	if jobID != "" {
		job.Status.SlurmJobID = jobID
	}
	if message != "" {
		job.Status.Message = message
	}
	job.Status.ObservedGeneration = job.Generation

	if err := r.Status().Update(ctx, job); err != nil {
		return ctrl.Result{}, err
	}

	return ctrl.Result{RequeueAfter: requeueueInterval}, nil
}

func (r *SlurmJobReconciler) buildSubmitJob(job *slunkv1alpha1.SlurmJob, cluster *slunkv1alpha1.SlurmCluster) *batchv1.Job {
	name := fmt.Sprintf("%s-submit", job.Name)
	labels := map[string]string{
		"app.kubernetes.io/name":      "slurm-submit",
		"app.kubernetes.io/instance":  job.Name,
		"app.kubernetes.io/component": "submit",
		"slunk.io/cluster":            cluster.Name,
		"slunk.io/job":                job.Name,
	}

	// Build sbatch command
	sbatchCmd := r.buildSbatchCommand(job)

	return &batchv1.Job{
		ObjectMeta: metav1.ObjectMeta{
			Name:      name,
			Namespace: job.Namespace,
			Labels:    labels,
		},
		Spec: batchv1.JobSpec{
			Template: corev1.PodTemplateSpec{
				ObjectMeta: metav1.ObjectMeta{
					Labels: labels,
				},
				Spec: corev1.PodSpec{
					RestartPolicy: corev1.RestartPolicyNever,
					Containers: []corev1.Container{
						{
							Name:  "submit",
							Image: cluster.Spec.Controller.Image,
							Command: []string{"/bin/bash", "-c"},
							Args:    []string{sbatchCmd},
						},
					},
				},
			},
		},
	}
}

func (r *SlurmJobReconciler) buildSbatchCommand(job *slunkv1alpha1.SlurmJob) string {
	cmd := "sbatch"

	if job.Spec.Name != "" {
		cmd += fmt.Sprintf(" --job-name=%s", job.Spec.Name)
	}
	if job.Spec.Partition != "" {
		cmd += fmt.Sprintf(" --partition=%s", job.Spec.Partition)
	}
	if job.Spec.Nodes > 0 {
		cmd += fmt.Sprintf(" --nodes=%d", job.Spec.Nodes)
	}
	if job.Spec.GPUsPerNode > 0 {
		cmd += fmt.Sprintf(" --gpus-per-node=%d", job.Spec.GPUsPerNode)
	}
	if job.Spec.Time != "" {
		cmd += fmt.Sprintf(" --time=%s", job.Spec.Time)
	}
	if job.Spec.Account != "" {
		cmd += fmt.Sprintf(" --account=%s", job.Spec.Account)
	}
	if job.Spec.ExclusiveNodes {
		cmd += " --exclusive"
	}

	// Add script
	cmd += fmt.Sprintf(" <<'SLUNK_SCRIPT'\n%s\nSLUNK_SCRIPT", job.Spec.Script)

	return cmd
}

// SetupWithManager sets up the controller with the Manager.
func (r *SlurmJobReconciler) SetupWithManager(mgr ctrl.Manager) error {
	r.Log = ctrl.Log.WithName("controllers").WithName("SlurmJob")
	return ctrl.NewControllerManagedBy(mgr).
		For(&slunkv1alpha1.SlurmJob{}).
		Owns(&batchv1.Job{}).
		Complete(r)
}
