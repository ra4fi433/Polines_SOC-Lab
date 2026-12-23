# SOC Lab: Wazuh SIEM & Multi-Engine NIDS (Snort, Suricata, Zeek)

A lightweight, containerized Security Operations Center (SOC) lab architecture combining **Wazuh** (Single-Node) as the SIEM with **Snort**, **Suricata**, and **Zeek** as Network Intrusion Detection Systems (NIDS). It uses **Tailscale** for secure private mesh networking between nodes and **Cloudflared Quick Tunnels** for zero-domain public access to the dashboard and target application.

---

## Architecture Overview

**Topologi**
![Topologi](Schema/Skema_SOC-Lab_Rekayasa-Komputer_POLINES.webp)
---

## Sample 

**Dashboard**
![Dasboard Overview](sample-img/Wazuh-Dasboard.png)
**Endpoints**
![Endpoints](sample-img/Wazuh-Endpoints.png)
**Agents**
![Agent](sample-img/Wazuh-Agent_Endpoints.png)
**Threat Hunting Dashboard**
![Threat Hunting-Dashboard](sample-img/Wazuh-Threat_Hunting-Dashboard.png)
**Threat Hunting Events**
![Threat Hunting-Events](sample-img/Wazuh-Threat_Hunting-Events.png)

## System Requirements

Before starting, make sure both machines meet the minimum requirements below:

### Wazuh Host (SIEM Server - Single-Node)
* **OS:** Linux (Ubuntu / Debian recommended)
* **CPU:** 4 Cores
* **RAM:** 8 GB minimum
* **Storage:** 50 GB free disk space
* **Software:** Docker Engine, Docker Compose, Tailscale

### Wazuh Agent (Target & NIDS Sensor Node)
* **OS:** Linux (Debian / Ubuntu recommended)
* **CPU:** 2 Cores
* **RAM:** 2–4 GB
* **Storage:** 5–10 GB free disk space
* **Software:** Docker Engine, Docker Compose, Tailscale

## Part 1: Private Networking Setup (Tailscale)

Run the provided script inside [Install](Install/install.sh) on **both** the Wazuh Host and the VPS/Agent node so they can communicate securely over a private mesh IP (`100.x.x.x`) without exposing internal manager ports to the public internet:

```bash
chmod +x ./Install/install.sh
./Install/install.sh
```

Note down the **Wazuh Host Tailscale IP** (`<WAZUH_HOST_TS_IP>`) printed at the end of the installation for the agent configuration later.

## Part 2: Wazuh Host Deployment (Server)

### 1. Clone the Official Repository

