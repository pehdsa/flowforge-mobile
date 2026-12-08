#!/bin/sh
# Production entrypoint for the PHP image (api, workers, scheduler).
# It never runs migrations: those run in the one-off `migrate` service.
set -eu

# Config/route/event caches depend on runtime env, so they are built at start,
# per container, never at image build time. Opt-in via APP_OPTIMIZE_ON_BOOT=true.
if [ "${APP_OPTIMIZE_ON_BOOT:-false}" = "true" ]; then
    php artisan optimize --no-interaction
fi

# Hand over to the official image entrypoint (keeps `php-fpm` and flag handling).
exec docker-php-entrypoint "$@"
