# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/),
and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Planned for v1.1
- Stop overlapping deploys from **different** caller repositories to the same site. GitHub concurrency groups
  work only inside one repository, so today two repositories can deploy to the same folder at the same time.

## [1.0.0] - not released yet

### Added
- Reusable workflow `.github/workflows/wp-deploy.yml` (`on: workflow_call`) for theme and/or plugin deploys
  over SSH + rsync.
- Optional Composer and npm build steps.
- Backup on the server before each deploy, and automatic restore when the deploy fails. Old backups are removed
  (`backup_keep`).
- Optional `wp cache flush` (WP-CLI), `chown` (`file_owner`) and file mode fix.
- Required `SSH_KNOWN_HOSTS` secret. The server host key is always checked.
- Lint CI: actionlint with shellcheck on every pull request.
- `tests/run.sh` (run in CI): runs the real "Validate inputs" and "Deploy" scripts against bad and good paths
  and a local fake server. It checks that files next to the target folder (such as `mu-plugins/loader.php`)
  survive `rsync --delete`, and that execute bits are kept.
- `plugin_path` accepts `wp-content/mu-plugins/<name>`.
- `examples/caller.yml` and `examples/docker/docker-compose.yml`.

### Changed
- One `environment` input picks both the deploy target and the GitHub environment rules.
- Actions pinned to full commit SHAs, on Node 24 versions. The runner is `ubuntu-24.04`.
- Concurrency is per site (`ssh_host` + `ssh_port` + `remote_path`), not per environment, with
  `cancel-in-progress: false`.
- `fix_permissions` runs `chmod -R u=rwX,go=rX`, so files that already have an execute bit keep it.
- Secrets `SSH_PRIVATE_KEY` and `SSH_KNOWN_HOSTS` are `required: true`. The docs say to store them as
  repository or organization secrets and pass them by name.

### Removed
- Old copy-paste templates: `WP_Workflow.yml`, `theme-deploy.yaml`, `plugin-deploy.yml`,
  `general-deploy-theme_plugin.yml`, `theme-deploy-proddev-v2.yml`, `theme-plugin-deployment.yml`.

### Security
- No `StrictHostKeyChecking=no` and no `ssh-keyscan` at deploy time.
- No `${{ }}` inside scripts and no `eval`. All values go through `env:` and are quoted.
- `permissions: contents: read`, `persist-credentials: false`, and the key file is deleted after the job.
- The cache step no longer deletes `object-cache.php` or cache folders.
- `theme_path` and `plugin_path` are an allowlist: `wp-content/themes/<name>`, `wp-content/plugins/<name>` or
  `wp-content/mu-plugins/<name>`, with `<name>` not `.` or `..`, and the two must differ. Any other path is
  refused, so `rsync --delete` cannot run on a shared folder.
- An empty or space-only `environment` input is refused, so the job never runs without environment
  protection. The README warns that a typo in the name creates a new, unprotected environment.
- Backup folders are named `wpd-<run id>-<attempt>`, and pruning matches only that name. Other folders in a
  custom `backup_dir` are never deleted.
- The README says that `ssh_host` shows in the run UI and logs of public caller repositories.
- `remote_path` with a trailing `/` is refused.
