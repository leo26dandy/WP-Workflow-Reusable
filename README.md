# WP-Workflow-Reusable

A reusable GitHub Actions workflow that deploys a WordPress **theme**, a **plugin**, or both,
to your own server with **SSH + rsync**.

- Optional build steps: `composer install --no-dev` and `npm ci` + `npm run build`.
- The server host key is always checked (`SSH_KNOWN_HOSTS` secret, `StrictHostKeyChecking yes`).
- A backup is made on the server before each deploy. If the deploy fails, the backup is restored.
- One `environment` input picks both the target and the GitHub environment rules, such as
  required reviewers for production. The rules live in the environments of **your** (the calling)
  repository.
- Only one deploy runs at a time per site (host + port + WordPress root).
- Optional `wp cache flush` with WP-CLI.

## How a deploy works

1. Check the inputs and secrets.
2. Optional: run Composer and npm in the folders you name.
3. Connect over SSH and check the server host key.
4. Copy the current theme or plugin folder on the server to a backup folder.
5. `rsync --delete` the folder from your repository to the server (3 tries).
6. Optional: set file modes (`chmod -R u=rwX,go=rX`), `chown`, and `wp cache flush`.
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
3. In your WordPress repository, open **Settings > Environments** and create `production`. Add
   required reviewers there. These protection rules belong to **your** repository, not to this one.
