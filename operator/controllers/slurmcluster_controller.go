package controllers

import (
	"context"
	"fmt"

	"github.com/go-logr/logr"
	appsv1 "k8s.io/api/apps/v1"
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
	slurmClusterFinalizer = "slurmcluster.slunk.io/finalizer"
)

// SlurmClusterReconciler reconciles a SlurmCluster object
type SlurmClusterReconciler struct {
	client.Client
	Scheme *runtime.Scheme
	Log    logr.Logger
}

// +kubebuilder:rbac:groups=slunk.io,resources=slurmclusters,verbs=get;list;watch;create;update;patch;delete
// +kubebuilder:rbac:groups=slunk.io,resources=slurmclusters/status,verbs=get;update;patch
// +kubebuilder:rbac:groups=slunk.io,resources=slurmclusters/finalizers,verbs=update
// +kubebuilder:rbac:groups=apps,resources=statefulsets;daemonsets;deployments,verbs=get;list;watch;create;update;patch;delete
// +kubebuilder:rbac:groups=core,resources=services;configmaps;secrets;persistentvolumeclaims,verbs=get;list;watch;create;update;patch;delete
// +kubebuilder:rbac:groups=core,resources=pods,verbs=get;list;watch

// Reconcile handles SlurmCluster reconciliation
func (r *SlurmClusterReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	log := r.Log.WithValues("slurmcluster", req.NamespacedName)
	log.Info("Reconciling SlurmCluster")

	// Fetch the SlurmCluster instance
	cluster := &slunkv1alpha1.SlurmCluster{}
	err := r.Get(ctx, req.NamespacedName, cluster)
	if err != nil {
		if errors.IsNotFound(err) {
			log.Info("SlurmCluster resource not found. Ignoring since object must be deleted")
			return ctrl.Result{}, nil
		}
		log.Error(err, "Failed to get SlurmCluster")
		return ctrl.Result{}, err
	}

	// Handle deletion
	if !cluster.DeletionTimestamp.IsZero() {
		return r.reconcileDelete(ctx, log, cluster)
	}

	// Add finalizer if not present
	if !controllerutil.ContainsFinalizer(cluster, slurmClusterFinalizer) {
		controllerutil.AddFinalizer(cluster, slurmClusterFinalizer)
		if err := r.Update(ctx, cluster); err != nil {
			return ctrl.Result{}, err
		}
	}

	// Handle suspension
	if cluster.Spec.Suspend {
		return r.reconcileSuspend(ctx, log, cluster)
	}

	// Reconcile cluster components
	if err := r.reconcileDatabase(ctx, log, cluster); err != nil {
		return r.updateStatus(ctx, cluster, slunkv1alpha1.ClusterPhaseFailed, err)
	}

	if err := r.reconcileController(ctx, log, cluster); err != nil {
		return r.updateStatus(ctx, cluster, slunkv1alpha1.ClusterPhaseFailed, err)
	}

	if err := r.reconcileCompute(ctx, log, cluster); err != nil {
		return r.updateStatus(ctx, cluster, slunkv1alpha1.ClusterPhaseFailed, err)
	}

	// Update status
	return r.updateStatus(ctx, cluster, slunkv1alpha1.ClusterPhaseRunning, nil)
}

func (r *SlurmClusterReconciler) reconcileDelete(ctx context.Context, log logr.Logger, cluster *slunkv1alpha1.SlurmCluster) (ctrl.Result, error) {
	log.Info("Deleting SlurmCluster")

	// Cleanup logic here (e.g., drain nodes, cleanup jobs)

	// Remove finalizer
	controllerutil.RemoveFinalizer(cluster, slurmClusterFinalizer)
	if err := r.Update(ctx, cluster); err != nil {
		return ctrl.Result{}, err
	}

	return ctrl.Result{}, nil
}

func (r *SlurmClusterReconciler) reconcileSuspend(ctx context.Context, log logr.Logger, cluster *slunkv1alpha1.SlurmCluster) (ctrl.Result, error) {
	log.Info("Suspending SlurmCluster")

	// Scale down components
	// Implementation here

	return ctrl.Result{}, nil
}