Pull the official Docker deployment repository from [Wazuh GitHub](https://github.com/wazuh/wazuh-docker):

```bash
git clone https://github.com/wazuh/wazuh-docker.git -b <TAG_VERSION>
cd wazuh-docker/single-node
```

*(Example tag version: `v4.9.0` or your target stable release).*

### 2. Generate SSL Certificates

Before launching the stack, generate the internal SSL certificates required by Wazuh Indexer, Manager, and Dashboard:

```bash
docker compose -f generate-indexer-certs.yml run --rm generator
```

### 3. Configure `docker-compose.yml` (With Cloudflared Quick Tunnel)

Modify `docker-compose.yml` to tune JVM/memory limits for lightweight single-node execution (optional) and add the **Cloudflared Quick Tunnel** service to expose the Wazuh Dashboard securely without purchasing a domain.

Append the following service under `services:` in your `docker-compose.yml`:

```yaml
  wazuh.cloudflared:
    image: cloudflare/cloudflared:latest
    container_name: wazuh-cloudflared
    restart: unless-stopped
    command: tunnel --no-tls-verify --url https://wazuh.dashboard:5601
    depends_on:
      - wazuh.dashboard
    networks:
      - default
```

### 4. Start the Wazuh Stack

Launch all containers in detached mode:

```bash
docker compose up -d
```

Check the generated public URL for the Wazuh Dashboard:

```bash
docker logs wazuh-cloudflared 2>&1 | grep -oE "https://[a-zA-Z0-9-]+\.trycloudflare\.com" | head -n 1
```

> **Note:** Cloudflared Quick Tunnels generate a temporary URL that changes whenever the `wazuh-cloudflared` container is restarted.

## Part 3: Target & NIDS Sensor Node Setup (VPS)

### 1. Enter `./Target-Agent` and Prepare Directories

Navigate to the `./Target-Agent` directory and create the required configuration and log folders:

```bash
cd ./Target-Agent
mkdir -p config/snort logs/snort logs/suricata logs/zeek
```

### 2. Add Basic Snort Local Rules

Create a basic custom rule file for quick verification:

```bash
cat << 'EOF' > ./config/snort/local.rules
alert icmp any any -> any any (msg:"ICMP Ping Detected"; sid:1000001; rev:1;)
alert tcp any any -> any 8080 (msg:"HTTP Traffic to DVWA Detected"; sid:1000002; rev:1;)
EOF
```

### 3. Start the Stack (`docker-compose.yml`)

Check your active network interface name (e.g., `eth0` or `ens3`) using `ip a`, then launch `./Target-Agent/docker-compose.yml` with `NET_INTERFACE` set accordingly (defaults to `eth0` if omitted):

```bash
NET_INTERFACE=eth0 docker compose up -d
```

### 4. Update Suricata Signatures

Download the latest Emerging Threats rules so Suricata actively generates alerts in `eve.json`:

```bash
docker exec -it suricata suricata-update
docker restart suricata
```

### 5. Retrieve DVWA Public Tunnel URL

```bash
docker logs dvwa-cloudflared 2>&1 | grep -oE "https://[a-zA-Z0-9-]+\.trycloudflare\.com" | head -n 1
```

## Part 4: Wazuh Agent Installation & Log Integration

### 1. Install Wazuh Agent on the Sensor Node

Install the Wazuh Agent pointing to the **Wazuh Host Tailscale IP**:

```bash
curl -s https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --no-default-keyring --keyring gnupg-ring:/usr/share/keyrings/wazuh.gpg --import
chmod 644 /usr/share/keyrings/wazuh.gpg
echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" | tee /etc/apt/sources.list.d/wazuh.list
apt-get update
WAZUH_MANAGER="<WAZUH_HOST_TS_IP>" WAZUH_AGENT_NAME="vps-sensor" apt-get install wazuh-agent
```

### 2. Configure Log Collection (`ossec.conf`)

Edit `/var/ossec/etc/ossec.conf` on the sensor node and add the following `<localfile>` blocks inside `<ossec_config>` to forward Snort, Suricata, and Zeek logs to the Wazuh Manager. Replace `<REPO_PATH>` with the absolute path to your cloned repository (e.g., `/root/soc-lab`):

```xml
  <!-- Snort Fast Alert Log -->
  <localfile>
    <log_format>snort-fast</log_format>
    <location><REPO_PATH>/Target-Agent/logs/snort/alert</location>
  </localfile>

  <!-- Suricata EVE JSON Log -->
  <localfile>
    <log_format>json</log_format>
    <location><REPO_PATH>/Target-Agent/logs/suricata/eve.json</location>
  </localfile>

  <!-- Zeek HTTP Log -->
  <localfile>
    <log_format>syslog</log_format>
    <location><REPO_PATH>/Target-Agent/logs/zeek/http.log</location>
  </localfile>
```

### 3. Enable & Start Wazuh Agent

```bash
sudo systemctl daemon-reload
sudo systemctl enable wazuh-agent
sudo systemctl start wazuh-agent
```

## Part 5: Verification & Monitoring

### Verify NIDS Logs Locally on the Sensor Node

Run from inside `./Target-Agent`:

* **Snort:**
  ```bash
  sudo tail -n 10 ./logs/snort/alert
  ```
* **Suricata (Alerts):**
  ```bash
  sudo grep '"event_type":"alert"' ./logs/suricata/eve.json | tail -n 5
  ```
* **Zeek (HTTP & Connections):**
  ```bash
  sudo tail -n 10 ./logs/zeek/http.log
  sudo tail -n 10 ./logs/zeek/conn.log
  ```

### Verify in Wazuh Dashboard

1. Open the Wazuh Dashboard via your Cloudflared Quick Tunnel URL.
2. Navigate to **☰ → Endpoints → select your sensor agent → Threat Hunting → Events**.
3. Use DQL filters in the search bar (adjust `<REPO_PATH>` to match your setup):
   * **Snort:** `location: "<REPO_PATH>/Target-Agent/logs/snort/alert"`
   * **Suricata:** `location: "<REPO_PATH>/Target-Agent/logs/suricata/eve.json"`
   * **Zeek:** `location: "<REPO_PATH>/Target-Agent/logs/zeek/http.log"`
   * **Source IPs:** `data.srcip: * or data.src_ip: *`

> **Note:** Default Zeek logs are written in TSV format. To automatically parse all fields natively inside Wazuh Dashboard, consider enabling JSON logging in Zeek or adding custom decoders/rules on the Wazuh Manager.

## Additional Documentation (Planned)

* *User Role Management & Password Hardening* (Coming soon)
* *Automated Red-Team Traffic Testing Guide* (Coming soon)

## References

* [Wazuh Official Documentation](https://documentation.wazuh.com/)
* [Wazuh Docker Repository](https://github.com/wazuh/wazuh-docker)
* [Cloudflare Tunnel Documentation](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/)
* [Tailscale Documentation](https://tailscale.com/kb/)