4. Open **Settings > Secrets and variables > Actions > Secrets** and add two **repository** secrets
   (or organization secrets). See [Secrets](#secrets) for how environment secrets behave.
   - `SSH_PRIVATE_KEY`: the content of `deploy_key`
   - `SSH_KNOWN_HOSTS`: the content of `known_hosts`
5. Open **Settings > Secrets and variables > Actions > Variables** and add **repository** variables
   `PROD_SSH_HOST`, `PROD_SSH_USER` and `PROD_REMOTE_PATH`.
   (They must be repository variables. A job that calls a reusable workflow cannot set `environment:`,
   so it cannot read environment variables in `with:`.)
6. Add `.github/workflows/deploy.yml` to your repository:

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
    # Repository (or organization) secrets, passed by name.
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
| `environment` | string | required | GitHub environment name in your repository, for example `production`. Its protection rules apply to the deploy job. Must not be empty: an empty value would run the job with no protection, so the workflow stops. |
| `ssh_host` | string | required | Server host name or IP. |
| `ssh_user` | string | required | SSH user on the server. |
| `ssh_port` | number | `22` | SSH port. |
| `remote_path` | string | required | Absolute path of the WordPress root on the server (the folder with `wp-config.php`), without a trailing `/`. |
| `theme_path` | string | `""` | One theme folder, `wp-content/themes/<name>`, relative to the repo root **and** to `remote_path`. See the warning below. |
| `plugin_path` | string | `""` | One plugin folder, `wp-content/plugins/<name>` or `wp-content/mu-plugins/<name>`, relative to the repo root **and** to `remote_path`. Set `theme_path`, `plugin_path`, or both. |
| `composer_dir` | string | `""` | Folder to run `composer install --no-dev` in. Empty = skip. |
| `php_version` | string | `"8.3"` | PHP version for Composer. |
| `npm_dir` | string | `""` | Folder to run `npm ci` (or `npm install` without a lock file) in. Empty = skip. |
| `npm_build_script` | string | `build` | npm script to run after install. Empty = no build. |
| `node_version` | string | `"24"` | Node.js version for npm. |
| `file_owner` | string | `""` | `user` or `user:group` for `sudo -n chown -R` after deploy. Empty = no chown. |
| `fix_permissions` | boolean | `true` | Run `chmod -R u=rwX,go=rX` after deploy: folders 755, files 644. Files that already have an execute bit (for example `vendor/bin` tools) keep it and become 755. |
| `backup` | boolean | `true` | Back up the server folders before deploy, and restore them if the deploy fails. |
| `backup_dir` | string | `""` | Absolute backup folder on the server. Empty = `$HOME/.wp-deploy-backups`. Each backup is a folder `wpd-<run id>-<attempt>`. |
| `backup_keep` | number | `5` | Number of backups to keep. Only `wpd-<run id>-<attempt>` folders are removed, so other folders in a custom `backup_dir` are never deleted. |
| `wp_cache_flush` | boolean | `false` | Run `wp cache flush` after deploy. WP-CLI must be installed on the server. |
| `timeout_minutes` | number | `30` | Job timeout. |

**Warning: check the spelling of `environment`.** If the name does not match an existing environment in your
repository (for example `prodution`), GitHub silently creates a **new** environment with that name. It has no
required reviewers and no protection rules, so the deploy runs without approval. The workflow refuses only an
empty or space-only name; it cannot detect a typo.

**Warning:** rsync runs with `--delete`. Every file in the target folder on the server that is not in your
repository folder is deleted. So the workflow accepts **only** these forms (an allowlist):

- `theme_path`: `wp-content/themes/<name>`
- `plugin_path`: `wp-content/plugins/<name>` or `wp-content/mu-plugins/<name>`

`<name>` may use `A-Z a-z 0-9 . _ -` and must not be `.` or `..`. `theme_path` and `plugin_path` must be
different. Everything else is refused, for example `wp-content`, `wp-content/themes`, `wp-content/mu-plugins`,
`wp-content/uploads/2026`, `wp-admin`, `wp-includes`, `../x`, or a trailing `/`.

rsync gets a trailing `/` on both the source and the destination, so it changes only the contents of that one
folder. Files next to it (for example a loader `.php` file in `wp-content/mu-plugins`) are never touched.
If your theme is at the repository root, move it into `wp-content/themes/<name>` first.

### One deploy at a time per site

The deploy job uses the concurrency group `wp-deploy-<ssh_host>-<ssh_port>-<remote_path>` with
`cancel-in-progress: false`. So only **one deploy per site runs at a time**. A second deploy to the same site
is **queued**: it waits until the running one ends. The running deploy is **never cancelled**.

GitHub keeps only one waiting run per group. If a third deploy starts while one is running and one is waiting,
the older waiting run is cancelled (it never started, so nothing on the server changes) and the newest one
waits instead.

- The lock is per site, not per theme or plugin folder. A theme-only run and a theme + plugin run would get
  different per-folder groups, but both write the same theme folder. A per-site lock stops that.
- `ssh_host` is not a secret, so it can be in the group name. (`with:` cannot read `secrets`, so it can never
  be one.)
- GitHub concurrency groups work inside **one** repository. Two different repositories that deploy to the
  same folder are not stopped. Deploy each site from one repository.
- Use the same spelling of a server in every caller. `example.com` and its IP address are different groups.

## Secrets

| Secret | Required | Description |
|---|---|---|
| `SSH_PRIVATE_KEY` | yes | Private key of the deploy key pair. |
| `SSH_KNOWN_HOSTS` | yes | The server's `known_hosts` line(s). The deploy stops if this is empty or the host key does not match. |

Both are `required: true`, and the deploy also stops if a value is empty.

**Where to store them:** as **repository** secrets (or organization secrets). Pass them by name in
`secrets:`, as in the example above. If production and development need different keys, use different
repository secret names (for example `PROD_SSH_PRIVATE_KEY`) and pass them as `SSH_PRIVATE_KEY`.

How environment secrets behave here (from the GitHub docs on reusable workflows):

- The job that calls a reusable workflow cannot set `environment:`. The deploy job inside this workflow sets
  it, from the `environment` input.
- The caller must always pass the secret, by name or with `secrets: inherit`. A secret that is not passed is
  an empty string inside the workflow.
- If the environment has a secret with the same name as a repository or organization secret, the
  **environment secret wins** in the deploy job. So do not keep two different values under one name, or the
  key you see in the repository secrets is not the one that is used.

`secrets: inherit` also works, but only when your repository is in the same organization or enterprise
as this one.

## Server requirements

- SSH access with a key, and `bash`, `rsync` (3.0 or newer) and GNU `find` on the server.
- Optional: WP-CLI (`wp`) for `wp_cache_flush`, and passwordless `sudo chown` for `file_owner`.

## Security

- The workflow asks only for `contents: read`.
- `ssh_host` is not a secret. It shows in the run UI (job name, concurrency group) and in the logs. In a
  **public** caller repository, anyone can see the server host.
- All values go into scripts through `env:` and are quoted. There is no `eval`.
- The private key is written with mode 600 and is deleted at the end of the job.
- All actions are pinned to full commit SHAs.
- Deploys to the same site (host + port + WordPress root) never run at the same time (`concurrency`).
- Inputs are checked: `theme_path` and `plugin_path` must match the allowlist above, other paths must be
  relative without `..`, `remote_path` must be absolute and not `/`, and `environment` must not be empty.
- `tests/run.sh` runs the real validation and deploy scripts against bad paths and a local fake server.
  CI runs it on every pull request.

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
Use the reusable workflow instead. Move your SSH host, user and path into repository variables, the SSH secrets into repository secrets, and add the
`SSH_KNOWN_HOSTS` secret.

## License

[MIT](LICENSE)
