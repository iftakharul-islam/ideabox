###############################################################################
# Stage 1 — Build front-end assets (Vite client + SSR bundles)
###############################################################################
FROM node:20-alpine AS assets

WORKDIR /app

COPY package.json yarn.lock ./
RUN yarn install --frozen-lockfile

# Only the sources Vite/tsc need to produce public/build and bootstrap/ssr.
COPY tsconfig.json vite.config.js tailwind.config.js postcss.config.js ./
COPY resources resources
COPY public public

RUN yarn build

###############################################################################
# Stage 2 — Install PHP (production) dependencies
###############################################################################
FROM composer:2 AS vendor

WORKDIR /app

COPY composer.json composer.lock ./
RUN composer install \
    --no-dev \
    --no-scripts \
    --prefer-dist \
    --no-interaction \
    --no-progress \
    --optimize-autoloader

###############################################################################
# Base PHP image shared by the dev and production runtime stages
###############################################################################
FROM php:8.2-fpm-alpine AS php-base

# Runtime libraries + PHP extensions required by Laravel / this app.
RUN apk add --no-cache \
        bash \
        icu-libs \
        libzip \
        oniguruma \
    && apk add --no-cache --virtual .build-deps \
        $PHPIZE_DEPS \
        icu-dev \
        libzip-dev \
        oniguruma-dev \
    && docker-php-ext-install -j"$(nproc)" \
        pdo_mysql \
        bcmath \
        intl \
        zip \
        pcntl \
        opcache \
    && apk del .build-deps

WORKDIR /var/www/html

###############################################################################
# Stage 3 — Development runtime (code is bind-mounted via docker-compose)
###############################################################################
FROM php-base AS dev

# Composer for installing/updating dependencies from inside the container.
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

# Xdebug-free, but enable a sane dev php.ini.
COPY docker/php/php.ini /usr/local/etc/php/conf.d/zz-app.ini

EXPOSE 8000
# Default command is overridden by docker-compose, kept here for `docker run`.
CMD ["php", "-S", "0.0.0.0:8000", "-t", "public"]

###############################################################################
# Stage 4 — Production runtime (nginx + php-fpm via supervisor)
###############################################################################
FROM php-base AS app

RUN apk add --no-cache nginx supervisor

# Production PHP/opcache config.
COPY docker/php/php.ini /usr/local/etc/php/conf.d/zz-app.ini
COPY docker/php/opcache.ini /usr/local/etc/php/conf.d/zz-opcache.ini
COPY docker/nginx/default.conf /etc/nginx/http.d/default.conf
COPY docker/supervisor/supervisord.conf /etc/supervisord.conf
COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh

# Application source + built dependencies/assets from the earlier stages.
COPY . .
COPY --from=vendor /app/vendor ./vendor
COPY --from=assets /app/public/build ./public/build
COPY --from=assets /app/bootstrap/ssr ./bootstrap/ssr

RUN chmod +x /usr/local/bin/entrypoint.sh \
    && chown -R www-data:www-data storage bootstrap/cache \
    && rm -rf docker docker-compose.yml Dockerfile

EXPOSE 80

ENTRYPOINT ["entrypoint.sh"]
CMD ["supervisord", "-c", "/etc/supervisord.conf"]
