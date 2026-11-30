#!/bin/bash

set -e

# -----------------------------------
# 1. Prepare MariaDB directories
# -----------------------------------

mkdir -p /run/mysqld /var/log/mysql

chown -R mysql:mysql \
    /run/mysqld \
    /var/log/mysql \
    /var/lib/mysql

# -----------------------------------
# 2. Read credentials
# -----------------------------------

DB_ROOT_PWD=$(cat "${MYSQL_ROOT_PASSWORD_FILE}")
DB_USER_PWD=$(cat "${MYSQL_PASSWORD_FILE}")

# -----------------------------------
# 3. Initialize database if necessary
# -----------------------------------

FIRST_INIT=false

if [ ! -d "/var/lib/mysql/mysql" ]; then
    echo "Initializing MariaDB database..."

    mysql_install_db \
        --user=mysql \
        --datadir=/var/lib/mysql \
        > /dev/null

    FIRST_INIT=true
fi

# -----------------------------------
# 4. Start temporary MariaDB server
# -----------------------------------

echo "Starting temporary MariaDB server..."

mysqld \
    --user=mysql \
    --datadir=/var/lib/mysql \
    --socket=/run/mysqld/mysqld.sock \
    --skip-networking &

pid="$!"

# Wait for MariaDB
until mysqladmin \
    --socket=/run/mysqld/mysqld.sock \
    ping >/dev/null 2>&1; do
    sleep 1
done

echo "MariaDB temporary server is ready."

# -----------------------------------
# 5. Configure root authentication
# -----------------------------------

if [ "$FIRST_INIT" = true ]; then

    mariadb \
        --socket=/run/mysqld/mysqld.sock \
        -u root << EOF
ALTER USER 'root'@'localhost'
IDENTIFIED BY '${DB_ROOT_PWD}';
EOF

fi

# -----------------------------------
# 6. Create database and application user
# -----------------------------------

echo "Configuring WordPress database..."

mariadb \
    --socket=/run/mysqld/mysqld.sock \
    -u root \
    -p"${DB_ROOT_PWD}" << EOF

CREATE DATABASE IF NOT EXISTS \`${MYSQL_DATABASE}\`;

CREATE USER IF NOT EXISTS '${MYSQL_USER}'@'%'
IDENTIFIED BY '${DB_USER_PWD}';

ALTER USER '${MYSQL_USER}'@'%'
IDENTIFIED BY '${DB_USER_PWD}';

GRANT ALL PRIVILEGES ON \`${MYSQL_DATABASE}\`.*
TO '${MYSQL_USER}'@'%';

FLUSH PRIVILEGES;

EOF

# -----------------------------------
# 7. Stop temporary server
# -----------------------------------

echo "Stopping temporary MariaDB server..."

mysqladmin \
    --socket=/run/mysqld/mysqld.sock \
    -u root \
    -p"${DB_ROOT_PWD}" \
    shutdown

wait "$pid" || true

# -----------------------------------
# 8. Start production MariaDB server
# -----------------------------------

echo "Starting MariaDB production server..."

exec mysqld \
    --user=mysql \
    --datadir=/var/lib/mysql \
    --socket=/run/mysqld/mysqld.sock \
    --bind-address=0.0.0.0 \
    --port=3306