func (r *SlurmClusterReconciler) reconcileDatabase(ctx context.Context, log logr.Logger, cluster *slunkv1alpha1.SlurmCluster) error {
	log.Info("Reconciling database")

	// Create slurmdbd StatefulSet
	sts := r.buildSlurmdbdStatefulSet(cluster)
	if err := controllerutil.SetControllerReference(cluster, sts, r.Scheme); err != nil {
		return err
	}

	found := &appsv1.StatefulSet{}
	err := r.Get(ctx, types.NamespacedName{Name: sts.Name, Namespace: sts.Namespace}, found)
	if err != nil && errors.IsNotFound(err) {
		log.Info("Creating slurmdbd StatefulSet")
		return r.Create(ctx, sts)
	} else if err != nil {
		return err
	}

	// Update if needed
	// Implementation here

	return nil
}

func (r *SlurmClusterReconciler) reconcileController(ctx context.Context, log logr.Logger, cluster *slunkv1alpha1.SlurmCluster) error {
	log.Info("Reconciling controller")

	// Create slurmctld StatefulSet
	sts := r.buildSlurmctldStatefulSet(cluster)
	if err := controllerutil.SetControllerReference(cluster, sts, r.Scheme); err != nil {
		return err
	}

	found := &appsv1.StatefulSet{}
	err := r.Get(ctx, types.NamespacedName{Name: sts.Name, Namespace: sts.Namespace}, found)
	if err != nil && errors.IsNotFound(err) {
		log.Info("Creating slurmctld StatefulSet")
		return r.Create(ctx, sts)
	} else if err != nil {
		return err
	}

	return nil
}

func (r *SlurmClusterReconciler) reconcileCompute(ctx context.Context, log logr.Logger, cluster *slunkv1alpha1.SlurmCluster) error {
	log.Info("Reconciling compute")

	// Create slurmd DaemonSet
	ds := r.buildSlurmdDaemonSet(cluster)
	if err := controllerutil.SetControllerReference(cluster, ds, r.Scheme); err != nil {
		return err
	}

	found := &appsv1.DaemonSet{}
	err := r.Get(ctx, types.NamespacedName{Name: ds.Name, Namespace: ds.Namespace}, found)
	if err != nil && errors.IsNotFound(err) {
		log.Info("Creating slurmd DaemonSet")
		return r.Create(ctx, ds)
	} else if err != nil {
		return err
	}

	return nil
}

func (r *SlurmClusterReconciler) updateStatus(ctx context.Context, cluster *slunkv1alpha1.SlurmCluster, phase slunkv1alpha1.ClusterPhase, reconcileErr error) (ctrl.Result, error) {
	cluster.Status.Phase = phase
	cluster.Status.ObservedGeneration = cluster.Generation

	if err := r.Status().Update(ctx, cluster); err != nil {
		return ctrl.Result{}, err
	}

	if reconcileErr != nil {
		return ctrl.Result{}, reconcileErr
	}

	return ctrl.Result{}, nil
}

func (r *SlurmClusterReconciler) buildSlurmctldStatefulSet(cluster *slunkv1alpha1.SlurmCluster) *appsv1.StatefulSet {
	name := fmt.Sprintf("%s-slurmctld", cluster.Name)
	labels := map[string]string{
		"app.kubernetes.io/name":      "slurmctld",
		"app.kubernetes.io/instance":  cluster.Name,
		"app.kubernetes.io/component": "controller",
		"slunk.io/cluster":            cluster.Name,
	}

	replicas := cluster.Spec.Controller.Replicas
	if replicas == 0 {
		replicas = 2
	}

	image := cluster.Spec.Controller.Image
	if image == "" {
		image = "slunk/slurmctld:latest"
	}

	return &appsv1.StatefulSet{
		ObjectMeta: metav1.ObjectMeta{
			Name:      name,
			Namespace: cluster.Namespace,
			Labels:    labels,
		},
		Spec: appsv1.StatefulSetSpec{
			Replicas:    &replicas,
			ServiceName: name,
			Selector: &metav1.LabelSelector{
				MatchLabels: labels,
			},
			Template: corev1.PodTemplateSpec{
				ObjectMeta: metav1.ObjectMeta{
					Labels: labels,
				},
				Spec: corev1.PodSpec{
					Containers: []corev1.Container{
						{
							Name:      "slurmctld",
							Image:     image,
							Resources: cluster.Spec.Controller.Resources,
							Ports: []corev1.ContainerPort{
								{Name: "slurmctld", ContainerPort: 6817},
							},
						},
					},
				},
			},
		},
	}
}

