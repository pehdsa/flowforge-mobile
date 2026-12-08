# syntax=docker/dockerfile:1.7
#
# PHP image for the Laravel 12 API (php-fpm), the queue workers and the scheduler.
# One image, three roles: the role is chosen by the container command in compose.yaml.
#
# Build context: the REPOSITORY ROOT (so docker/php/* and backend/* are both reachable).
#   docker build -f docker/php/Dockerfile --target dev  .
#   docker build -f docker/php/Dockerfile --target prod .
#
# Targets
#   dev  : php.ini-development, composer included, code bind-mounted from ./backend.
#   prod : php.ini-production, code + vendor baked in, root-owned code, non-root runtime.
#
# Never `php artisan serve`: the HTTP entry is php-fpm behind nginx (docker/nginx/default.conf).
# Never migrations on boot: migrations run in the one-off `migrate` service (profile `tools`).

ARG PHP_VERSION=8.4

# ---------------------------------------------------------------------------
# composer binary (copied, never used as a runtime base)
# ---------------------------------------------------------------------------
FROM composer:2 AS composer_bin

# ---------------------------------------------------------------------------
# base: extensions + runtime libraries + non-root user
# ---------------------------------------------------------------------------
FROM php:${PHP_VERSION}-fpm-alpine AS base

ARG HOST_UID=1000
ARG HOST_GID=1000
# phpredis 6.2.x supports PHP 8.4. Pinned so a rebuild is reproducible.
ARG PHPREDIS_VERSION=6.2.0
# Image library: gd by default (see docs/01-arquitetura-e-decisoes.md, ADR-E).
# INSTALL_IMAGICK=true adds imagick + ImageMagick with HEIC/WebP coders.
ARG INSTALL_IMAGICK=false
ARG IMAGICK_VERSION=3.8.0

# Runtime libraries stay; build dependencies are removed in the same layer.
RUN set -eux; \
    apk add --no-cache \
        icu-libs libpq libzip libpng libjpeg-turbo libwebp freetype \
        fcgi tzdata; \
    apk add --no-cache --virtual .build-deps \
        $PHPIZE_DEPS linux-headers \
        icu-dev postgresql-dev libzip-dev \
        libpng-dev libjpeg-turbo-dev libwebp-dev freetype-dev; \
    docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp; \
    docker-php-ext-install -j"$(nproc)" \
        pdo_pgsql pgsql intl pcntl opcache exif zip bcmath gd; \
    pecl install "redis-${PHPREDIS_VERSION}"; \
    docker-php-ext-enable redis; \
    if [ "${INSTALL_IMAGICK}" = "true" ]; then \
        apk add --no-cache imagemagick imagemagick-heic imagemagick-jpeg imagemagick-webp; \
        apk add --no-cache --virtual .imagick-build imagemagick-dev; \
        pecl install "imagick-${IMAGICK_VERSION}"; \
        docker-php-ext-enable imagick; \
        apk del .imagick-build; \
    fi; \
    apk del .build-deps; \
    rm -rf /tmp/pear /var/cache/apk/*; \
    php -m | grep -qi '^pdo_pgsql$'; \
    php -m | grep -qi '^redis$'; \
    php -m | grep -qi '^gd$'

# Non-root runtime user. UID/GID are build args so a dev bind mount stays writable.
RUN set -eux; \
    addgroup -g "${HOST_GID}" app; \
    adduser -D -H -u "${HOST_UID}" -G app -s /sbin/nologin app; \
    mkdir -p /var/www/html/storage/app/public /var/www/html/storage/app/private \
             /var/www/html/storage/app/tmp \
             /var/www/html/storage/framework/cache/data \
             /var/www/html/storage/framework/sessions \
             /var/www/html/storage/framework/views \
             /var/www/html/storage/logs \
             /var/www/html/bootstrap/cache; \
    chown -R app:app /var/www/html/storage /var/www/html/bootstrap

COPY docker/php/conf.d/zz-app.ini      /usr/local/etc/php/conf.d/zz-app.ini
COPY docker/php/php-fpm.d/zz-app.conf  /usr/local/etc/php-fpm.d/zz-app.conf

WORKDIR /var/www/html

# php-fpm listens on 9000 (unprivileged port), so the master can run as `app`.
EXPOSE 9000

# ---------------------------------------------------------------------------
# dev: composer + development ini; code is bind-mounted from ./backend
# ---------------------------------------------------------------------------
FROM base AS dev

RUN set -eux; \
    apk add --no-cache git unzip; \
    cp "$PHP_INI_DIR/php.ini-development" "$PHP_INI_DIR/php.ini"

COPY --from=composer_bin /usr/bin/composer /usr/bin/composer
COPY docker/php/conf.d/opcache-dev.ini /usr/local/etc/php/conf.d/zz-opcache.ini

ENV COMPOSER_HOME=/tmp/composer \
    COMPOSER_CACHE_DIR=/tmp/composer/cache

USER app
CMD ["php-fpm"]

# ---------------------------------------------------------------------------
# vendor: production dependencies + optimized autoloader (build-only stage)
# ---------------------------------------------------------------------------
FROM base AS vendor

COPY --from=composer_bin /usr/bin/composer /usr/bin/composer
ENV COMPOSER_HOME=/tmp/composer \
    COMPOSER_CACHE_DIR=/tmp/composer/cache \
    COMPOSER_ALLOW_SUPERUSER=1

WORKDIR /app

# Dependencies first, so a code-only change reuses this layer.
COPY backend/composer.json backend/composer.lock ./
RUN --mount=type=cache,target=/tmp/composer/cache \
    composer install --no-dev --no-interaction --no-progress \
        --prefer-dist --no-scripts --no-autoloader

COPY backend/ ./
RUN set -eux; \
    composer dump-autoload --no-dev --optimize --no-interaction; \
    rm -rf tests .env .env.* storage/logs/* bootstrap/cache/*.php

# ---------------------------------------------------------------------------
# prod: baked code, production ini, opcache without timestamp checks
# ---------------------------------------------------------------------------
FROM base AS prod

RUN cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"
COPY docker/php/conf.d/opcache-prod.ini /usr/local/etc/php/conf.d/zz-opcache.ini

# Code is owned by root and read-only for `app`; only storage/ and bootstrap/cache/ are writable.
COPY --from=vendor /app /var/www/html
RUN set -eux; \
    mkdir -p storage/app/public storage/app/private storage/app/tmp \
             storage/framework/cache/data storage/framework/sessions \
             storage/framework/views storage/logs bootstrap/cache; \
    chown -R app:app storage bootstrap/cache

COPY docker/php/entrypoint.sh /usr/local/bin/app-entrypoint
RUN chmod 0755 /usr/local/bin/app-entrypoint

USER app
ENTRYPOINT ["app-entrypoint"]
CMD ["php-fpm"]
