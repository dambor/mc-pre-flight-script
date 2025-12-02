#!/usr/bin/env bash
#
# Mission Control Installation Requirements Checker
# Based on: https://docs.datastax.com/en/mission-control/install/installation-requirements.html
#

# Don't exit on error - we want to continue checking even if something fails
set -u

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Counters
PASS=0
FAIL=0
WARN=0

# Installation type (default: kubernetes)
INSTALL_TYPE="${1:-kubernetes}"

print_header() {
    echo -e "\n${BLUE}═══════════════════════════════════════════════════════════════${NC}"
    echo -e "${BLUE}  Mission Control Pre-Installation Requirements Checker${NC}"
    echo -e "${BLUE}  Installation Type: ${YELLOW}${INSTALL_TYPE}${NC}"
    echo -e "${BLUE}═══════════════════════════════════════════════════════════════${NC}\n"
}

print_section() {
    echo -e "\n${BLUE}▶ $1${NC}"
    echo -e "${BLUE}─────────────────────────────────────────────────────────────────${NC}"
}

pass() {
    echo -e "  ${GREEN}✓${NC} $1"
    ((PASS++))
}

fail() {
    echo -e "  ${RED}✗${NC} $1"
    ((FAIL++))
}

warn() {
    echo -e "  ${YELLOW}⚠${NC} $1"
    ((WARN++))
}

info() {
    echo -e "  ${BLUE}ℹ${NC} $1"
}

check_command() {
    if command -v "$1" &> /dev/null; then
        pass "$2 is installed ($(command -v $1))"
        return 0
    else
        fail "$2 is not installed"
        return 1
    fi
}

