#!/bin/sh
# Validate the report for the expected image before applying the release policy.
set -eu

if [ "$#" -ne 2 ]; then
	echo "usage: $0 REPORT IMAGE" >&2
	exit 2
fi
report=$1
image=$2

# Trivy omits Results on a clean image. Reject malformed or wrong-image reports
# rather than accidentally treating them as clean.
if ! jq -e --arg image "$image" '
	.SchemaVersion == 2 and .ArtifactType == "container_image" and
	.ArtifactName == $image and (.Results == null or (.Results | type == "array")) and
	all(.Results[]?;
		type == "object" and
		(.Vulnerabilities == null or (.Vulnerabilities | type == "array")) and
		all(.Vulnerabilities[]?;
			type == "object" and
			(.VulnerabilityID | type == "string" and length > 0) and
			(.Severity == "HIGH" or .Severity == "CRITICAL")
		)
	)
' "$report" >/dev/null; then
	echo "ERROR: invalid Trivy report or unexpected image: $report" >&2
	exit 2
fi

count() {
	jq -r --arg severity "$1" '
		[.Results[]?.Vulnerabilities[]? | select(.Severity == $severity) | .VulnerabilityID]
		| unique | length
	' "$report"
}
high=$(count HIGH)
critical=$(count CRITICAL)
printf 'Trivy: %s HIGH, %s CRITICAL distinct IDs for %s\n' "$high" "$critical" "$image"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
	printf '### Trivy\n\nImage: %s. **%s HIGH**, **%s CRITICAL** distinct IDs. See the JSON artifact for details.\n' \
		"$image" "$high" "$critical" >> "$GITHUB_STEP_SUMMARY"
fi
if [ "$critical" -ne 0 ]; then
	echo 'ERROR: CRITICAL findings block the release; review the Trivy report.' >&2
	exit 1
fi
