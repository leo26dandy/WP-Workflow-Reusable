# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/),
and versions follow [Semantic Versioning](https://semver.org/).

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
- `examples/caller.yml` and `examples/docker/docker-compose.yml`.

### Changed
- One `environment` input picks both the deploy target and the GitHub environment rules.
- Actions pinned to full commit SHAs, on Node 24 versions. The runner is `ubuntu-24.04`.

### Removed
- Old copy-paste templates: `WP_Workflow.yml`, `theme-deploy.yaml`, `plugin-deploy.yml`,
  `general-deploy-theme_plugin.yml`, `theme-deploy-proddev-v2.yml`, `theme-plugin-deployment.yml`.

### Security
- No `StrictHostKeyChecking=no` and no `ssh-keyscan` at deploy time.
- No `${{ }}` inside scripts and no `eval`. All values go through `env:` and are quoted.
- `permissions: contents: read`, `persist-credentials: false`, and the key file is deleted after the job.
- The cache step no longer deletes `object-cache.php` or cache folders.
