FROM python:3.12-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY src/ /app/src
COPY entrypoint.sh /app/entrypoint.sh

RUN groupadd --gid 10001 appgroup \
    && useradd --uid 10001 \
        --gid appgroup \
        --no-create-home \
        --no-log-init \
        --shell /usr/sbin/nologin \
        appuser

RUN chmod 755 /app/entrypoint.sh \
    && mkdir -p /app/src/staticfiles /app/src/mediafiles \
    && chown appuser:appgroup \
        /app/src/staticfiles \
        /app/src/mediafiles

WORKDIR /app/src

USER appuser

EXPOSE 8000

ENTRYPOINT ["/app/entrypoint.sh"]
