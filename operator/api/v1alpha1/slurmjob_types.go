package v1alpha1

import (
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

// SlurmJobSpec defines the desired state of SlurmJob
type SlurmJobSpec struct {
	// ClusterRef references the SlurmCluster to submit to
	// +kubebuilder:validation:Required
	ClusterRef corev1.LocalObjectReference `json:"clusterRef"`

	// Partition is the Slurm partition to submit to
	// +kubebuilder:default="gpu"
	Partition string `json:"partition,omitempty"`

	// Nodes is the number of nodes requested
	// +kubebuilder:validation:Minimum=1
	// +kubebuilder:default=1
	Nodes int32 `json:"nodes,omitempty"`

	// TasksPerNode is the number of tasks per node
	// +optional
	TasksPerNode int32 `json:"tasksPerNode,omitempty"`

	// CPUsPerTask is the number of CPUs per task
	// +optional
	CPUsPerTask int32 `json:"cpusPerTask,omitempty"`

	// GPUsPerNode is the number of GPUs per node
	// +optional
	GPUsPerNode int32 `json:"gpusPerNode,omitempty"`

	// Memory per node (e.g., "64G")
	// +optional
	Memory string `json:"memory,omitempty"`

	// Time limit (e.g., "24:00:00")
	// +optional
	Time string `json:"time,omitempty"`

	// Script is the job script content
	// +kubebuilder:validation:Required
	Script string `json:"script"`

	// Name is the job name
	// +optional
	Name string `json:"name,omitempty"`

	// Account is the Slurm account
	// +optional
	Account string `json:"account,omitempty"`

	// QOS is the quality of service
	// +optional
	QOS string `json:"qos,omitempty"`

	// Constraints for node selection
	// +optional
	Constraints string `json:"constraints,omitempty"`

	// Environment variables
	// +optional
	Env []corev1.EnvVar `json:"env,omitempty"`

	// WorkingDir is the working directory
	// +optional
	WorkingDir string `json:"workingDir,omitempty"`

	// Output file path pattern
	// +optional
	Output string `json:"output,omitempty"`

	// Error file path pattern
	// +optional
	Error string `json:"error,omitempty"`

	// Array job specification (e.g., "1-100%10")
	// +optional
	Array string `json:"array,omitempty"`

	// Dependency specification (e.g., "afterok:12345")
	// +optional
	Dependency string `json:"dependency,omitempty"`

	// ExclusiveNodes requests exclusive node access
	// +kubebuilder:default=true
	ExclusiveNodes bool `json:"exclusiveNodes,omitempty"`

	// TTLSecondsAfterFinished controls job cleanup
	// +optional
	TTLSecondsAfterFinished *int32 `json:"ttlSecondsAfterFinished,omitempty"`
}

// SlurmJobStatus defines the observed state of SlurmJob
type SlurmJobStatus struct {
	// Phase is the current phase of the job
	// +optional
	Phase JobPhase `json:"phase,omitempty"`

	// SlurmJobID is the Slurm job ID
	// +optional
	SlurmJobID string `json:"slurmJobId,omitempty"`

	// State is the Slurm job state
	// +optional
	State string `json:"state,omitempty"`

	// StartTime is when the job started
	// +optional
	StartTime *metav1.Time `json:"startTime,omitempty"`

	// CompletionTime is when the job completed
	// +optional
	CompletionTime *metav1.Time `json:"completionTime,omitempty"`

	// ExitCode is the job exit code
	// +optional
	ExitCode *int32 `json:"exitCode,omitempty"`

	// NodeList is the list of allocated nodes
	// +optional
	NodeList string `json:"nodeList,omitempty"`

	// Conditions represent the latest available observations
	// +optional
	Conditions []metav1.Condition `json:"conditions,omitempty"`

	// SubmitTime is when the job was submitted
	// +optional
	SubmitTime *metav1.Time `json:"submitTime,omitempty"`

	// Message provides additional status information
	// +optional
	Message string `json:"message,omitempty"`

	// ObservedGeneration is the observed generation
	// +optional
	ObservedGeneration int64 `json:"observedGeneration,omitempty"`
}

// JobPhase represents the phase of a SlurmJob
// +kubebuilder:validation:Enum=Pending;Submitting;Queued;Running;Completing;Completed;Failed;Cancelled;Timeout
type JobPhase string

const (
	JobPhasePending    JobPhase = "Pending"
	JobPhaseSubmitting JobPhase = "Submitting"
	JobPhaseQueued     JobPhase = "Queued"
	JobPhaseRunning    JobPhase = "Running"
	JobPhaseCompleting JobPhase = "Completing"
	JobPhaseCompleted  JobPhase = "Completed"
	JobPhaseFailed     JobPhase = "Failed"
	JobPhaseCancelled  JobPhase = "Cancelled"
	JobPhaseTimeout    JobPhase = "Timeout"
)

// +kubebuilder:object:root=true
// +kubebuilder:subresource:status
// +kubebuilder:printcolumn:name="Phase",type="string",JSONPath=".status.phase"
// +kubebuilder:printcolumn:name="JobID",type="string",JSONPath=".status.slurmJobId"
// +kubebuilder:printcolumn:name="State",type="string",JSONPath=".status.state"
// +kubebuilder:printcolumn:name="Nodes",type="string",JSONPath=".status.nodeList"
// +kubebuilder:printcolumn:name="Age",type="date",JSONPath=".metadata.creationTimestamp"

// SlurmJob is the Schema for the slurmjobs API
type SlurmJob struct {
	metav1.TypeMeta   `json:",inline"`
	metav1.ObjectMeta `json:"metadata,omitempty"`

	Spec   SlurmJobSpec   `json:"spec,omitempty"`
	Status SlurmJobStatus `json:"status,omitempty"`
}

// +kubebuilder:object:root=true

// SlurmJobList contains a list of SlurmJob
type SlurmJobList struct {
	metav1.TypeMeta `json:",inline"`
	metav1.ListMeta `json:"metadata,omitempty"`
	Items           []SlurmJob `json:"items"`
}

func init() {
	SchemeBuilder.Register(&SlurmJob{}, &SlurmJobList{})
}
