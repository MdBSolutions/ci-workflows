#!/bin/bash
# Smoke tests for K8s testing namespace
# Universal tests for any service pod with /health and /ready endpoints
#
# Usage: smoke-tests.sh <namespace> <pod-name> <service-name> [context]
# Example: smoke-tests.sh testing backend-xyz456 gekochtonline-backend live-cluster

set -e

NAMESPACE="${1:?Namespace required}"
POD_NAME="${2:?Pod name required}"
SERVICE_NAME="${3:?Service name required}"
CONTEXT="${4:-live-cluster}"

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

TESTS_PASSED=0
TESTS_FAILED=0

# Helper functions
log_test() {
  echo -e "${YELLOW}[TEST]${NC} $1"
}

log_pass() {
  echo -e "${GREEN}[PASS]${NC} $1"
  ((TESTS_PASSED++))
}

log_fail() {
  echo -e "${RED}[FAIL]${NC} $1"
  ((TESTS_FAILED++))
}

# Test 1: Liveness probe (/health endpoint)
log_test "Checking /health endpoint..."
if kubectl exec "$POD_NAME" -n "$NAMESPACE" --context "$CONTEXT" -- \
   curl -s -f http://localhost:80/health > /dev/null 2>&1; then
  log_pass "/health endpoint returned 200"
else
  log_fail "/health endpoint failed or returned non-200"
fi

# Test 2: Readiness probe (/ready endpoint)
log_test "Checking /ready endpoint..."
if kubectl exec "$POD_NAME" -n "$NAMESPACE" --context "$CONTEXT" -- \
   curl -s -f http://localhost:80/ready > /dev/null 2>&1; then
  log_pass "/ready endpoint returned 200"
else
  log_fail "/ready endpoint failed or returned non-200"
fi

# Test 3: No ERROR logs in first 100 lines
log_test "Checking for ERROR logs..."
POD_LOGS=$(kubectl logs "$POD_NAME" -n "$NAMESPACE" --context "$CONTEXT" --tail=100)
if echo "$POD_LOGS" | grep -i ERROR > /dev/null; then
  log_fail "Found ERROR logs in pod output"
  echo "$POD_LOGS" | grep -i ERROR | head -5
else
  log_pass "No ERROR logs found in last 100 lines"
fi

# Test 4: DNS resolution (can reach database1)
log_test "Checking DNS resolution..."
if kubectl exec "$POD_NAME" -n "$NAMESPACE" --context "$CONTEXT" -- \
   nslookup database1.service.consul > /dev/null 2>&1; then
  log_pass "DNS resolution for database1 successful"
else
  log_fail "DNS resolution for database1 failed"
fi

# Test 5: Startup time (should be < 30 seconds)
log_test "Checking pod startup time..."
START_TIME=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" --context "$CONTEXT" \
  -o jsonpath='{.metadata.creationTimestamp}')
READY_TIME=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" --context "$CONTEXT" \
  -o jsonpath='{.status.conditions[?(@.type=="Ready")].lastTransitionTime}')

if [ ! -z "$START_TIME" ] && [ ! -z "$READY_TIME" ]; then
  START_EPOCH=$(date -d "$START_TIME" +%s)
  READY_EPOCH=$(date -d "$READY_TIME" +%s)
  STARTUP_TIME=$((READY_EPOCH - START_EPOCH))

  if [ "$STARTUP_TIME" -lt 30 ]; then
    log_pass "Pod started in ${STARTUP_TIME}s (< 30s)"
  else
    log_fail "Pod startup took ${STARTUP_TIME}s (>= 30s)"
  fi
else
  log_fail "Could not determine startup time"
fi

# Summary
echo ""
echo "================================"
echo "Smoke Tests Summary"
echo "================================"
echo -e "${GREEN}Passed: $TESTS_PASSED${NC}"
echo -e "${RED}Failed: $TESTS_FAILED${NC}"
echo ""

if [ $TESTS_FAILED -eq 0 ]; then
  echo -e "${GREEN}All smoke tests passed!${NC}"
  exit 0
else
  echo -e "${RED}Some tests failed!${NC}"
  exit 1
fi
