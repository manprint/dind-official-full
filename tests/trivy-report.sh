#!/usr/bin/env bash
# Exercise the release gate without a registry, Docker, or a Trivy database.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GITHUB_STEP_SUMMARY="$tmp/summary"
image='example/image@sha256:1234'
report="$tmp/report.json"

cat > "$report" <<'JSON'
{"SchemaVersion":2,"ArtifactType":"container_image","ArtifactName":"example/image@sha256:1234"}
JSON
sh scripts/check-trivy-report.sh "$report" "$image" >/dev/null

cat > "$report" <<'JSON'
{"SchemaVersion":2,"ArtifactType":"container_image","ArtifactName":"example/image@sha256:1234","Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-1","Severity":"HIGH"},{"VulnerabilityID":"CVE-1","Severity":"HIGH"}]}]}
JSON
sh scripts/check-trivy-report.sh "$report" "$image" > "$tmp/out"
grep -q '1 HIGH, 0 CRITICAL' "$tmp/out"
grep -q '\*\*1 HIGH\*\*, \*\*0 CRITICAL\*\*' "$GITHUB_STEP_SUMMARY"

jq '.Results[0].Vulnerabilities += [{"VulnerabilityID":"CVE-2","Severity":"CRITICAL"}]' "$report" > "$tmp/critical.json"
if sh scripts/check-trivy-report.sh "$tmp/critical.json" "$image" > "$tmp/out" 2>&1; then
	echo 'CRITICAL finding did not block the release' >&2
	exit 1
fi
grep -q '1 HIGH, 1 CRITICAL' "$tmp/out"

if sh scripts/check-trivy-report.sh "$report" 'wrong-image' >/dev/null 2>&1; then
	echo 'wrong image was accepted' >&2
	exit 1
fi
printf '{invalid json\n' > "$tmp/bad.json"
if sh scripts/check-trivy-report.sh "$tmp/bad.json" "$image" >/dev/null 2>&1; then
	echo 'invalid JSON was accepted' >&2
	exit 1
fi
jq '.Results[0].Vulnerabilities = "bad"' "$report" > "$tmp/bad.json"
if sh scripts/check-trivy-report.sh "$tmp/bad.json" "$image" >/dev/null 2>&1; then
	echo 'invalid vulnerability list was accepted' >&2
	exit 1
fi
jq '.Results[0].Vulnerabilities = false' "$report" > "$tmp/bad.json"
if sh scripts/check-trivy-report.sh "$tmp/bad.json" "$image" >/dev/null 2>&1; then
	echo 'false vulnerability list was accepted' >&2
	exit 1
fi
jq '.Results = false' "$report" > "$tmp/bad.json"
if sh scripts/check-trivy-report.sh "$tmp/bad.json" "$image" >/dev/null 2>&1; then
	echo 'false result list was accepted' >&2
	exit 1
fi
jq '.Results[0].Vulnerabilities[0].Severity = "UNKNOWN"' "$report" > "$tmp/bad.json"
if sh scripts/check-trivy-report.sh "$tmp/bad.json" "$image" >/dev/null 2>&1; then
	echo 'unexpected severity was accepted' >&2
	exit 1
fi
printf 'Trivy report gate: all checks passed\n'
