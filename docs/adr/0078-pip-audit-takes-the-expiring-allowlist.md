---
number: 0078
title: pip-audit takes the same expiring allowlist as the other dependency scans
status: accepted
date: 2026-12-22
amends: ADR-0047 (point 5, which named only pnpm audit and trivy), ADR-0030 (point 3)
---

# ADR-0078: pip-audit takes the same expiring allowlist as the other dependency scans

## Context

`pip-audit` blocks every merge on any known vulnerability in the production Python
dependencies. On 2026-12-22 it went red on CVE-2026-137940 in pillow 13.0.0, the latest
release, with no fixed version published. The defect is in `ImageMath`, reached with a
crafted TIFF. The backend never uses `ImageMath`, and uploads open only JPEG, PNG and WebP,
so the finding is not reachable in what ships. With no version to upgrade to, nothing in
any repository could merge.

ADR-0047 point 5 already allows an annotated, expiring exception for exactly this case, but
only for `pnpm audit` and `trivy`.

## Decision

`pip-audit` runs through `.github/scripts/pip-audit.sh`, which reads
`.github/security/pip-audit-allowlist.txt` under the rules of ADR-0047 point 5: not reachable
in what ships, a written reason, a review-by date at most 90 days ahead, and a failed job
once that date passes. The first entry is CVE-2026-137940, reviewed by 2027-01-21. The owner
approved the exception and its 30 days on 2026-12-22.

`pip-audit` still blocks at once on every advisory that is not listed.

## Consequences

- Merges resume, and one named advisory is not enforced until 2027-01-21.
- If the backend starts to use `ImageMath` or to open TIFF files before then, the reason is
  void and the entry must go. No code checks that; the reason in the file says it.
- An expired entry blocks merges even if the advisory is gone, so the line is deleted when a
  fixed pillow is pinned.

## Alternatives considered

- **Wait for a pillow release.** Rejected: no date is known, and it blocks unrelated work.
- **Ignore unfixed advisories in general**, as `trivy` does. Rejected: a reachable and
  unfixed vulnerability is worth stopping for.
- **`--ignore-vuln` in the workflow.** Rejected: it has no expiry and no reason.
