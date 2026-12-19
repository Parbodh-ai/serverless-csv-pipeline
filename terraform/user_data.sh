#!/bin/bash
# runs ONCE at first boot. sets this machine up as a tiny web server.
set -e

# IMDSv2: first get a short-lived token, then ask "who am I?" with it
TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
ID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
TYPE=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-type)

mkdir -p /srv/www
mkdir -p /srv/www/ec2
cat > /srv/www/ec2/index.html <<EOF
<h1>hello from EC2</h1>
<p>instance: $ID ($TYPE)</p>
EOF
cp /srv/www/ec2/index.html /srv/www/index.html

# start a simple web server on port 8080, in the background
cd /srv/www
nohup python3 -m http.server 8080 --bind 0.0.0.0 > /var/log/web.log 2>&1 &
echo "user data finished at $(date)"