# ─────────────────────────────────────────────────────────────────
# Storage Remediation Guide
# ─────────────────────────────────────────────────────────────────
print_storage_remediation() {
    echo -e "  ${GREEN}╔═══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "  ${GREEN}║               REMEDIATION OPTIONS                             ║${NC}"
    echo -e "  ${GREEN}╚═══════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    # Detect environment to provide tailored advice
    local detected_env="unknown"
    
    # Check for cloud providers
    if kubectl get nodes -o jsonpath='{.items[0].spec.providerID}' 2>/dev/null | grep -qi "aws"; then
        detected_env="eks"
    elif kubectl get nodes -o jsonpath='{.items[0].spec.providerID}' 2>/dev/null | grep -qi "gce"; then
        detected_env="gke"
    elif kubectl get nodes -o jsonpath='{.items[0].spec.providerID}' 2>/dev/null | grep -qi "azure"; then
        detected_env="aks"
    elif kubectl get nodes -o jsonpath='{.items[0].metadata.labels}' 2>/dev/null | grep -qi "openshift"; then
        detected_env="openshift"
    elif [[ $(kubectl get nodes --no-headers 2>/dev/null | wc -l) -eq 1 ]]; then
        detected_env="single-node"
    fi
    
    info "Detected environment: ${detected_env}"
    echo ""
    
    # ─────────────────────────────────────────────────────────────────
    # OPTION A: Single Node / Bare Metal / Dev Environment
    # ─────────────────────────────────────────────────────────────────
    echo -e "  ${YELLOW}═══ OPTION A: Single Node / Bare Metal / Dev Environment ═══${NC}"
    echo ""
    echo "  Install Rancher's local-path-provisioner (fast, simple):"
    echo ""
    echo -e "  ${GREEN}# 1. Install the provisioner${NC}"
    echo "  kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/v0.0.30/deploy/local-path-storage.yaml"
    echo ""
    echo -e "  ${GREEN}# 2. Mark it as default${NC}"
    echo "  kubectl patch storageclass local-path -p '{\"metadata\": {\"annotations\":{\"storageclass.kubernetes.io/is-default-class\":\"true\"}}}'"
    echo ""
    echo -e "  ${GREEN}# 3. Verify${NC}"
    echo "  kubectl get sc"
    echo ""
    echo -e "  ${RED}⚠ WARNING: local-path does NOT support:${NC}"
    echo "    - High availability (data is node-local)"
    echo "    - Volume expansion"
    echo "    - Multi-node read/write"
    echo "  Use only for dev/test environments!"
    echo ""
    
    # ─────────────────────────────────────────────────────────────────
    # OPTION B: AWS EKS
    # ─────────────────────────────────────────────────────────────────
    echo -e "  ${YELLOW}═══ OPTION B: AWS EKS ═══${NC}"
    echo ""
    echo "  Install the EBS CSI Driver:"
    echo ""
    echo -e "  ${GREEN}# 1. Create IAM OIDC provider (if not exists)${NC}"
    echo "  eksctl utils associate-iam-oidc-provider --cluster <cluster-name> --approve"
    echo ""
    echo -e "  ${GREEN}# 2. Create IAM service account for EBS CSI${NC}"
    echo "  eksctl create iamserviceaccount \\"
    echo "    --name ebs-csi-controller-sa \\"
    echo "    --namespace kube-system \\"
    echo "    --cluster <cluster-name> \\"
    echo "    --attach-policy-arn arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy \\"
    echo "    --approve"
    echo ""
    echo -e "  ${GREEN}# 3. Install EBS CSI Driver addon${NC}"
    echo "  eksctl create addon --name aws-ebs-csi-driver --cluster <cluster-name> \\"
    echo "    --service-account-role-arn arn:aws:iam::<account-id>:role/AmazonEKS_EBS_CSI_DriverRole"
    echo ""
    echo -e "  ${GREEN}# 4. Create and set default StorageClass${NC}"
    cat << 'EOF'
  kubectl apply -f - <<YAML
  apiVersion: storage.k8s.io/v1
  kind: StorageClass
  metadata:
    name: ebs-sc
    annotations:
      storageclass.kubernetes.io/is-default-class: "true"
  provisioner: ebs.csi.aws.com
  volumeBindingMode: WaitForFirstConsumer
  allowVolumeExpansion: true
  parameters:
    type: gp3
    encrypted: "true"
  YAML
EOF
    echo ""
    
    # ─────────────────────────────────────────────────────────────────
    # OPTION C: OpenShift
    # ─────────────────────────────────────────────────────────────────
    echo -e "  ${YELLOW}═══ OPTION C: OpenShift ═══${NC}"
    echo ""
    echo "  OpenShift typically has storage pre-configured. Check available options:"
    echo ""
    echo -e "  ${GREEN}# List available StorageClasses${NC}"
    echo "  oc get sc"
    echo ""
    echo -e "  ${GREEN}# Set a StorageClass as default${NC}"
    echo "  oc patch storageclass <name> -p '{\"metadata\": {\"annotations\":{\"storageclass.kubernetes.io/is-default-class\":\"true\"}}}'"
    echo ""
    echo "  Common OpenShift storage options:"
    echo "    - ocs-storagecluster-ceph-rbd (OpenShift Data Foundation)"
    echo "    - thin / thick (vSphere)"
    echo "    - managed-premium (Azure)"
    echo ""
    
    # ─────────────────────────────────────────────────────────────────
    # OPTION D: GKE
    # ─────────────────────────────────────────────────────────────────
    echo -e "  ${YELLOW}═══ OPTION D: Google GKE ═══${NC}"
    echo ""
    echo "  GKE usually has 'standard' or 'standard-rwo' as default. If not:"
    echo ""
    echo -e "  ${GREEN}# Set standard-rwo as default${NC}"
    echo "  kubectl patch storageclass standard-rwo -p '{\"metadata\": {\"annotations\":{\"storageclass.kubernetes.io/is-default-class\":\"true\"}}}'"
    echo ""
    
    # ─────────────────────────────────────────────────────────────────
    # OPTION E: Azure AKS
    # ─────────────────────────────────────────────────────────────────
    echo -e "  ${YELLOW}═══ OPTION E: Azure AKS ═══${NC}"
    echo ""
    echo "  AKS typically has 'default' or 'managed-premium'. If not set:"
    echo ""
    echo -e "  ${GREEN}# Set managed-csi as default${NC}"
    echo "  kubectl patch storageclass managed-csi -p '{\"metadata\": {\"annotations\":{\"storageclass.kubernetes.io/is-default-class\":\"true\"}}}'"
    echo ""
    
    # ─────────────────────────────────────────────────────────────────
    # OPTION F: Static PVs (Last Resort)
    # ─────────────────────────────────────────────────────────────────
    echo -e "  ${YELLOW}═══ OPTION F: Manual Static PVs (Last Resort) ═══${NC}"
    echo ""
    echo "  If dynamic provisioning is not available, create PVs manually:"
    echo ""
    cat << 'EOF'
  kubectl apply -f - <<YAML
  apiVersion: v1
  kind: PersistentVolume
  metadata:
    name: mc-pv-001
  spec:
    capacity:
      storage: 100Gi
    accessModes:
      - ReadWriteOnce
    persistentVolumeReclaimPolicy: Retain
    hostPath:
      path: /mnt/data/mc-pv-001
  YAML
EOF
    echo ""
    echo -e "  ${RED}⚠ WARNING: hostPath PVs are NOT suitable for production!${NC}"
    echo ""
}

