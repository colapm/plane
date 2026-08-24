"""Exit zero once Celery's AMQP broker accepts a connection.

Used by .niteshift/files/bootstrap-backend.sh: the instance registration that
follows publishes a Celery task, and RabbitMQ reports itself healthy before it
will accept logins on the `plane` vhost. Reads the same environment as the API.
"""

import os
import sys

import kombu

url = (
    os.environ.get("AMQP_URL")
    or "amqp://{user}:{password}@{host}:{port}/{vhost}".format(
        user=os.environ.get("RABBITMQ_USER", "guest"),
        password=os.environ.get("RABBITMQ_PASSWORD", "guest"),
        host=os.environ.get("RABBITMQ_HOST", "localhost"),
        port=os.environ.get("RABBITMQ_PORT", "5672"),
        vhost=os.environ.get("RABBITMQ_VHOST", "/"),
    )
)

connection = kombu.Connection(url)
try:
    connection.ensure_connection(max_retries=0, timeout=5)
except Exception as exc:  # noqa: BLE001 - any failure means "not ready yet"
    print(f"broker not ready: {exc}", file=sys.stderr)
    raise SystemExit(1) from exc
finally:
    connection.release()
