# Running IdeaBox with Docker

This project ships with a Docker setup for both **local development** and
**production**.

## Local development (docker-compose)

A full stack — app, Vite dev server, MySQL, Redis and Mailpit — is defined in
`docker-compose.yml`. The whole project is bind-mounted so code changes are
reflected live.

```bash
docker compose up --build
```

On first boot the `app` container will copy `.env.example` → `.env`, install
Composer dependencies, generate an `APP_KEY` and run migrations.

| Service     | URL / Port                      | Notes                                   |
| ----------- | ------------------------------- | --------------------------------------- |
| App         | http://localhost:8000           | Laravel (`php artisan serve`)           |
| Vite (HMR)  | http://localhost:5173           | Front-end hot reload                    |
| MySQL       | localhost:3306                  | db `ideabox`, user `ideabox` / `secret` |
| Redis       | localhost:6379                  | cache / queue / sessions                |
| Mailpit     | http://localhost:8025           | catches outgoing mail                   |

Seed the default admin account (`admin@example.com` / `password`):

```bash
docker compose exec app php artisan db:seed
```

Run tests or any artisan/composer command inside the container:

```bash
docker compose exec app ./vendor/bin/pest
docker compose exec app php artisan migrate:fresh --seed
```

Stop and remove everything (including the database volume):

```bash
docker compose down -v
```

## Production image

The `Dockerfile` builds a self-contained image that serves the app with
**nginx + php-fpm** managed by **supervisor**. Front-end assets and Composer
(`--no-dev`) dependencies are compiled in separate build stages, so the final
image contains only what it needs to run.

```bash
# Build the production image (defaults to the `app` stage)
docker build -t ideabox:latest .

# Run it
docker run -d --name ideabox -p 80:80 \
  -e APP_KEY="base64:..." \
  -e APP_URL="https://feedback.example.com" \
  -e DB_HOST=... -e DB_DATABASE=... -e DB_USERNAME=... -e DB_PASSWORD=... \
  -e RUN_MIGRATIONS=true \
  ideabox:latest
```

### Entrypoint behaviour

The entrypoint (`docker/entrypoint.sh`) is controlled with environment
variables:

| Variable          | Default | Effect                                              |
| ----------------- | ------- | --------------------------------------------------- |
| `RUN_MIGRATIONS`  | `false` | Run `php artisan migrate --force` on boot           |
| `RUN_SEED`        | `false` | Run `php artisan db:seed --force` on boot           |
| `WAIT_FOR_DB`     | `true`  | Wait for the database before migrating              |
| `OPTIMIZE`        | `true`  | Cache config + views (routes are **not** cached¹)   |

¹ Route caching is skipped because `routes/api.php` registers a closure route,
which Laravel cannot serialise.

### Notes

- Provide a stable `APP_KEY` via the environment in production; otherwise the
  entrypoint generates an ephemeral one on each boot.
- Inertia SSR assets are built and shipped, but the runtime serves
  client-side rendered pages (no Node process is required in the production
  image).
- The image listens on port `80`; put it behind your own TLS-terminating
  proxy / load balancer.
