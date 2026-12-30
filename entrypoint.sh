#!/usr/bin/env bash
set -euo pipefail

MAX_ATTEMPTS=30
ATTEMPT=1

echo "Waiting for PostgreSQL..."

while ! python -c '
import os
import psycopg2

connection = psycopg2.connect(
    dbname=os.environ["DB_NAME"],
    user=os.environ["DB_USER"],
    password=os.environ["DB_PASSWORD"],
    host=os.environ["DB_HOST"],
    port=os.environ["DB_PORT"],
    connect_timeout=5,
)
connection.close()
' > /dev/null 2>&1; do

    if (( ATTEMPT >= MAX_ATTEMPTS )); then
        echo "ERROR: PostgreSQL connection failed." >&2
        exit 1
    fi

    echo "PostgreSQL unavailable (${ATTEMPT}/${MAX_ATTEMPTS}). Retrying..."
    ATTEMPT=$((ATTEMPT + 1))
    sleep 5
done

echo "PostgreSQL is ready."

echo "Running database migrations..."
python manage.py migrate --noinput

echo "Collecting static files..."
python manage.py collectstatic --noinput

echo "Checking Django superuser..."

python - <<'PY'
import os
import django

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "tsa_app.settings")
django.setup()

from django.contrib.auth import get_user_model
from django.core.management import call_command

User = get_user_model()
username = os.environ["DJANGO_SUPERUSER_USERNAME"]

user = User.objects.filter(username=username).first()

if user is None:
    call_command("createsuperuser", interactive=False)
elif not user.is_superuser:
    raise RuntimeError("Existing username does not belong to a superuser.")
else:
    print("Superuser already exists. Skipping creation.")
PY

echo "Starting Gunicorn..."

exec gunicorn tsa_app.wsgi:application \
    --bind 0.0.0.0:8000 \
    --workers 4