# ─────────────────────────────────────────────────────────────────
# Check Mission Control PVCs
# ─────────────────────────────────────────────────────────────────
check_mission_control_pvcs() {
    print_section "Mission Control PVC Status"
    
    # Check if namespace exists
    if ! kubectl get ns mission-control &> /dev/null; then
        info "Namespace 'mission-control' does not exist yet (pre-installation check)"
        return
    fi
    
    local pvc_issues=false
    local pending_pvcs=""
    
    # Get all PVCs in mission-control namespace
    echo ""
    echo -e "  ${BLUE}PVCs in mission-control namespace:${NC}"
    echo ""
    printf "  %-45s %-10s %-10s %-20s\n" "NAME" "STATUS" "SIZE" "STORAGECLASS"
    echo "  ────────────────────────────────────────────────────────────────────────────────────"
    
    while IFS= read -r line; do
        local pvc_name pvc_status pvc_vol pvc_size pvc_sc
        pvc_name=$(echo "$line" | awk '{print $1}')
        pvc_status=$(echo "$line" | awk '{print $2}')
        pvc_vol=$(echo "$line" | awk '{print $3}')
        pvc_size=$(echo "$line" | awk '{print $4}')
        pvc_sc=$(echo "$line" | awk '{print $6}')
        
        if [[ "$pvc_status" == "Pending" ]]; then
            printf "  ${RED}%-45s %-10s %-10s %-20s${NC}\n" "$pvc_name" "$pvc_status" "${pvc_size:-N/A}" "${pvc_sc:-<none>}"
            pvc_issues=true
            pending_pvcs="${pending_pvcs} ${pvc_name}"
        elif [[ "$pvc_status" == "Bound" ]]; then
            printf "  ${GREEN}%-45s %-10s %-10s %-20s${NC}\n" "$pvc_name" "$pvc_status" "$pvc_size" "$pvc_sc"
        else
            printf "  ${YELLOW}%-45s %-10s %-10s %-20s${NC}\n" "$pvc_name" "$pvc_status" "${pvc_size:-N/A}" "${pvc_sc:-<none>}"
        fi
    done < <(kubectl get pvc -n mission-control --no-headers 2>/dev/null)
    
    echo ""
    
    # Check critical PVCs
    local critical_pvcs=("kotsadm-rqlite-kotsadm-rqlite-0" "kotsadm-minio-kotsadm-minio-0")
    
    for pvc in "${critical_pvcs[@]}"; do
        local status
        status=$(kubectl get pvc -n mission-control "$pvc" -o jsonpath='{.status.phase}' 2>/dev/null || echo "NotFound")
        
        if [[ "$status" == "Pending" ]]; then
            fail "Critical PVC '${pvc}' is PENDING!"
            pvc_issues=true
        elif [[ "$status" == "Bound" ]]; then
            pass "Critical PVC '${pvc}' is Bound"
        fi
    done
    
    # If there are pending PVCs, show remediation
    if [[ "$pvc_issues" == "true" ]]; then
        echo ""
        echo -e "  ${RED}┌─────────────────────────────────────────────────────────────────┐${NC}"
        echo -e "  ${RED}│  CRITICAL: Pending PVCs detected - Installation will fail!     │${NC}"
        echo -e "  ${RED}└─────────────────────────────────────────────────────────────────┘${NC}"
        echo ""
        echo -e "  ${YELLOW}Root Cause Analysis:${NC}"
        
        # Check why PVCs are pending
        for pvc in $pending_pvcs; do
            pvc=$(echo "$pvc" | xargs)  # trim whitespace
            [[ -z "$pvc" ]] && continue
            
            echo ""
            echo "  PVC: ${pvc}"
            local events
            events=$(kubectl describe pvc -n mission-control "$pvc" 2>/dev/null | grep -A5 "Events:" | tail -5)
            if [[ -n "$events" ]]; then
                echo "  Events:"
                echo "$events" | sed 's/^/    /'
            fi
        done
        
        echo ""
        echo -e "  ${GREEN}═══ REMEDIATION STEPS ═══${NC}"
        echo ""
        echo -e "  ${GREEN}# 1. First, ensure you have a default StorageClass (see above)${NC}"
        echo ""
        echo -e "  ${GREEN}# 2. Delete the pending PVCs (safe for new installation)${NC}"
        echo "  kubectl -n mission-control delete pvc${pending_pvcs}"
        echo ""
        echo -e "  ${GREEN}# 3. Watch PVCs recreate and bind${NC}"
        echo "  kubectl -n mission-control get pvc -w"
        echo ""
        echo -e "  ${GREEN}# 4. Verify StatefulSets become ready${NC}"
        echo "  kubectl -n mission-control get statefulset"
        echo "  kubectl -n mission-control rollout status statefulset kotsadm-rqlite"
        echo "  kubectl -n mission-control rollout status statefulset kotsadm-minio"
        echo ""
        echo -e "  ${GREEN}# 5. If installation timed out, retry with longer timeout${NC}"
        echo "  kubectl kots install mission-control --wait-duration 10m"
        echo ""
    fi
    
    # Check StatefulSets
    print_section "Mission Control StatefulSets"
    
    local sts_issues=false
    while IFS= read -r line; do
        local sts_name sts_ready
        sts_name=$(echo "$line" | awk '{print $1}')
        sts_ready=$(echo "$line" | awk '{print $2}')
        
        local ready_count total_count
        ready_count=$(echo "$sts_ready" | cut -d'/' -f1)
        total_count=$(echo "$sts_ready" | cut -d'/' -f2)
        
        if [[ "$ready_count" -eq "$total_count" && "$total_count" -gt 0 ]]; then
            pass "StatefulSet ${sts_name}: ${sts_ready} READY"
        else
            fail "StatefulSet ${sts_name}: ${sts_ready} (NOT READY)"
            sts_issues=true
        fi
    done < <(kubectl get statefulset -n mission-control --no-headers 2>/dev/null)
    
    if [[ "$sts_issues" == "true" ]]; then
        echo ""
        echo -e "  ${YELLOW}Check pod status for more details:${NC}"
        echo "  kubectl -n mission-control get pods"
        echo "  kubectl -n mission-control describe pod <pod-name>"
    fi
}