func (r *SlurmClusterReconciler) buildSlurmdbdStatefulSet(cluster *slunkv1alpha1.SlurmCluster) *appsv1.StatefulSet {
	name := fmt.Sprintf("%s-slurmdbd", cluster.Name)
	labels := map[string]string{
		"app.kubernetes.io/name":      "slurmdbd",
		"app.kubernetes.io/instance":  cluster.Name,
		"app.kubernetes.io/component": "database",
		"slunk.io/cluster":            cluster.Name,
	}

	replicas := cluster.Spec.Database.Replicas
	if replicas == 0 {
		replicas = 1
	}

	image := cluster.Spec.Database.Image
	if image == "" {
		image = "slunk/slurmdbd:latest"
	}

	return &appsv1.StatefulSet{
		ObjectMeta: metav1.ObjectMeta{
			Name:      name,
			Namespace: cluster.Namespace,
			Labels:    labels,
		},
		Spec: appsv1.StatefulSetSpec{
			Replicas:    &replicas,
			ServiceName: name,
			Selector: &metav1.LabelSelector{
				MatchLabels: labels,
			},
			Template: corev1.PodTemplateSpec{
				ObjectMeta: metav1.ObjectMeta{
					Labels: labels,
				},
				Spec: corev1.PodSpec{
					Containers: []corev1.Container{
						{
							Name:  "slurmdbd",
							Image: image,
							Ports: []corev1.ContainerPort{
								{Name: "slurmdbd", ContainerPort: 6819},
							},
						},
					},
				},
			},
		},
	}
}

func (r *SlurmClusterReconciler) buildSlurmdDaemonSet(cluster *slunkv1alpha1.SlurmCluster) *appsv1.DaemonSet {
	name := fmt.Sprintf("%s-slurmd", cluster.Name)
	labels := map[string]string{
		"app.kubernetes.io/name":      "slurmd",
		"app.kubernetes.io/instance":  cluster.Name,
		"app.kubernetes.io/component": "compute",
		"slunk.io/cluster":            cluster.Name,
	}

	image := cluster.Spec.Compute.Image
	if image == "" {
		image = "slunk/slurmd:latest"
	}

	return &appsv1.DaemonSet{
		ObjectMeta: metav1.ObjectMeta{
			Name:      name,
			Namespace: cluster.Namespace,
			Labels:    labels,
		},
		Spec: appsv1.DaemonSetSpec{
			Selector: &metav1.LabelSelector{
				MatchLabels: labels,
			},
			Template: corev1.PodTemplateSpec{
				ObjectMeta: metav1.ObjectMeta{
					Labels: labels,
				},
				Spec: corev1.PodSpec{
					HostNetwork: true,
					HostPID:     true,
					NodeSelector: cluster.Spec.Compute.NodeSelector,
					Tolerations:  cluster.Spec.Compute.Tolerations,
					Containers: []corev1.Container{
						{
							Name:  "slurmd",
							Image: image,
							SecurityContext: &corev1.SecurityContext{
								Privileged: func() *bool { b := true; return &b }(),
							},
							Ports: []corev1.ContainerPort{
								{Name: "slurmd", ContainerPort: 6818, HostPort: 6818},
							},
						},
					},
				},
			},
		},
	}
}

// SetupWithManager sets up the controller with the Manager.
func (r *SlurmClusterReconciler) SetupWithManager(mgr ctrl.Manager) error {
	r.Log = ctrl.Log.WithName("controllers").WithName("SlurmCluster")
	return ctrl.NewControllerManagedBy(mgr).
		For(&slunkv1alpha1.SlurmCluster{}).
		Owns(&appsv1.StatefulSet{}).
		Owns(&appsv1.DaemonSet{}).
		Owns(&corev1.Service{}).
		Complete(r)
}
