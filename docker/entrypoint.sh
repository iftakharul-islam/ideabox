#!/usr/bin/env bash
set -euo pipefail

cd /var/www/html

echo "[entrypoint] Preparing IdeaBox..."

# Generate an APP_KEY if one was not provided via the environment / .env.
if [ -z "${APP_KEY:-}" ] && ! grep -q '^APP_KEY=base64' .env 2>/dev/null; then
    echo "[entrypoint] No APP_KEY found, generating one..."
    php artisan key:generate --force --no-interaction || true
fi

# Make sure writable directories are owned by the runtime user.
chown -R www-data:www-data storage bootstrap/cache || true

# Rebuild Laravel's package manifest (composer ran with --no-scripts).
php artisan package:discover --ansi || true

# Wait for the database to accept connections before touching it.
if [ "${WAIT_FOR_DB:-true}" = "true" ]; then
    echo "[entrypoint] Waiting for database..."
    for i in $(seq 1 30); do
        if php artisan db:show >/dev/null 2>&1; then
            echo "[entrypoint] Database is ready."
            break
        fi
        sleep 2
    done
fi

# Run migrations on boot when explicitly requested.
if [ "${RUN_MIGRATIONS:-false}" = "true" ]; then
    echo "[entrypoint] Running migrations..."
    php artisan migrate --force --no-interaction
fi

if [ "${RUN_SEED:-false}" = "true" ]; then
    echo "[entrypoint] Seeding database..."
    php artisan db:seed --force --no-interaction || true
fi

php artisan storage:link --no-interaction || true

# Cache configuration and views for performance.
# NOTE: routes are intentionally NOT cached because api.php uses a closure route.
if [ "${OPTIMIZE:-true}" = "true" ]; then
    php artisan config:cache --no-interaction || true
    php artisan view:cache --no-interaction || true
fi

echo "[entrypoint] Starting: $*"
exec "$@"