# ─────────────────────────────────────────────────────────────────
# CPU & Memory Checks
# ─────────────────────────────────────────────────────────────────
check_local_resources() {
    print_section "Local System Resources"
    
    # CPU cores
    local cpu_cores
    if [[ "$OSTYPE" == "darwin"* ]]; then
        cpu_cores=$(sysctl -n hw.ncpu 2>/dev/null || echo 0)
    else
        cpu_cores=$(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo 2>/dev/null || echo 0)
    fi
    
    info "Detected CPU cores: ${cpu_cores}"
    if [[ $cpu_cores -ge 32 ]]; then
        pass "CPU cores meet platform requirements (≥32 cores)"
    elif [[ $cpu_cores -ge 16 ]]; then
        warn "CPU cores meet minimum database requirements (≥16 cores), but platform needs ≥32"
    else
        fail "CPU cores below minimum (found: ${cpu_cores}, need: ≥16 for DB, ≥32 for platform)"
    fi
    
    # Memory
    local mem_gb
    if [[ "$OSTYPE" == "darwin"* ]]; then
        mem_gb=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1024 / 1024 / 1024 ))
    else
        mem_gb=$(awk '/MemTotal/ {printf "%.0f", $2/1024/1024}' /proc/meminfo 2>/dev/null || echo 0)
    fi
    
    info "Detected RAM: ${mem_gb} GB"
    if [[ $mem_gb -ge 64 ]]; then
        pass "Memory meets requirements (≥64 GB)"
    elif [[ $mem_gb -ge 32 ]]; then
        warn "Memory meets minimum for small deployments (≥32 GB), production needs ≥64 GB"
    else
        fail "Memory below minimum (found: ${mem_gb} GB, need: ≥64 GB)"
    fi
}

