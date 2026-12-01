# Runbook: Bumping pangolin-data / Nextclade in Prod

Last run: 2026-12-01 (issue #32: pangolin-data v1.41, Nextclade 3.29.1, image `sha-729a64a`).
Previous run: 2026-08-26 (issue #31: pangolin-data v1.40, Nextclade 3.23.0).

This is the procedure we actually followed. It supersedes the stale
`PANGOLIN_IMAGE_UPDATE.md` (untracked, written for `trunk` and an older image).

## Where things live

| Thing | Value |
|---|---|
| Work branch | `tghi-docker-lineage-update-YYYY-MM`, branched from the previous `tghi-docker-lineage-update-*` branch (NOT `tghi-dev`, which lacks the usher/TBB/Bookworm fixes) |
| Registry (ECR, both envs) | account `654654542669`, profile `654654542669_AdministratorAccess` |
| Prod SSM, Step Functions, EventBridge, ECS | account `010928203514`, profile `010928203514_AdministratorAccess`, region `us-west-2` |
| pangolin-data pin | `Dockerfile.pangolin` (`pangolin-data.git@vX.Y`) plus the build-time lineage assertion |
| Nextclade pin | `Dockerfile.lineage_qc` and `.github/workflows/nextclade-upgrade-check.yml` (two places) |
| Terraform pin | `.happy/terraform/envs/prod/main.tf` -> `image_tags` |

The AWS CLI on this machine is v1 (miniconda). It has no `aws sso login`. Get
credentials from the SSO access portal (option 2) and paste them under the two
profile names above in `~/.aws/credentials`. They expire after a few hours.

## Steps

1. **Branch** from `origin/tghi-docker-lineage-update-<previous>`. Use a worktree:
   `git worktree add -b <new> .worktrees/<name> origin/<previous>`.
2. **Bump pangolin-data** in `Dockerfile.pangolin`. Update the usher comment, and
   update the assertion so it requires lineages added in the new release. Check
   the tag exists and the lineages are designated in
   `pangolin_data/data/lineages.hash.csv` and `alias_key.json`.
3. **Bump Nextclade** in `Dockerfile.lineage_qc` and both version strings in the
   upgrade-check workflow. Confirm the release has
   `nextclade-x86_64-unknown-linux-gnu`.
4. **Commit and push.** Pre-commit: `isort`, `black` and `autoflake` fail to install
   on Python 3.14 locally. For Dockerfile-only changes use
   `SKIP=isort,black,autoflake git commit ...`. gitleaks still runs.
5. **CI.** Pushing a `tghi-docker-*` branch automatically runs:
   - *Nextclade Upgrade Check*: must pass (checks CSV columns and `pathogen.json`).
   - *Build and Push Docker to ECR*: pushes `sha-<7chars>` for all images. Only
     pangolin and lineage-qc need to succeed. gisaid, backend and nextstrain
     failed at `apt-get` on 2026-12-01 and are not needed.
6. **Verify the images** exist:
   `aws ecr describe-images --registry-id 654654542669 --repository-name genepi-pangolin --image-ids imageTag=sha-XXXXXXX --region us-west-2 --profile 654654542669_AdministratorAccess`
   (same for `genepi-lineage-qc`).
7. **Back up** (account 010928203514) into `ssm-backups/*-pre-<tag>-<date>.json`:
   SSM `pangolin-sfn`, `pangolin-ondemand-sfn`, `lineage-qc-autorun-sfn`,
   `lineage-qc-ondemand-sfn` (under `/genepi/geprod/geprodstack/`, with
   `--with-decryption`) and `aws events list-targets-by-rule` for rules
   `genepi-geprod-geprodstack-{pangolin-1y-sfn,pangolin-sfn,lineage-qc-autorun-sfn}`.
8. **Apply to prod.** Change only `.Input.Run.docker_image_id` (use `jq`, and diff
   the rest before writing):
   - SSM `pangolin-ondemand-sfn`, `lineage-qc-ondemand-sfn`, `lineage-qc-autorun-sfn`.
   - EventBridge targets, which carry their own `docker_image_id`, so SSM alone does
     not update scheduled runs: rule `...-pangolin-1y-sfn` (the live weekly
     Thursday 23:00 UTC run, `max_collection_age_days: 365`) and rule
     `...-lineage-qc-autorun-sfn` (Saturday 09:00 UTC). Rewrite the target with
     `aws events put-targets`, preserving every other field.
   - `pangolin-sfn` is DISABLED. Leave it.
9. **Restart the backend**, which caches SSM at startup:
   `aws ecs update-service --cluster happy-geprod --service geprodstack-backend --force-new-deployment`
   and wait until the PRIMARY deployment's `rolloutState` is `COMPLETED`.
10. **Pin with Terraform**: PR to `tghi-dev` setting
    `image_tags = { pangolin = "<tag>", "lineage-qc" = "<tag>" }` in
    `envs/prod/main.tf`. Otherwise the next apply reverts SSM.
11. **Test**: submit an on-demand sample. Check the lineage output and that
    Nextclade QC completes.

## Gotchas

- Prod SSM and EventBridge are in a different AWS account from the ECR registry.
  `ParameterNotFound` from the `654654542669` profile means wrong account.
- Before 2026-12-01 the scheduled pangolin run (`sha-36d37fc`) and the lineage-qc
  cron (`sha-e0efd43`) had drifted from the SSM images. Always check all five
  places, not just SSM.
- `push-tests.yml` triggers on `trunk` pushes and on PRs, not on `tghi-dev` pushes.
  Merging to `tghi-dev` does not build or deploy.
- Rollback: restore the matching `ssm-backups/*-pre-*.json` values the same way
  (`put-parameter --overwrite`, `put-targets`), then redeploy the backend.
