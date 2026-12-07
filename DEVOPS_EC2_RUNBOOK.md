# MovieMind AI — AWS EC2 Deployment & Monitoring Runbook (Ansible + Nagios)

This runbook walks through executing the **INT333 DevOps** automation and monitoring stack on **two AWS EC2 Ubuntu instances** (`22.04 LTS` or `24.04 LTS`) and capturing every verification screenshot required for Section 11 of your project report.

---

## 1. AWS EC2 Architecture & Instance Setup

Launch **2 Ubuntu EC2 instances** in the same AWS region/VPC (recommended: `Ubuntu Server 24.04 LTS`):

| Node Name | Suggested Instance Type | Disk & Role |
| :--- | :--- | :--- |
| **`control-monitoring`** | `t3.micro` / `t2.micro` (1–2 GB RAM) | **15 GB EBS** — Runs **Ansible** + **Nagios4 Core** + **Apache Web UI** |
| **`moviemind-app`** | `t3.small` (2 GB RAM) or Free-Tier `t2.micro`/`t3.micro` + 2 GB Swap | **25 GB EBS** — Runs **Nginx** (`:80`), **Docker Compose** (`frontend :5173`, `backend :8000`, `mongodb :27017`), and **NRPE** (`:5666`) |

> **If using 1 GB RAM Free-Tier (`t2.micro`/`t3.micro`) for `moviemind-app`:** Add a 2 GB swap file on `moviemind-app` once via SSH before running Ansible so `npm run build` / `pip install` never runs out of memory:
> ```bash
> sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile
> echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
> ```

### Security Group Ports (Inbound Rules)

- **`control-monitoring` Security Group:**
  - `22` (SSH) from My IP
  - `80` (HTTP) from My IP *(to open Nagios dashboard at `http://<MONITOR_PUBLIC_IP>/nagios4`)*

- **`moviemind-app` Security Group:**
  - `22` (SSH) from `control-monitoring` Security Group / Private IP (and My IP)
  - `80` (HTTP) from `0.0.0.0/0` *(public MovieMind AI access via Nginx reverse proxy)*
  - `5173` (Custom TCP) from `control-monitoring` SG *(optional/for Nagios frontend container check)*
  - `8000` (Custom TCP) from `control-monitoring` SG *(for Nagios `/api/health` check)*
  - `27017` (Custom TCP) from `control-monitoring` SG *(for Nagios MongoDB TCP check — restrict strictly to Monitoring Node IP, never `0.0.0.0/0`)*
  - `5666` (Custom TCP) from `control-monitoring` SG *(for Nagios NRPE CPU/Disk/RAM checks)*
  - **All ICMP - IPv4** from `control-monitoring` SG *(required for Nagios `check-host-alive` ping check)*

---

## 2. Prepare Node 1 (`control-monitoring`)

SSH into your `control-monitoring` EC2 instance and install Ansible + clone this repository:

```bash
sudo apt-get update -y
sudo apt-get install -y ansible git
git clone https://github.com/rajingle532/AI-Semantic-Recommendation-Engine-MovieMind-.git
cd AI-Semantic-Recommendation-Engine-MovieMind-/ansible
```

Copy your AWS `.pem` key onto `control-monitoring` (so Ansible can SSH to `moviemind-app`):
```bash
chmod 400 ~/.ssh/moviemind-key.pem
```

---

## 3. Configure Inventory, Vars, and Ansible Vault

1. Edit `ansible/inventory.ini` and replace `<APP_NODE_IP>` with `moviemind-app`'s **Private IP** (or Public IP):
   ```ini
   [app_servers]
   moviemind-app ansible_host=<APP_NODE_PRIVATE_IP> ansible_user=ubuntu ansible_ssh_private_key_file=~/.ssh/moviemind-key.pem
   ```

2. Edit `ansible/group_vars/all/vars.yml`:
   - Set `monitoring_node_ip` to `control-monitoring`'s **Private IP** (so NRPE allows checks from Nagios).
   - Set `app_public_url` to `"http://<APP_NODE_PUBLIC_IP>"` (so FastAPI CORS permits browser access via `moviemind-app` Public IP).

3. Create and encrypt your secrets with **Ansible Vault**:
   ```bash
   cp group_vars/all/vault.yml.example group_vars/all/vault.yml
   nano group_vars/all/vault.yml   # Add your TMDB_API_KEY, JWT_SECRET, etc.
   ansible-vault encrypt group_vars/all/vault.yml
   ```

4. Test SSH connectivity and YAML syntax:
   ```bash
   ansible all -m ping
   ansible-playbook --syntax-check site.yml
   ```

---

## 4. Deploy MovieMind AI with a Single Ansible Command

Run the playbook from `ansible/`:
```bash
ansible-playbook site.yml --ask-vault-pass
```
> **Screenshot 1:** Capture the terminal `PLAY RECAP` showing `failed=0`.

Verify deployment:
- Run on `moviemind-app`: `docker ps` *(Screenshot 2: `moviemind_frontend`, `moviemind_backend`, `moviemind_mongodb` all `Up`)*.
- In browser: open `http://<APP_NODE_PUBLIC_IP>` *(Screenshot 3: MovieMind AI loaded through Nginx)*.
- In browser or curl: `curl http://<APP_NODE_PUBLIC_IP>/api/health` *(Screenshot 4: `"status": "healthy"`)*.

### Test Idempotency (Re-run Playbook)
```bash
ansible-playbook site.yml --ask-vault-pass
```
> **Screenshot 5:** Capture `PLAY RECAP` showing `changed=0` and `failed=0`.

---

## 5. Install & Configure Nagios4 on Node 1 (`control-monitoring`)

From the repository root on `control-monitoring`:
```bash
cd ~/AI-Semantic-Recommendation-Engine-MovieMind-/nagios
sudo bash setup_nagios_ubuntu.sh <APP_NODE_PRIVATE_IP> MovieMind@123
```

Verify NRPE connectivity manually from `control-monitoring`:
```bash
/usr/lib/nagios/plugins/check_nrpe -H <APP_NODE_PRIVATE_IP> -c check_load
/usr/lib/nagios/plugins/check_nrpe -H <APP_NODE_PRIVATE_IP> -c check_disk_root
/usr/lib/nagios/plugins/check_nrpe -H <APP_NODE_PRIVATE_IP> -c check_mem
```

Open Nagios Web Dashboard in your browser:
- URL: `http://<MONITOR_PUBLIC_IP>/nagios4`
- Username: `nagiosadmin`
- Password: `MovieMind@123` *(or the custom password passed to the script)*

> **Screenshot 6:** Capture **Nagios Services** view showing all 7 checks in green **`OK`** status.

---

## 6. Fault Injection & Ansible Recovery Test (Synopsis Step 6)

1. SSH into `moviemind-app` and stop the FastAPI backend container (or Nginx):
   ```bash
   docker stop moviemind_backend
   ```
2. Wait 1–3 minutes (3 check attempts) and refresh the Nagios Services dashboard.
   > **Screenshot 7:** Capture **`FastAPI Backend Health (/api/health)`** showing red **`CRITICAL`** status.

3. Restore the service automatically from `control-monitoring` using Ansible:
   ```bash
   cd ~/AI-Semantic-Recommendation-Engine-MovieMind-/ansible
   ansible-playbook site.yml --ask-vault-pass
   ```
4. Refresh Nagios after ~1 minute to verify recovery.
   > **Screenshot 8:** Capture Nagios Services returning to green **`OK`** status.
