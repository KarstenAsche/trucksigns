# Truck Signs API v2

![Truck Signs](./src/screenshots/Truck_Signs_logo.png)

## Table of Contents

- [Project overview](#project-overview)
- [Quickstart](#quickstart)
  - [Prerequisites](#prerequisites)
  - [How to build the image](#how-to-build-the-image)
  - [Configure and start the stack](#configure-and-start-the-stack)
- [Usage](#usage)
  - [Environment variables](#environment-variables)
  - [Startup and storage](#startup-and-storage)
  - [Run the image manually](#run-the-image-manually)
  - [API and admin](#api-and-admin)
- [Verify the deployment](#verify-the-deployment)
- [CI workflows](#ci-workflows)
- [Production considerations](#production-considerations)
- [Repository guide](#repository-guide)
- [Troubleshooting](#troubleshooting)
- [Admin screenshots](#admin-screenshots)

## Project overview

Truck Signs API v2 is the Django REST backend for a store selling custom truck lettering and vinyl designs. Customers can select products, colors and lettering options or upload designs. Staff manage the catalog and orders through Django admin.

Docker Compose runs two services on its default network.

| Service | Purpose | Access |
| --- | --- | --- |
| `backend` | Python 3.12, Django 5.2.8 and Gunicorn 23 | Host port `8020` forwards to container port `8000` |
| `db` | PostgreSQL 16 Alpine | Internal hostname `db` on port `5432`. No published database port. |

## Quickstart

### Prerequisites

Install Git and Docker with the Compose v2 plugin. Start Docker and make sure host port 8020 is free. The commands below use Bash or Git Bash. Python and PostgreSQL run inside containers.

If you already have the project, open its root directory. Otherwise, replace the placeholder with your repository URL. Until the pull request is merged, check out the feature branch containing the Compose changes.

```bash
git clone '<repository-url>' trucksigns
cd trucksigns
```

### How to build the image

```bash
docker build -t truck-signs-api:local .
docker run --rm --entrypoint python truck-signs-api:local --version
docker run --rm --entrypoint python truck-signs-api:local -m django --version
```

The version checks bypass the startup script, so they work before the database is running. Once configured, you can also build the backend with `docker compose build backend`.

### Configure and start the stack

1. On a new installation, run `cp example.env .env`. Keep any existing `.env` file.
2. Fill in the eight [required variables](#environment-variables). Use distinct passwords for PostgreSQL and Django admin. Keep the signing key stable across restarts. To generate a random value locally, run the following command separately for each secret. Keep its output private.

   ```bash
   docker run --rm --entrypoint python truck-signs-api:local -c "import secrets; print(secrets.token_urlsafe(64))"
   ```

3. Validate the configuration and start both services.

   ```bash
   docker compose config --quiet
   docker compose up -d --build
   docker compose ps
   docker compose logs --tail=50 backend
   ```

4. Wait for PostgreSQL to report `healthy` and for Gunicorn to start its workers. Open [Django admin](http://localhost:8020/admin/) and sign in with the configured Django superuser. Check the [product color API](http://localhost:8020/truck-signs/product-color/). An empty list is valid for a new catalog.

## Usage

### Environment variables

Compose reads `.env` in the project root and passes the selected variables to each service. Keep the file out of Git and the image. Commit only the template with blank fields or harmless examples.

| Required variable | Purpose |
| --- | --- |
| `SECRET_KEY` | Random Django signing key |
| `ALLOWED_HOSTS` | Comma-separated hostnames or addresses without schemes or ports. Include `localhost` for local access. |
| `DB_NAME` | PostgreSQL database to initialize and use |
| `DB_USER` | PostgreSQL login used by the backend |
| `DB_PASSWORD` | Password for that login |
| `DJANGO_SUPERUSER_USERNAME` | Account checked during startup |
| `DJANGO_SUPERUSER_EMAIL` | Email address used to create the account |
| `DJANGO_SUPERUSER_PASSWORD` | Initial password for the Django admin account |

Compose maps `DB_NAME`, `DB_USER` and `DB_PASSWORD` to `POSTGRES_DB`, `POSTGRES_USER` and `POSTGRES_PASSWORD` for database initialization. Changing these variables later does not update an initialized database or rotate its credentials.

The backend service sets `DB_HOST` to `db` and `DB_PORT` to `5432`. It uses `MODE=prod` with `DEBUG_ENABLED=False`. Production mode requires PostgreSQL and disables debug output. The CI test job uses `MODE=dev` with SQLite.

For a VM, add its hostname or address to `ALLOWED_HOSTS` in the private environment file. Reapply the configuration with `docker compose up -d`. Check `http://<vm-host>:8020/truck-signs/product-color/` from an authorized client. To change the host port for another environment, edit the left side of `8020:8000` in the backend service and update the URLs accordingly. Keep 8020 for this assignment.

### Startup and storage

Compose waits for the database health check. The backend then checks whether it can authenticate to PostgreSQL, trying up to 30 times with a five-second pause between attempts. On success, the entrypoint runs migrations, collects static files and checks the configured superuser.

An existing superuser keeps its credentials. If a regular user already has the requested name, startup stops without granting additional privileges. The entrypoint replaces its shell with Gunicorn running `tsa_app.wsgi:application` with four workers. Both services use `restart: unless-stopped`.

| Location | Contents | Lifetime |
| --- | --- | --- |
| `postgres_data` → `/var/lib/postgresql/data` | PostgreSQL data | Named volume |
| `media_data` → `/app/src/mediafiles` | Uploaded media | Named volume |
| `/app/src/staticfiles` | Static assets served by WhiteNoise | Rebuilt at startup |

Use `docker compose down` to remove the containers and network while retaining the named volumes. Keep the same Compose project name when starting again. **Adding `--volumes` removes the managed volumes and their data.**

### Run the image manually

For a temporary foreground run after Quickstart, leave the Compose database running and stop the backend to free the host port. Use a private Docker-compatible env file containing the eight required variables as plain `NAME=value` lines without shell quoting or interpolation. Replace the placeholder before running the command.

```bash
docker compose stop backend
DB_CONTAINER=$(docker compose ps -q db)
BACKEND_CONTAINER=$(docker compose ps --all -q backend)
NETWORK=$(docker inspect --format '{{range $name, $network := .NetworkSettings.Networks}}{{$name}}{{end}}' "${DB_CONTAINER}")
docker run --rm --network "${NETWORK}" --publish 8020:8000 \
  --volumes-from "${BACKEND_CONTAINER}" \
  --env-file '<path-to-private-runtime-env>' \
  --env MODE=prod --env DEBUG_ENABLED=False --env DB_HOST=db --env DB_PORT=5432 \
  truck-signs-api:local
```

This example assumes the project's single default network. It reuses the stopped backend's media volume. Press Ctrl+C to exit and run `docker compose start backend` to resume normal operation.

### API and admin

| Request | Returns |
| --- | --- |
| `GET /truck-signs/categories/` | Vinyl categories with dimensions and prices |
| `GET /truck-signs/products/` | Product catalog |
| `GET /truck-signs/product-color/` | Available colors |
| `GET /truck-signs/lettering-item-categories/` | Lettering options |
| `GET /truck-signs/truck-logo-list/` | Products in the `Truck Sign` category that are not customer uploads |

A product belongs to a category. A product variation combines the selected product with customization options. To include a design in the truck logo list, create the `Truck Sign` category in admin and assign the product to it.

## Verify the deployment

Run the following checks after startup.

```bash
docker compose exec backend id
docker compose exec backend python manage.py check
docker compose exec backend python manage.py migrate --check
curl -fsS http://localhost:8020/truck-signs/product-color/
```

The backend runs as `appuser` with UID 10001. The source directory should be read-only for that account. The static and media directories must be writable.

To verify persistence, create a product color in admin using a unique nickname and a valid hex color. Record its ID and both field values from the API.

1. Run `docker compose restart`. Wait for startup, then fetch the color list again.
2. Run `docker compose down && docker compose up -d`. Wait for startup and repeat the request.
3. Confirm that the same ID, nickname and color are present after both operations. Sign in to admin again. The backend logs should show that the existing superuser was skipped.

The superuser alone cannot prove persistence because startup can create it again. The product color is independent of that initialization.

## CI workflows

| Workflow | Trigger | Jobs |
| --- | --- | --- |
| [Lint and test](.github/workflows/test.yaml) | Push to `main` or pull request targeting `main` with changes to Python files or `requirements.txt` | Runs Flake8, Black and isort on Python 3.12. If lint passes, runs Django tests from `src` using SQLite. |
| [Check open PR](.github/workflows/check-open-pr.yaml) | Push to a branch other than `main` or opening a pull request | Uses the GitHub CLI to check for an open pull request from the branch. |
| [Build application](.github/workflows/build.yaml) | Tag push or manual dispatch | Uses Docker Buildx to build and publish the image to GitHub Container Registry with `latest` and the Git ref name as tags. |

The lint and test workflow does not exercise the Compose stack. Changes limited to Docker or documentation files do not meet its path filter. Use the deployment checks above to verify PostgreSQL and persistence.

## Production considerations

The course setup exposes HTTP on port 8020. Restrict VM access to authorized clients and use HTTPS before sending admin credentials across an untrusted network. Run `docker compose exec backend python manage.py check --deploy` to review HTTPS redirection, secure session and CSRF cookies, and HSTS. Enable HSTS only after verifying reliable HTTPS access.

The official PostgreSQL image creates the initialization role with superuser privileges. This setup also uses that role for Django. For a public production deployment, provision a separate application role with limited privileges. Plan backups and separate media delivery. A volume retains uploads but does not serve them over HTTP.

See the [Django deployment checklist](https://docs.djangoproject.com/en/5.2/howto/deployment/checklist/), [PostgreSQL image documentation](https://hub.docker.com/_/postgres) and [Compose networking guide](https://docs.docker.com/compose/how-tos/networking/).

## Repository guide

| Path | Purpose |
| --- | --- |
| `Dockerfile`, `.dockerignore` | Build the non-root backend image and exclude local secrets, caches and generated files from the build context |
| `docker-compose.yml`, `entrypoint.sh` | Define services, volumes, health checks and the backend startup sequence |
| `example.env`, `.gitignore` | Provide the configuration template and keep local files out of version control |
| `requirements.txt`, `pyproject.toml` | Pin direct Python dependencies and configure linting and formatting |
| `src/manage.py`, `src/tsa_app/` | Django CLI, settings, root URL routes and WSGI entry point |
| `src/tsa_products/` | Models, migrations, serializers, views, routes, admin configuration and tests |
| `src/templates/`, `src/screenshots/` | HTML templates and interface screenshots |
| `.github/workflows/`, [docs/testing.md](docs/testing.md) | Automation and local code-quality checks |
| `Procfile` | Legacy process declaration. Compose starts Gunicorn through the entrypoint. |

## Troubleshooting

- **The entrypoint cannot find Bash.** Save `entrypoint.sh` with LF line endings, then run `docker compose up -d --build backend`.
- **The backend cannot reach PostgreSQL.** Check `docker compose logs --tail=50 db` and confirm that the configured credentials match the existing database. Keep the volume intact.
- **A VM request returns HTTP 400.** Check the hostname in `ALLOWED_HOSTS` and recreate the backend with `docker compose up -d backend`.
- **An upload fails with a permission error.** Check `docker compose exec backend id` and the ownership of the mounted media directory before changing permissions.

## Admin screenshots

[Desktop overview](src/screenshots/Admin_Panel_View.png) · [Desktop view 2](src/screenshots/Admin_Panel_View_2.png) · [Desktop view 3](src/screenshots/Admin_Panel_View_3.png)

[Mobile overview](src/screenshots/Admin_Panel_View_Mobile.png) · [Mobile view 2](src/screenshots/Admin_Panel_View_Mobile_2.png) · [Mobile view 3](src/screenshots/Admin_Panel_View_Mobile_3.png)
