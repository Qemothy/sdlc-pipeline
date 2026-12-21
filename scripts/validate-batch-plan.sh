#!/usr/bin/env bash
# Deterministic guards for a batch-dependency-resolver-produced batch graph.
#
# Usage: validate-batch-plan.sh <plan.json>
# Exit: 0 valid, 1 refused, 2 tooling error.
#
# Plan shape:
#   {"batch":["12","14"],
#    "nodes":[{"id":"12","title":"...","action":"run","reason":""}],
#    "edges":[{"from":"12","to":"14"}],
#    "order":["12","14"],
#    "rationale":"..."}
set -euo pipefail

plan="${1:-}"
[ -n "$plan" ] || { echo "validate-plan: usage: validate-batch-plan.sh <plan.json>" >&2; exit 2; }
[ -f "$plan" ] || { echo "validate-plan: missing $plan" >&2; exit 2; }
if ! command -v jq >/dev/null 2>&1; then
  echo "validate-plan: jq is required" >&2
  exit 2
fi
if ! jq empty "$plan" 2>/dev/null; then
  echo "validate-plan: $plan is not valid JSON" >&2
  exit 2
fi

fail=0
refuse() {
  echo "REFUSE: $*" >&2
  fail=1
}

jq -e '
  (.batch | type == "array") and
  (.nodes | type == "array") and
  (.edges | type == "array") and
  (.order | type == "array")
' "$plan" >/dev/null 2>&1 || {
  echo "REFUSE: plan must contain array fields batch, nodes, edges, order" >&2
  exit 1
}

# Ids are normalized to strings so numeric and key-shaped trackers both work.
normalize='def sid: tostring;'

# Duplicate ids in batch.
dups="$(jq -r "$normalize"' [.batch[] | sid] | group_by(.)[] | select(length > 1) | .[0]' "$plan")"
[ -z "$dups" ] || refuse "duplicate ticket(s) in batch: $(echo "$dups" | tr '\n' ' ')"

# Node ids unique and match batch.
node_dups="$(jq -r "$normalize"' [.nodes[].id | sid] | group_by(.)[] | select(length > 1) | .[0]' "$plan")"
[ -z "$node_dups" ] || refuse "duplicate node id(s): $(echo "$node_dups" | tr '\n' ' ')"

missing_nodes="$(jq -r "$normalize"' (.batch | map(sid)) - (.nodes | map(.id | sid)) | .[]' "$plan")"
[ -z "$missing_nodes" ] || refuse "batch ticket(s) without a node: $(echo "$missing_nodes" | tr '\n' ' ')"

extra_nodes="$(jq -r "$normalize"' (.nodes | map(.id | sid)) - (.batch | map(sid)) | .[]' "$plan")"
[ -z "$extra_nodes" ] || refuse "node(s) outside the named batch: $(echo "$extra_nodes" | tr '\n' ' ')"

# Order contains every node exactly once.
order_dups="$(jq -r "$normalize"' [.order[] | sid] | group_by(.)[] | select(length > 1) | .[0]' "$plan")"
[ -z "$order_dups" ] || refuse "duplicate ticket(s) in order: $(echo "$order_dups" | tr '\n' ' ')"

missing_order="$(jq -r "$normalize"' (.batch | map(sid)) - (.order | map(sid)) | .[]' "$plan")"
[ -z "$missing_order" ] || refuse "node(s) missing from order: $(echo "$missing_order" | tr '\n' ' ')"

extra_order="$(jq -r "$normalize"' (.order | map(sid)) - (.batch | map(sid)) | .[]' "$plan")"
[ -z "$extra_order" ] || refuse "order names ticket(s) outside the batch: $(echo "$extra_order" | tr '\n' ' ')"

# Edge endpoints must exist; no self edges; no duplicate edges; no joins.
unknown_edges="$(jq -r "$normalize"'
  (.batch | map(sid)) as $ids
  | .edges[]
  | ((.from | sid) as $f | (.to | sid) as $t
      | select(($ids | index($f) | not) or ($ids | index($t) | not))
      | "\($f)->\($t)")
' "$plan")"
[ -z "$unknown_edges" ] || refuse "edge(s) name tickets outside the batch: $(echo "$unknown_edges" | tr '\n' ' ')"

self_edges="$(jq -r "$normalize"'
  .edges[] | select((.from | sid) == (.to | sid)) | "\(.from | sid)->\(.to | sid)"
' "$plan")"
[ -z "$self_edges" ] || refuse "self edge(s): $(echo "$self_edges" | tr '\n' ' ')"

join_nodes="$(jq -r "$normalize"'
  .edges | group_by(.to | sid)[] | select(length > 1) | "\(.[0].to | sid)"
  | "join at \(.)"
' "$plan")"
[ -z "$join_nodes" ] || refuse "join(s) with more than one parent: $(echo "$join_nodes" | tr '\n' ' ')"

# The declared order must topologically respect every edge. An order covering
# all nodes that satisfies every edge also proves there is no cycle.
bad_order="$(jq -r "$normalize"'
  (.order | map(sid)) as $order
  | .edges[]
  | .from as $from
  | .to as $to
  | select(($order | index($from | sid)) >= ($order | index($to | sid)))
  | "\($from | sid) must come before \($to | sid)"
' "$plan")"
[ -z "$bad_order" ] || refuse "order violates edge(s) or hides a cycle: $(echo "$bad_order" | tr '\n' ' ')"

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "validate-plan: ok ($(jq '.nodes | length' "$plan") nodes, $(jq '.edges | length' "$plan") edges)"
