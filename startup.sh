#!/bin/bash
set -euo pipefail

echo "=== Starting ProfessorOS on Azure App Service ==="
cd "$(dirname "$0")/backend" || cd backend

echo "Running database migrations..."
python -m alembic upgrade head

if [ "${ENVIRONMENT:-production}" = "development" ] && [ "${ENABLE_DEV_SEED:-false}" = "true" ]; then
  echo "Development seeding enabled: ensuring seed users & demo showcase..."
  python seed_dev.py
  python seed_demo_showcase.py
else
  echo "Production/non-seeded startup: skipping seed_dev.py and seed_demo_showcase.py."
fi

PORT="${WEBSITES_PORT:-${PORT:-8000}}"
echo "Starting Uvicorn on port $PORT..."
exec python -m uvicorn app.main:app --host 0.0.0.0 --port "$PORT"