# ─────────────────────────────────────────────────────────────────
# Kubernetes Checks
# ─────────────────────────────────────────────────────────────────
check_kubernetes() {
    print_section "Kubernetes Environment"
    
    if ! check_command kubectl "kubectl"; then
        warn "Cannot perform Kubernetes checks without kubectl"
        return
    fi
    
    # Cluster connectivity
    if kubectl cluster-info &> /dev/null; then
        pass "Connected to Kubernetes cluster"
        
        local k8s_version
        k8s_version=$(kubectl version --short 2>/dev/null | grep "Server" | awk '{print $3}' || \
                      kubectl version -o json 2>/dev/null | jq -r '.serverVersion.gitVersion' || echo "unknown")
        info "Kubernetes version: ${k8s_version}"
    else
        fail "Cannot connect to Kubernetes cluster"
        return
    fi
    
    # Node count and resources
    local node_count
    node_count=$(kubectl get nodes --no-headers 2>/dev/null | wc -l | tr -d ' ')
    info "Total nodes in cluster: ${node_count}"
    
    # Platform nodes (32 CPU, 64GB RAM requirement)
    local platform_ready=0
    local db_ready=0
    
    while IFS= read -r line; do
        local cpu mem
        cpu=$(echo "$line" | awk '{print $2}')
        mem=$(echo "$line" | awk '{print $4}' | sed 's/Ki$//' | awk '{printf "%.0f", $1/1024/1024}')
        
        if [[ $cpu -ge 32 && $mem -ge 64 ]]; then
            ((platform_ready++))
        fi
        if [[ $cpu -ge 16 && $mem -ge 64 ]]; then
            ((db_ready++))
        fi
    done < <(kubectl get nodes -o custom-columns=NAME:.metadata.name,CPU:.status.capacity.cpu,ARCH:.status.nodeInfo.architecture,MEM:.status.capacity.memory --no-headers 2>/dev/null)
    
    if [[ $platform_ready -ge 2 ]]; then
        pass "Platform nodes: ${platform_ready} nodes meet requirements (≥2 nodes with 32 CPU, 64GB)"
    else
        fail "Platform nodes: only ${platform_ready} nodes meet requirements (need ≥2 with 32 CPU, 64GB)"
    fi
    
    if [[ $db_ready -ge 3 ]]; then
        pass "Database nodes: ${db_ready} nodes meet requirements (≥3 nodes with 16 CPU, 64GB)"
    else
        fail "Database nodes: only ${db_ready} nodes meet requirements (need ≥3 with 16 CPU, 64GB)"
    fi
    
    # ═══════════════════════════════════════════════════════════════
    # CRITICAL: StorageClass Deep Analysis
    # ═══════════════════════════════════════════════════════════════
    print_section "StorageClass Analysis (CRITICAL)"
    
    local sc_count=0
    local default_sc=""
    local has_storage_issue=false
    
    # Count StorageClasses
    sc_count=$(kubectl get sc --no-headers 2>/dev/null | wc -l | tr -d ' ')
    
    # Get default StorageClass
    default_sc=$(kubectl get sc -o jsonpath='{.items[?(@.metadata.annotations.storageclass\.kubernetes\.io/is-default-class=="true")].metadata.name}' 2>/dev/null || echo "")
    
    # ─────────────────────────────────────────────────────────────────
    # SCENARIO 1: No StorageClass at all
    # ─────────────────────────────────────────────────────────────────
    if [[ $sc_count -eq 0 ]]; then
        has_storage_issue=true
        fail "CRITICAL: No StorageClass found in cluster!"
        echo ""
        echo -e "  ${RED}┌─────────────────────────────────────────────────────────────────┐${NC}"
        echo -e "  ${RED}│  BLOCKER: Mission Control CANNOT be installed without storage  │${NC}"
        echo -e "  ${RED}└─────────────────────────────────────────────────────────────────┘${NC}"
        echo ""
        echo -e "  ${YELLOW}Root Cause:${NC}"
        echo "    Without a StorageClass, PVCs for kotsadm-rqlite and kotsadm-minio"
        echo "    will remain in 'Pending' state indefinitely, blocking installation."
        echo ""
        echo -e "  ${YELLOW}Impact:${NC}"
        echo "    - StatefulSets will show 0/1 READY"
        echo "    - Pods will stay in Pending state"
        echo "    - Installation will timeout with:"
        echo "      'timeout waiting for statefulset to become ready'"
        echo ""
        print_storage_remediation
        
    # ─────────────────────────────────────────────────────────────────
    # SCENARIO 2: StorageClass exists but none is default
    # ─────────────────────────────────────────────────────────────────
    elif [[ -z "$default_sc" ]]; then
        has_storage_issue=true
        fail "CRITICAL: No DEFAULT StorageClass configured!"
        echo ""
        echo -e "  ${YELLOW}Available StorageClasses (none marked as default):${NC}"
        kubectl get sc --no-headers 2>/dev/null | while read -r line; do
            local sc_name sc_provisioner
            sc_name=$(echo "$line" | awk '{print $1}')
            sc_provisioner=$(echo "$line" | awk '{print $2}')
            echo "      - ${sc_name} (${sc_provisioner})"
        done
        echo ""
        echo -e "  ${YELLOW}Quick Fix - Mark an existing StorageClass as default:${NC}"
        echo ""
        local first_sc
        first_sc=$(kubectl get sc --no-headers 2>/dev/null | head -1 | awk '{print $1}')
        echo -e "  ${GREEN}# Option 1: Using kubectl patch${NC}"
        echo "  kubectl patch storageclass ${first_sc} -p '{\"metadata\": {\"annotations\":{\"storageclass.kubernetes.io/is-default-class\":\"true\"}}}'"
        echo ""
        echo -e "  ${GREEN}# Option 2: Using kubectl annotate${NC}"
        echo "  kubectl annotate storageclass ${first_sc} storageclass.kubernetes.io/is-default-class=\"true\" --overwrite"
        echo ""
        echo -e "  ${GREEN}# Verify:${NC}"
        echo "  kubectl get sc"
        echo ""
        
    # ─────────────────────────────────────────────────────────────────
    # SCENARIO 3: Default StorageClass exists - validate it
    # ─────────────────────────────────────────────────────────────────
    else
        pass "Default StorageClass configured: ${default_sc}"
        
        # Get provisioner details
        local provisioner
        provisioner=$(kubectl get sc "$default_sc" -o jsonpath='{.provisioner}' 2>/dev/null || echo "unknown")
        info "Provisioner: ${provisioner}"
        
        # Check volume binding mode
        local binding_mode
        binding_mode=$(kubectl get sc "$default_sc" -o jsonpath='{.volumeBindingMode}' 2>/dev/null || echo "Immediate")
        info "Volume Binding Mode: ${binding_mode}"
        
        # Check reclaim policy
        local reclaim_policy
        reclaim_policy=$(kubectl get sc "$default_sc" -o jsonpath='{.reclaimPolicy}' 2>/dev/null || echo "Delete")
        info "Reclaim Policy: ${reclaim_policy}"
        
        # Check volume expansion
        local allow_expansion
        allow_expansion=$(kubectl get sc "$default_sc" -o jsonpath='{.allowVolumeExpansion}' 2>/dev/null || echo "false")
        if [[ "$allow_expansion" == "true" ]]; then
            pass "Volume expansion enabled"
        else
            warn "Volume expansion not enabled (recommended for production)"
        fi
    fi
    
    # ─────────────────────────────────────────────────────────────────
    # List all StorageClasses with details
    # ─────────────────────────────────────────────────────────────────
    if [[ $sc_count -gt 0 ]]; then
        echo ""
        info "All StorageClasses in cluster:"
        echo ""
        printf "  ${BLUE}%-25s %-40s %-10s %-12s${NC}\n" "NAME" "PROVISIONER" "RECLAIM" "BINDING"
        echo "  ─────────────────────────────────────────────────────────────────────────────────────"
        kubectl get sc -o custom-columns=NAME:.metadata.name,PROVISIONER:.provisioner,RECLAIMPOLICY:.reclaimPolicy,VOLUMEBINDINGMODE:.volumeBindingMode --no-headers 2>/dev/null | while read -r line; do
            local name prov reclaim bind
            name=$(echo "$line" | awk '{print $1}')
            prov=$(echo "$line" | awk '{print $2}')
            reclaim=$(echo "$line" | awk '{print $3}')
            bind=$(echo "$line" | awk '{print $4}')
            
            # Mark default with asterisk
            if [[ "$name" == "$default_sc" ]]; then
                printf "  ${GREEN}%-25s %-40s %-10s %-12s (default)${NC}\n" "$name" "$prov" "$reclaim" "$bind"
            else
                printf "  %-25s %-40s %-10s %-12s\n" "$name" "$prov" "$reclaim" "$bind"
            fi
        done
        echo ""
    fi
    
    # ─────────────────────────────────────────────────────────────────
    # CSI Drivers Check
    # ─────────────────────────────────────────────────────────────────
    print_section "CSI Drivers"
    
    local csi_count
    csi_count=$(kubectl get csidrivers --no-headers 2>/dev/null | wc -l | tr -d ' ')
    
    if [[ $csi_count -gt 0 ]]; then
        pass "Found ${csi_count} CSI driver(s):"
        kubectl get csidrivers -o custom-columns=NAME:.metadata.name --no-headers 2>/dev/null | while read -r driver; do
            echo "      - ${driver}"
        done
    else
        warn "No CSI drivers detected"
        info "Using in-tree provisioners or manual PV management"
    fi
    
    # ─────────────────────────────────────────────────────────────────
    # Check for existing Mission Control PVCs
    # ─────────────────────────────────────────────────────────────────
    check_mission_control_pvcs
    
    # ─────────────────────────────────────────────────────────────────
    # Storage Capacity Requirements
    # ─────────────────────────────────────────────────────────────────
    print_section "Storage Capacity Requirements"
    echo ""
    echo "  ┌────────────────────┬─────────────────────────────────────────┐"
    echo "  │ Component          │ Storage Required                        │"
    echo "  ├────────────────────┼─────────────────────────────────────────┤"
    echo "  │ Platform instances │ 1 TB (metrics, logs, observability)     │"
    echo "  │ Database instances │ 1.5 TB per node                         │"
    echo "  │ Management nodes   │ 256 GB per node (runtime install only)  │"
    echo "  └────────────────────┴─────────────────────────────────────────┘"
    echo ""
}

