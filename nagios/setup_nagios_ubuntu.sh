#!/bin/bash
set -euo pipefail

# Automated Nagios4 + NRPE Plugin Setup Script for Ubuntu Control/Monitoring Node
# Usage: sudo bash setup_nagios_ubuntu.sh <APP_NODE_IP> [NAGIOS_ADMIN_PASS]

if [ "$#" -lt 1 ]; then
  echo "Usage: sudo bash $0 <APP_NODE_IP> [NAGIOS_ADMIN_PASSWORD]"
  exit 1
fi

APP_NODE_IP="$1"
NAGIOS_PASS="${2:-MovieMind@123}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "[1/5] Installing Nagios4, monitoring plugins, NRPE plugin, and Apache2..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y software-properties-common
add-apt-repository -y universe || true
apt-get update -y
apt-get install -y nagios4 monitoring-plugins monitoring-plugins-basic nagios-nrpe-plugin apache2 apache2-utils

echo "[2/5] Enabling Apache CGI, rewrite, and Digest auth modules..."
a2enmod cgi rewrite auth_digest

echo "[3/5] Configuring nagiosadmin web credentials and remote UI access..."
# Write RFC 2617 MD5 digest entry for realm "Nagios4"
printf "nagiosadmin:Nagios4:%s\n" "$(printf "nagiosadmin:Nagios4:%s" "$NAGIOS_PASS" | md5sum | awk '{print $1}')" > /etc/nagios4/htdigest.users
chmod 640 /etc/nagios4/htdigest.users
chown root:www-data /etc/nagios4/htdigest.users || true

# Allow authenticated external browser access (needed on AWS EC2, Ubuntu 24.04 compatible)
cat << 'EOF' > /etc/nagios4/apache2.conf
# apache configuration for nagios 4.x

ScriptAlias /cgi-bin/nagios4 /usr/lib/cgi-bin/nagios4
ScriptAlias /nagios4/cgi-bin /usr/lib/cgi-bin/nagios4

# Where the stylesheets (config files) reside
Alias /nagios4/stylesheets /etc/nagios4/stylesheets

# Where the HTML pages live
Alias /nagios4 /usr/share/nagios4/htdocs

<DirectoryMatch (/usr/share/nagios4/htdocs|/usr/lib/cgi-bin/nagios4|/etc/nagios4/stylesheets)>
    Options FollowSymLinks
    DirectoryIndex index.php index.html
    AllowOverride AuthConfig

    AuthDigestDomain "/"
    AuthDigestProvider file
    AuthUserFile "/etc/nagios4/htdigest.users"
    AuthName "Nagios4"
    AuthType Digest
    Require valid-user
</DirectoryMatch>

<Directory /usr/share/nagios4/htdocs>
    Options +ExecCGI
</Directory>
EOF
ln -sf /etc/nagios4/apache2.conf /etc/apache2/conf-enabled/nagios4-cgi.conf

# Ensure nagiosadmin has full permissions in cgi.cfg
sed -i 's/^use_authentication=.*/use_authentication=1/' /etc/nagios4/cgi.cfg || true
sed -i 's/^authorized_for_all_services=.*/authorized_for_all_services=nagiosadmin/' /etc/nagios4/cgi.cfg || true
sed -i 's/^authorized_for_all_hosts=.*/authorized_for_all_hosts=nagiosadmin/' /etc/nagios4/cgi.cfg || true
sed -i 's/^authorized_for_system_commands=.*/authorized_for_system_commands=nagiosadmin/' /etc/nagios4/cgi.cfg || true
sed -i 's/^authorized_for_configuration_information=.*/authorized_for_configuration_information=nagiosadmin/' /etc/nagios4/cgi.cfg || true

echo "[4/5] Deploying MovieMind AI host and service definitions..."
cp "$SCRIPT_DIR/moviemind_commands.cfg" /etc/nagios4/conf.d/moviemind_commands.cfg
sed "s/<APP_NODE_IP>/${APP_NODE_IP}/g" "$SCRIPT_DIR/moviemind.cfg" > /etc/nagios4/conf.d/moviemind.cfg

echo "[5/5] Validating Nagios4 configuration and restarting services..."
nagios4 -v /etc/nagios4/nagios.cfg
systemctl enable nagios4 apache2
systemctl restart nagios4 apache2

echo "------------------------------------------------------------"
echo "Nagios4 setup complete!"
echo "Dashboard URL: http://$(curl -s http://169.254.169.254/latest/meta-data/public-ipv4 || hostname -I | awk '{print $1}')/nagios4"
echo "Username: nagiosadmin"
echo "Password: ${NAGIOS_PASS}"
echo "------------------------------------------------------------"
