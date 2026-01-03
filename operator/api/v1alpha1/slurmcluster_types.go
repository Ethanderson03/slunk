package v1alpha1

import (
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

// SlurmClusterSpec defines the desired state of SlurmCluster
type SlurmClusterSpec struct {
	// ClusterName is the name of the Slurm cluster
	// +kubebuilder:validation:Required
	ClusterName string `json:"clusterName"`

	// Controller configuration for slurmctld
	// +optional
	Controller ControllerSpec `json:"controller,omitempty"`

	// Database configuration for slurmdbd
	// +optional
	Database DatabaseSpec `json:"database,omitempty"`

	// Compute node configuration
	// +optional
	Compute ComputeSpec `json:"compute,omitempty"`

	// Authentication configuration
	// +optional
	Auth AuthSpec `json:"auth,omitempty"`

	// Networking configuration
	// +optional
	Networking NetworkingSpec `json:"networking,omitempty"`

	// Storage configuration
	// +optional
	Storage StorageSpec `json:"storage,omitempty"`

	// Suspend indicates if the cluster should be suspended
	// +optional
	Suspend bool `json:"suspend,omitempty"`
}

// ControllerSpec defines slurmctld configuration
type ControllerSpec struct {
	// Replicas is the number of slurmctld replicas
	// +kubebuilder:default=2
	// +kubebuilder:validation:Minimum=1
	Replicas int32 `json:"replicas,omitempty"`

	// Image is the container image for slurmctld
	// +optional
	Image string `json:"image,omitempty"`

	// Resources for the slurmctld container
	// +optional
	Resources corev1.ResourceRequirements `json:"resources,omitempty"`

	// NodeSelector for slurmctld pods
	// +optional
	NodeSelector map[string]string `json:"nodeSelector,omitempty"`

	// Tolerations for slurmctld pods
	// +optional
	Tolerations []corev1.Toleration `json:"tolerations,omitempty"`

	// StorageSize for slurmctld state
	// +kubebuilder:default="10Gi"
	StorageSize string `json:"storageSize,omitempty"`
}

// DatabaseSpec defines slurmdbd configuration
type DatabaseSpec struct {
	// Replicas is the number of slurmdbd replicas
	// +kubebuilder:default=1
	Replicas int32 `json:"replicas,omitempty"`

	// Image is the container image for slurmdbd
	// +optional
	Image string `json:"image,omitempty"`

	// External database configuration
	// +optional
	External *ExternalDatabaseSpec `json:"external,omitempty"`

	// StorageSize for database
	// +kubebuilder:default="50Gi"
	StorageSize string `json:"storageSize,omitempty"`
}

// ExternalDatabaseSpec defines external database connection
type ExternalDatabaseSpec struct {
	// Host is the database hostname
	Host string `json:"host"`

	// Port is the database port
	// +kubebuilder:default=3306
	Port int32 `json:"port,omitempty"`

	// Database name
	// +kubebuilder:default="slurm_acct_db"
	Database string `json:"database,omitempty"`

	// SecretRef references a secret containing credentials
	SecretRef corev1.LocalObjectReference `json:"secretRef"`
}

// ComputeSpec defines compute node configuration
type ComputeSpec struct {
	// NodeSelector for compute nodes
	// +optional
	NodeSelector map[string]string `json:"nodeSelector,omitempty"`

	// GPUPerNode is the number of GPUs per node
	// +kubebuilder:default=8
	GPUPerNode int32 `json:"gpuPerNode,omitempty"`

	// Image is the container image for slurmd
	// +optional
	Image string `json:"image,omitempty"`

	// Tolerations for compute node pods
	// +optional
	Tolerations []corev1.Toleration `json:"tolerations,omitempty"`
}

// AuthSpec defines authentication configuration
type AuthSpec struct {
	// MungeSecretRef references the munge key secret
	// +optional
	MungeSecretRef *corev1.LocalObjectReference `json:"mungeSecretRef,omitempty"`

	// JWTEnabled enables JWT authentication for REST API
	// +kubebuilder:default=true
	JWTEnabled bool `json:"jwtEnabled,omitempty"`
}

// NetworkingSpec defines networking configuration
type NetworkingSpec struct {
	// InfiniBand configuration
	// +optional
	InfiniBand *InfiniBandSpec `json:"infiniband,omitempty"`
}

// InfiniBandSpec defines InfiniBand configuration
type InfiniBandSpec struct {
	// Enabled enables InfiniBand support
	Enabled bool `json:"enabled,omitempty"`

	// Devices is the list of IB devices
	// +optional
	Devices []string `json:"devices,omitempty"`
}

// StorageSpec defines storage configuration
type StorageSpec struct {
	// Lustre configuration
	// +optional
	Lustre *LustreSpec `json:"lustre,omitempty"`
}

// LustreSpec defines Lustre storage configuration
type LustreSpec struct {
	// MGSAddress is the Lustre MGS address
	MGSAddress string `json:"mgsAddress"`

	// Mounts defines Lustre mount points
	// +optional
	Mounts []LustreMount `json:"mounts,omitempty"`
}

// LustreMount defines a Lustre mount point
type LustreMount struct {
	// Name is the mount name
	Name string `json:"name"`

	// Path is the mount path
	Path string `json:"path"`

	// FSName is the Lustre filesystem name
	FSName string `json:"fsName"`
}

// SlurmClusterStatus defines the observed state of SlurmCluster
type SlurmClusterStatus struct {
	// Phase is the current phase of the cluster
	// +optional
	Phase ClusterPhase `json:"phase,omitempty"`

	// Conditions represent the latest available observations
	// +optional
	Conditions []metav1.Condition `json:"conditions,omitempty"`

	// ControllerReady indicates if slurmctld is ready
	// +optional
	ControllerReady bool `json:"controllerReady,omitempty"`

	// DatabaseReady indicates if slurmdbd is ready
	// +optional
	DatabaseReady bool `json:"databaseReady,omitempty"`

	// ComputeNodesReady is the number of ready compute nodes
	// +optional
	ComputeNodesReady int32 `json:"computeNodesReady,omitempty"`

	// ComputeNodesTotal is the total number of compute nodes
	// +optional
	ComputeNodesTotal int32 `json:"computeNodesTotal,omitempty"`

	// ObservedGeneration is the observed generation
	// +optional
	ObservedGeneration int64 `json:"observedGeneration,omitempty"`
}

// ClusterPhase represents the phase of a SlurmCluster
// +kubebuilder:validation:Enum=Pending;Creating;Running;Updating;Failed;Terminating
type ClusterPhase string

const (
	ClusterPhasePending     ClusterPhase = "Pending"
	ClusterPhaseCreating    ClusterPhase = "Creating"
	ClusterPhaseRunning     ClusterPhase = "Running"
	ClusterPhaseUpdating    ClusterPhase = "Updating"
	ClusterPhaseFailed      ClusterPhase = "Failed"
	ClusterPhaseTerminating ClusterPhase = "Terminating"
)

// +kubebuilder:object:root=true
// +kubebuilder:subresource:status
// +kubebuilder:printcolumn:name="Phase",type="string",JSONPath=".status.phase"
// +kubebuilder:printcolumn:name="Controller",type="boolean",JSONPath=".status.controllerReady"
// +kubebuilder:printcolumn:name="Database",type="boolean",JSONPath=".status.databaseReady"
// +kubebuilder:printcolumn:name="Compute",type="string",JSONPath=".status.computeNodesReady"
// +kubebuilder:printcolumn:name="Age",type="date",JSONPath=".metadata.creationTimestamp"

// SlurmCluster is the Schema for the slurmclusters API
type SlurmCluster struct {
	metav1.TypeMeta   `json:",inline"`
	metav1.ObjectMeta `json:"metadata,omitempty"`

	Spec   SlurmClusterSpec   `json:"spec,omitempty"`
	Status SlurmClusterStatus `json:"status,omitempty"`
}

// +kubebuilder:object:root=true

// SlurmClusterList contains a list of SlurmCluster
type SlurmClusterList struct {
	metav1.TypeMeta `json:",inline"`
	metav1.ListMeta `json:"metadata,omitempty"`
	Items           []SlurmCluster `json:"items"`
}

func init() {
	SchemeBuilder.Register(&SlurmCluster{}, &SlurmClusterList{})
}
