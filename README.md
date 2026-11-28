# WP-Workflow-Reusable

A reusable GitHub Actions workflow that deploys a WordPress **theme**, a **plugin**, or both,
to your own server with **SSH + rsync**.

- Optional build steps: `composer install --no-dev` and `npm ci` + `npm run build`.
- The server host key is always checked (`SSH_KNOWN_HOSTS` secret, `StrictHostKeyChecking yes`).
- A backup is made on the server before each deploy. If the deploy fails, the backup is restored.
- One `environment` input picks both the target and the GitHub environment rules, such as
  required reviewers for production.
- Optional `wp cache flush` with WP-CLI.

## How a deploy works

1. Check the inputs and secrets.
2. Optional: run Composer and npm in the folders you name.
3. Connect over SSH and check the server host key.
4. Copy the current theme or plugin folder on the server to a backup folder.
5. `rsync --delete` the folder from your repository to the server (3 tries).
6. Optional: set file modes (755 for folders, 644 for files), `chown`, and `wp cache flush`.
7. If any step in 4 to 6 fails, restore the backup.

**Downtime note:** rsync writes into the live folder. During the copy (usually a few seconds), the site can
see a mix of old and new files. This workflow does **not** do atomic releases, so it is not zero-downtime.

## Quick start

1. Make a deploy key pair on your computer (not on the server):
   ```sh
   ssh-keygen -t ed25519 -C "github-deploy" -f deploy_key -N ""
   ```
   Add `deploy_key.pub` to `~/.ssh/authorized_keys` of the deploy user on the server.
2. Get the server host key, and **check its fingerprint** with your hosting provider or on the server itself:
   ```sh
   ssh-keyscan -p 22 your-server.example.com > known_hosts
   ssh-keygen -lf known_hosts
   ```
   If the port is not 22, the lines start with `[your-server.example.com]:2222`. That is correct.
3. In your WordPress repository, open **Settings > Environments**. Create `production` (add required
   reviewers). In the environment add two secrets:
   - `SSH_PRIVATE_KEY`: the content of `deploy_key`
   - `SSH_KNOWN_HOSTS`: the content of `known_hosts`
4. Open **Settings > Secrets and variables > Actions > Variables** and add **repository** variables
   `PROD_SSH_HOST`, `PROD_SSH_USER` and `PROD_REMOTE_PATH`.
   (They must be repository variables. A job that calls a reusable workflow cannot set `environment:`,
   so it cannot read environment variables in `with:`.)
5. Add `.github/workflows/deploy.yml` to your repository:

```yaml
name: Deploy

on:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  production:
    uses: leo26dandy/WP-Workflow-Reusable/.github/workflows/wp-deploy.yml@v1
    with:
      environment: production
      ssh_host: ${{ vars.PROD_SSH_HOST }}
      ssh_user: ${{ vars.PROD_SSH_USER }}
      remote_path: ${{ vars.PROD_REMOTE_PATH }}
      theme_path: wp-content/themes/my-theme
    secrets:
      SSH_PRIVATE_KEY: ${{ secrets.SSH_PRIVATE_KEY }}
      SSH_KNOWN_HOSTS: ${{ secrets.SSH_KNOWN_HOSTS }}
```

`@v1` works after the first release is tagged. Until then, use a commit SHA of this repository.

A longer example (production + development, plugin, Composer, npm) is in
[`examples/caller.yml`](examples/caller.yml).

## Inputs

