#!/bin/bash
# Start a workflow on a branch that a commit was just pushed to, and make sure the run has it.
#
#   scripts/dispatch-run.sh [options] WORKFLOW REF SHA [gh workflow run args, e.g. -f sets=plugins]
#
# A workflow_dispatch right after a push can run on the branch's previous commit: GitHub resolves
# REF from a replica that hasn't seen the push yet (drivenbymoss-release run 49583870376: pushed
# fd9e92a at 16:02:38, dispatched 16:02:41, sets.yml ran on f39a2ac and republished the old
# version). So:
# 1. wait (up to WAIT seconds, default 120) until the API shows REF containing SHA
# 2. dispatch WORKFLOW on REF
# 3. find the new run: a workflow_dispatch run on REF created since the dispatch, not one rejected
#    before; with --marker INPUT the dispatch passes -f INPUT=<unique marker> (an input the workflow
#    shows in its run-name, e.g. sets.yml's reason) and the run's title has to contain it, with
#    --title TITLE the title has to be TITLE (the caller's inputs make it unique); else the oldest
# 4. the run's commit has to contain SHA (the same commit or a later one); if not, the run is
#    cancelled and the dispatch repeated (3 tries in all)
# 5. the run's URL (stderr, and "LABEL: URL" into $GITHUB_STEP_SUMMARY), then watched with
#    --exit-status; with --no-watch the run's id on stdout instead
#
# Options: --marker INPUT, --title TITLE, --label LABEL (default "WORKFLOW run"), --no-watch,
# --dry-run (no dispatch, no cancel, no watch: 1 and 4 against the real API, read-only; the run of
# step 3 is the one given by --run ID, else the dispatch is only shown). Needs GITHUB_REPOSITORY
# and gh's token (GH_TOKEN; the dispatch and the cancel need actions: write).
set -euo pipefail

marker_input='' title='' label='' watch=1 dry=0 dry_run_id=''
while [ $# -gt 0 ]; do
	case $1 in
	--marker) marker_input=$2; shift 2 ;;
	--title) title=$2; shift 2 ;;
	--label) label=$2; shift 2 ;;
	--no-watch) watch=0; shift ;;
	--dry-run) dry=1; shift ;;
	--run) dry_run_id=$2; shift 2 ;;
	--) shift; break ;;
	-*) echo "dispatch-run.sh: unknown option $1" >&2; exit 2 ;;
	*) break ;;
	esac
done
[ $# -ge 3 ] || { sed -n '4p' "$0" >&2; exit 2; }
workflow=$1 ref=$2 sha=$3
shift 3
repo=${GITHUB_REPOSITORY:?dispatch-run.sh: GITHUB_REPOSITORY not set}
label=${label:-$workflow run}
wait_max=${WAIT:-120}
[[ $sha =~ ^[0-9a-f]{40}$ ]] || { echo "dispatch-run.sh: not a commit SHA: $sha" >&2; exit 2; }

log() { echo "$*" >&2; }

# contains COMMIT: COMMIT is SHA or has it in its history
contains() {
	local s
	[ "$1" = "$sha" ] && return 0
	s=$(gh api "repos/$repo/compare/$sha...$1" --jq .status 2>/dev/null) || return 1
	[ "$s" = identical ] || [ "$s" = ahead ]
}

# REF's commit now (a branch; names with slashes work in git/ref/heads)
ref_head() {
	gh api "repos/$repo/git/ref/heads/$ref" --jq .object.sha 2>/dev/null || true
}

# 1. REF has SHA
deadline=$((SECONDS + wait_max))
while :; do
	head=$(ref_head)
	if [ -n "$head" ] && contains "$head"; then
		log "$ref is at ${head:0:12}, which contains ${sha:0:12}"
		break
	fi
	if [ $SECONDS -ge $deadline ]; then
		log "::error::$ref (${head:-missing}) doesn't contain ${sha:0:12} after ${wait_max}s"
		exit 1
	fi
	log "$ref (${head:-missing}) doesn't contain ${sha:0:12} yet: waiting"
	sleep 5
done

rejected='[]'
id=''
for try in 1 2 3; do
	# 2. dispatch
	args=("$@")
	marker=''
	if [ -n "$marker_input" ]; then
		marker="${GITHUB_WORKFLOW:-local} ${GITHUB_RUN_ID:-$$}.${GITHUB_RUN_ATTEMPT:-1}-$try"
		args+=(-f "$marker_input=$marker")
	fi
	start=$(date -u +%Y-%m-%dT%H:%M:%SZ)
	if [ $dry = 1 ]; then
		log "dry run: would run: gh workflow run $workflow -R $repo --ref $ref ${args[*]}"
		[ -n "$dry_run_id" ] || exit 0
	else
		# (newer gh prints the run's URL on stdout: stdout is only the id, --no-watch)
		gh workflow run "$workflow" -R "$repo" --ref "$ref" "${args[@]}" >&2
	fi

	# 3. the new run (runs are listed newest first: [-1] is the oldest match)
	if [ -n "$marker" ]; then
		match="(.displayTitle | contains(\"$marker\"))"
	elif [ -n "$title" ]; then
		match="(.displayTitle == \"${title//\"/\\\"}\")"
	else
		match=true
	fi
	id=''
	if [ $dry = 1 ]; then
		id=$dry_run_id
	else
		for _ in $(seq 1 30); do
			sleep 10
			id=$(gh run list -R "$repo" --workflow "$workflow" --event workflow_dispatch --branch "$ref" \
				--limit 30 --json databaseId,createdAt,displayTitle \
				--jq "[.[] | select(.createdAt >= \"$start\" and $match and (.databaseId | IN(${rejected}[]) | not))][-1].databaseId // empty")
			[ -n "$id" ] && break
		done
		[ -n "$id" ] || { log "::error::the $workflow run didn't appear"; exit 1; }
	fi

	# 4. on a commit with SHA
	run_sha=$(gh run view "$id" -R "$repo" --json headSha --jq .headSha)
	if contains "$run_sha"; then
		log "run $id is on ${run_sha:0:12}, which contains ${sha:0:12}"
		break
	fi
	log "::warning::run $id is on ${run_sha:0:12}, which doesn't contain ${sha:0:12} (try $try)"
	if [ $dry = 1 ]; then
		exit 1
	fi
	gh run cancel "$id" -R "$repo" >&2 || true
	rejected=$(jq -c --argjson id "$id" '. + [$id]' <<<"$rejected")
	id=''
	sleep 10
done
[ -n "$id" ] || { log "::error::no $workflow run on a commit with ${sha:0:12} after 3 tries"; exit 1; }

# 5. report, watch
url="${GITHUB_SERVER_URL:-https://github.com}/$repo/actions/runs/$id"
log "$label: $url"
[ -z "${GITHUB_STEP_SUMMARY:-}" ] || echo "$label: $url" >> "$GITHUB_STEP_SUMMARY"
[ $dry = 0 ] || exit 0
if [ $watch = 0 ]; then
	echo "$id"
else
	gh run watch "$id" -R "$repo" --interval 60 --exit-status > /dev/null
fi