# ─────────────────────────────────────────────────────────────────
# Runtime Installation Specific Checks
# ─────────────────────────────────────────────────────────────────
check_runtime_requirements() {
    print_section "Runtime Installation Requirements"
    
    # Architecture check
    local arch
    arch=$(uname -m)
    if [[ "$arch" == "x86_64" || "$arch" == "amd64" ]]; then
        pass "Architecture is AMD64/x86_64 (required for runtime install)"
    else
        fail "Architecture ${arch} not supported (requires AMD64/x86_64)"
    fi
    
    # OS check
    if [[ -f /etc/os-release ]]; then
        local os_name os_version
        os_name=$(grep "^ID=" /etc/os-release | cut -d= -f2 | tr -d '"')
        os_version=$(grep "^VERSION_ID=" /etc/os-release | cut -d= -f2 | tr -d '"')
        info "Operating System: ${os_name} ${os_version}"
        
        case "$os_name" in
            ubuntu|debian|rhel|centos|rocky|almalinux)
                pass "OS ${os_name} is supported for runtime installation"
                ;;
            *)
                warn "OS ${os_name} may not be officially supported - check Replicated docs"
                ;;
        esac
    fi
    
    # Disk space for management nodes (256 GB)
    local disk_gb
    disk_gb=$(df -BG / 2>/dev/null | tail -1 | awk '{print $4}' | tr -d 'G')
    info "Available disk space: ${disk_gb} GB"
    
    if [[ $disk_gb -ge 256 ]]; then
        pass "Disk space meets management node requirements (≥256 GB)"
    else
        warn "Disk space may be insufficient for management node (found: ${disk_gb} GB, need: ≥256 GB)"
    fi
    
    # Check for conflicting services
    for svc in docker containerd kubelet; do
        if systemctl is-active --quiet "$svc" 2>/dev/null; then
            warn "Service ${svc} is running - may conflict with embedded Kubernetes"
        fi
    done
}