| Input | Type | Default | Description |
|---|---|---|---|
| `environment` | string | required | GitHub environment name, for example `production`. It sets the protection rules and environment secrets. |
| `ssh_host` | string | required | Server host name or IP. |
| `ssh_user` | string | required | SSH user on the server. |
| `ssh_port` | number | `22` | SSH port. |
| `remote_path` | string | required | Absolute path of the WordPress root on the server (the folder with `wp-config.php`). |
| `theme_path` | string | `""` | Theme folder, relative to the repo root **and** to `remote_path`, for example `wp-content/themes/my-theme`. Must be one theme folder (see the warning below). |
| `plugin_path` | string | `""` | Plugin folder, relative to the repo root **and** to `remote_path`. Set `theme_path`, `plugin_path`, or both. |
| `composer_dir` | string | `""` | Folder to run `composer install --no-dev` in. Empty = skip. |
| `php_version` | string | `"8.3"` | PHP version for Composer. |
| `npm_dir` | string | `""` | Folder to run `npm ci` (or `npm install` without a lock file) in. Empty = skip. |
| `npm_build_script` | string | `build` | npm script to run after install. Empty = no build. |
| `node_version` | string | `"24"` | Node.js version for npm. |
| `file_owner` | string | `""` | `user` or `user:group` for `sudo -n chown -R` after deploy. Empty = no chown. |
| `fix_permissions` | boolean | `true` | Set 755 on folders and 644 on files after deploy. |
| `backup` | boolean | `true` | Back up the server folders before deploy, and restore them if the deploy fails. |
| `backup_dir` | string | `""` | Absolute backup folder on the server. Empty = `$HOME/.wp-deploy-backups`. |
| `backup_keep` | number | `5` | Number of backups to keep. Only backup folders made by this workflow are removed. |
| `wp_cache_flush` | boolean | `false` | Run `wp cache flush` after deploy. WP-CLI must be installed on the server. |
| `timeout_minutes` | number | `30` | Job timeout. |

**Warning:** rsync runs with `--delete`. Every file in the target folder on the server that is not in your
repository folder is deleted. So `theme_path` and `plugin_path` must point to **one** theme or plugin folder.
The workflow refuses `.`, `wp-content`, `wp-content/themes`, `wp-content/plugins`, `wp-content/mu-plugins`,
`wp-content/uploads`, `wp-admin` and `wp-includes`. If your theme is at the repository root, move it into a
subfolder first.

## Secrets

| Secret | Required | Description |
|---|---|---|
| `SSH_PRIVATE_KEY` | yes | Private key of the deploy key pair. |
| `SSH_KNOWN_HOSTS` | yes | The server's `known_hosts` line(s). The deploy stops if this is empty or the host key does not match. |

Both can be repository secrets or environment secrets. The caller must always pass them by name
(as in the example above). If the GitHub environment has a secret with the same name, the deploy job uses
the environment secret.

`secrets: inherit` also works, but only when your repository is in the same organization or enterprise
as this one.

## Server requirements

- SSH access with a key, and `bash`, `rsync` (3.0 or newer) and GNU `find` on the server.
- Optional: WP-CLI (`wp`) for `wp_cache_flush`, and passwordless `sudo chown` for `file_owner`.

## Security

- The workflow asks only for `contents: read`.
- All values go into scripts through `env:` and are quoted. There is no `eval`.
- The private key is written with mode 600 and is deleted at the end of the job.
- All actions are pinned to full commit SHAs.
- Deploys to the same environment never run at the same time (`concurrency`).
- Inputs are checked: paths must be relative and must not contain `..`, and `remote_path` must be absolute and not `/`.

## Versioning

Releases follow [Semantic Versioning](https://semver.org/).

- `@v1`: moves to the newest `1.x.y` release. You get fixes and new features without breaking changes.
- `@v1.0.0`: an exact release. It never changes.
- `@<commit SHA>`: the safest choice for strict supply-chain rules.

Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## Local development server (optional)

[`examples/docker/docker-compose.yml`](examples/docker/docker-compose.yml) starts WordPress + MySQL.
It joins an external Docker network `nginx-proxy-manager_npm_network` (for Nginx Proxy Manager). Create that
network first (`docker network create nginx-proxy-manager_npm_network`), or remove it from the file.
Change the placeholder passwords before you use it.

## Moving from the old templates

The old copy-paste files (`WP_Workflow.yml`, `theme-deploy.yaml`, `plugin-deploy.yml`,
`general-deploy-theme_plugin.yml`, `theme-deploy-proddev-v2.yml`, `theme-plugin-deployment.yml`) were removed in 1.0.0.
Use the reusable workflow instead. Move your SSH host, user and path into environment variables, and add the
`SSH_KNOWN_HOSTS` secret.

## License

[MIT](LICENSE)
