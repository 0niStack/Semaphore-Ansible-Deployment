# Semaphore-Ansible-Deployment

Semaphore UI (web UI for Ansible) on **Podman + PostgreSQL** with a pinned version, plus a demo
Ansible project that installs nginx. The demo shows the same playbook run from **two repository
types** in the UI: a **Git remote** (GitHub) and a **local folder** mounted into the container.

```
.
├── compose.yaml            # Semaphore + PostgreSQL (pinned images)
├── .env.example            # versions, ports, secrets template
├── Makefile                # init / up / down / logs / backup / restore
├── ansible.cfg
├── inventory/hosts.ini     # edit IPs and ansible_user
├── playbooks/
│   ├── nginx.yml           # install nginx + demo page + health check
│   └── nginx-remove.yml    # cleanup between demo runs
└── templates/index.html.j2 # demo page (shows host and message)
```

Git remote: https://github.com/0niStack/Semaphore-Ansible-Deployment

---

## 1. Start Semaphore

Requirements: Podman 4+, `podman-compose`, a user that can reach the target hosts over SSH.

```bash
make init     # creates .env with random passwords and encryption key (prints admin password)
make up       # starts postgres, then semaphore
make logs     # wait for "Server is running"
```

Open http://localhost:3000 and log in as `admin` with the password printed by `make init`.

### Pinned versions
Set in `.env`:
```
SEMAPHORE_VERSION=v2.17.28
POSTGRES_VERSION=16.6
```
Only use tags that exist on Docker Hub (`https://hub.docker.com/r/semaphoreui/semaphore/tags`).
A GitHub release without a Docker Hub tag fails with `manifest unknown`.
Upgrade: edit `.env`, then `make backup && make pull && make up`.

---

## 2. Set up the Git remote

Edit `inventory/hosts.ini` first (real IPs and `ansible_user`), then:

```bash
git init -b main
git add -A
git commit -m "Semaphore Ansible deployment"
git remote add origin https://github.com/0niStack/Semaphore-Ansible-Deployment.git
git push -u origin main
```

`.env` is git-ignored, so secrets never reach GitHub. If the repo is private, create a GitHub
personal access token with read access to the repo (used in step 3.2).
Check the remote with `git remote -v`.

---

## 3. Semaphore UI demo

### 3.1 Project
**New Project** -> name `Demo`.

### 3.2 Key Store (Key Store -> New Key)

| Name | Type | Content |
|---|---|---|
| `server-ssh-key` | SSH Key | private key of `ansible_user` on the target hosts |
| `github-token` | Login with Password | only for a private repo: login = GitHub user, password = token |

### 3.3 Repositories (Repositories -> New Repository)

The Repository field in a template is only a dropdown of repositories that already exist, so
create them first. Add both:

**A. Git repository**

| Field | Value |
|---|---|
| Name | `nginx-git` |
| URL | `https://github.com/0niStack/Semaphore-Ansible-Deployment` |
| Branch | `main` |
| Access Key | `None` (public) or `github-token` (private) |

**B. Local repository**

`compose.yaml` mounts `./inventory`, `./playbooks` and `./templates` into the container under
`/ansible` (read-only, SELinux label `Z`; `.env` is not exposed).

| Field | Value |
|---|---|
| Name | `nginx-local` |
| URL | `/ansible` |
| Branch | `main` (ignored for a plain folder) |
| Access Key | `None` |

Use the path **inside the container** (`/ansible`), not a host path.

### 3.4 Inventory (Inventory -> New Inventory)
- Name: `nginx-hosts`
- Type: **File**
- Path: `inventory/hosts.ini`
- User Credentials: `server-ssh-key`

With the **Git** repo this file comes from GitHub; with the **Local** repo it comes from your folder.
(Alternative: type **Static** and paste the contents of `inventory/hosts.ini`.)

### 3.5 Variable Group (Variable Groups -> New)
- Name: `demo-vars`
- Extra variables:
```json
{"site_message": "Hello from Semaphore"}
```

### 3.6 Task Templates (Task Templates -> New Template -> Ansible Playbook)

| Name | Playbook | Inventory | Repository | Variable Group |
|---|---|---|---|---|
| `Install nginx (Git)` | `playbooks/nginx.yml` | `nginx-hosts` | `nginx-git` | `demo-vars` |
| `Install nginx (Local)` | `playbooks/nginx.yml` | `nginx-hosts` | `nginx-local` | `demo-vars` |
| `Remove nginx` | `playbooks/nginx-remove.yml` | `nginx-hosts` | `nginx-git` | `Empty` |

---

## 4. Demo script

1. **Git run:** run `Install nginx (Git)`. The log shows the clone from GitHub, then the play.
   Open `http://<host-ip>` to see the page.
2. **Variable group:** change `site_message` in `demo-vars`, run again, refresh the page.
3. **Local run (no commit):** edit `site_message` default in `playbooks/nginx.yml` and remove the
   key from `demo-vars`, then run `Install nginx (Local)`. The change is live immediately.
4. **Git run (with commit):** `git commit -am "change message" && git push`, run
   `Install nginx (Git)` and show the same result via a commit.
5. **Cleanup:** run `Remove nginx` to reset for the next demo.
6. **Optional:** Schedule tab -> add `0 2 * * *` on `Install nginx (Git)` for nightly drift correction.
7. **Optional:** Integrations / API trigger:
   ```bash
   curl -X POST -H "Authorization: Bearer <API_TOKEN>" -H "Content-Type: application/json" \
     http://localhost:3000/api/project/1/tasks -d '{"template_id": 1}'
   ```

---

## 5. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `manifest unknown` on pull | Tag is not on Docker Hub. Use a tag from the Docker Hub tag list. |
| Repository dropdown: "No data available" | No repository created yet. Do 3.3 first. |
| Git clone fails | Wrong URL/branch, or private repo without an access key. |
| Local repo empty / not found | Compose not restarted after adding the mounts (`make restart`), or URL is not `/ansible`. |
| "dubious ownership" in task log | `podman exec semaphore git config --global --add safe.directory '*'` |
| SSH timeout / unreachable | Container cannot reach the host IPs. Check the Podman network and firewall. |
| Permission denied (publickey) | Wrong key in `server-ssh-key` or wrong `ansible_user`. |
| `depends_on` health wait ignored | `podman-compose up -d postgres`, wait a few seconds, then `podman-compose up -d`. |

## 6. Backup and cleanup

```bash
make backup                        # SQL dump into backups/
make restore FILE=backups/<file>   # restore
make down                          # stop (volumes kept)
```
Store `SEMAPHORE_ACCESS_KEY_ENCRYPTION` from `.env` somewhere safe. Without it, stored keys and
vault passwords cannot be decrypted. Never paste `.env` contents into chats or tickets.