# ─────────────────────────────────────────────────────────────────
# Network Checks
# ─────────────────────────────────────────────────────────────────
check_networking() {
    print_section "Network Configuration"
    
    # Check if running in Kubernetes context
    if command -v kubectl &> /dev/null && kubectl cluster-info &> /dev/null; then
        # Pod CIDR
        local pod_cidr
        pod_cidr=$(kubectl cluster-info dump 2>/dev/null | grep -m1 "cluster-cidr" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/[0-9]+' || echo "unknown")
        info "Pod CIDR: ${pod_cidr:-not detected}"
        
        # Service CIDR
        local svc_cidr
        svc_cidr=$(kubectl cluster-info dump 2>/dev/null | grep -m1 "service-cluster-ip-range" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/[0-9]+' || echo "unknown")
        info "Service CIDR: ${svc_cidr:-not detected}"
    fi
    
    # Port 30880 (Mission Control UI)
    info "Mission Control UI will be accessible on port 30880"
    
    # Port 6443 (Kubernetes API - runtime only)
    if [[ "$INSTALL_TYPE" == "runtime" ]]; then
        info "Kubernetes API will use port 6443 (requires load balancer)"
    fi
    
    # Check common port availability
    for port in 30880 6443; do
        if command -v ss &> /dev/null; then
            if ss -tuln | grep -q ":${port} "; then
                warn "Port ${port} is already in use"
            else
                pass "Port ${port} is available"
            fi
        elif command -v netstat &> /dev/null; then
            if netstat -tuln | grep -q ":${port} "; then
                warn "Port ${port} is already in use"
            else
                pass "Port ${port} is available"
            fi
        fi
    done
    
    info "Ensure TCP/UDP ports 1024-65535 are open between all hosts in the region"
}

# ─────────────────────────────────────────────────────────────────
# Storage Checks
# ─────────────────────────────────────────────────────────────────
check_storage() {
    print_section "Object Storage Requirements"
    
    info "Mission Control requires object storage for backups and observability data"
    info "Supported options:"
    echo "      - AWS S3 or S3-compatible (MinIO, OpenStack Swift)"
    echo "      - Google Cloud Storage (GCS)"
    echo "      - Azure Blob Storage"
    
    # Check for cloud CLI tools
    local storage_tool_found=false
    
    if check_command aws "AWS CLI"; then
        storage_tool_found=true
        if aws sts get-caller-identity &> /dev/null; then
            pass "AWS credentials configured"
        else
            warn "AWS CLI installed but credentials not configured"
        fi
    fi
    
    if check_command gcloud "Google Cloud SDK"; then
        storage_tool_found=true
        if gcloud auth list --filter=status:ACTIVE --format="value(account)" 2>/dev/null | grep -q "@"; then
            pass "GCloud credentials configured"
        else
            warn "gcloud installed but not authenticated"
        fi
    fi
    
    if check_command az "Azure CLI"; then
        storage_tool_found=true
        if az account show &> /dev/null; then
            pass "Azure credentials configured"
        else
            warn "Azure CLI installed but not authenticated"
        fi
    fi
    
    if [[ "$storage_tool_found" == "false" ]]; then
        warn "No cloud storage CLI tools detected (aws, gcloud, or az)"
    fi
}

# ─────────────────────────────────────────────────────────────────
# Tool Dependencies
# ─────────────────────────────────────────────────────────────────
check_tools() {
    print_section "Required Tools"
    
    check_command kubectl "kubectl"
    check_command helm "Helm"
    check_command curl "curl"
    check_command jq "jq"
    
    # Optional but recommended
    print_section "Recommended Tools"
    check_command yq "yq" || true
    check_command openssl "OpenSSL" || true
}

# ─────────────────────────────────────────────────────────────────
# Rancher-specific checks
# ─────────────────────────────────────────────────────────────────
check_rancher() {
    print_section "Rancher Configuration (if applicable)"
    
    if command -v kubectl &> /dev/null && kubectl cluster-info &> /dev/null; then
        # Check if this is a Rancher-managed cluster
        if kubectl get ns cattle-system &> /dev/null; then
            warn "Rancher-managed cluster detected"
            info "Ensure nginx max_body_size is set to ≥1.5MB for CRD support"
            info "See: https://ranchermanager.docs.rancher.com/how-to-guides/advanced-user-guides/tune-etcd-for-large-installs"
        else
            info "Not a Rancher-managed cluster (cattle-system namespace not found)"
        fi
    fi
}

# ─────────────────────────────────────────────────────────────────
# Summary
# ─────────────────────────────────────────────────────────────────
print_summary() {
    echo -e "\n${BLUE}═══════════════════════════════════════════════════════════════${NC}"
    echo -e "${BLUE}  Summary${NC}"
    echo -e "${BLUE}═══════════════════════════════════════════════════════════════${NC}"
    echo -e "  ${GREEN}Passed:${NC}   ${PASS}"
    echo -e "  ${YELLOW}Warnings:${NC} ${WARN}"
    echo -e "  ${RED}Failed:${NC}   ${FAIL}"
    echo ""
    
    if [[ $FAIL -eq 0 ]]; then
        echo -e "  ${GREEN}✓ Environment appears ready for Mission Control installation${NC}"
    else
        echo -e "  ${RED}✗ Please address the failed checks before proceeding${NC}"
    fi
    
    echo -e "\n${BLUE}Reference:${NC}"
    echo "  https://docs.datastax.com/en/mission-control/install/installation-requirements.html"
    echo ""
}

# ─────────────────────────────────────────────────────────────────
# Main
# ─────────────────────────────────────────────────────────────────
main() {
    print_header
    
    check_tools
    check_local_resources
    
    if [[ "$INSTALL_TYPE" == "runtime" ]]; then
        check_runtime_requirements
    fi
    
    check_kubernetes
    check_networking
    check_storage
    check_rancher
    
    print_summary
    
    # Return number of failures as exit code
    if [[ $FAIL -gt 0 ]]; then
        exit 1
    else
        exit 0
    fi
}

# Show usage
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    echo "Usage: $0 [kubernetes|runtime]"
    echo ""
    echo "  kubernetes  - Check requirements for Kubernetes-based installation (default)"
    echo "  runtime     - Check requirements for Runtime installation with embedded K8s"
    exit 0
fi

# Ensure output is not buffered
exec 1>&1 2>&2

main "$@"