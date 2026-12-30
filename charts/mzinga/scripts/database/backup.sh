#!/usr/bin/env bash

set -e;

if [ "$KUBERNETES_SERVICE_PORT" != "" ]; then
    echo "Adding prerequisites"
    
    apt-get update && \
    apt-get -y -q install \
    curl \
    gettext \
    jq
fi

echo "Installing percona-backup-mongodb"

curl -O https://repo.percona.com/apt/percona-release_latest.generic_all.deb

apt-get -y -q install \
gnupg2 \
lsb-release \
./percona-release_latest.generic_all.deb

apt-get update && \
percona-release enable pbm release

apt-get update && \
apt-get -y -q install \
percona-backup-mongodb

echo "percona-backup-mongodb installed successfully!"

echo "Checking pbm status..."
pbm status

template_dir=${TEMPLATE_DIR:-.}

envsubst < $template_dir/pbm_config_template.yaml > ./pbm_config.yaml

pbm config --file ./pbm_config.yaml

# The new configuration makes the agents read the list of backups from the storage again, and they refuse a
# backup meanwhile. An operator that manages the cluster can put its own configuration back a few seconds
# later, which starts that once more. So wait until nothing has been running for a while.
wait_until_idle() {
    local idle=0
    local tries=0
    while [ "$idle" -lt 5 ]; do
        if [ "$tries" -ge 300 ]; then
            echo "Percona Backup is still busy after 10 minutes."
            return 1
        fi
        tries=$((tries + 1))
        if pbm status -s running -o json | grep -q '"running":{}'; then
            idle=$((idle + 1))
        else
            idle=0
        fi
        sleep 2
    done
}

attempts=5
for attempt in $(seq 1 "$attempts"); do
    wait_until_idle

    echo "Running: pbm backup --base --compression=gzip --ns=$TENANT.* --wait -l (attempt $attempt of $attempts)"

    if pbm backup --base --compression=gzip --ns="$TENANT.*" --wait -l; then
        break
    fi

    if [ "$attempt" -eq "$attempts" ]; then
        echo "The backup failed $attempts times."
        exit 1
    fi
done

echo "Backup done!"

echo "Listing all backups..."

pbm list
