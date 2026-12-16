FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    ENTORNO=produccion

WORKDIR /app

# Usuario sin privilegios: si alguien vulnera la API, no es root.
RUN useradd --create-home --uid 10001 appuser

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY --chown=appuser:appuser . .

USER appuser

EXPOSE 8000

# Los secretos (MONGOURL, JWTSECRET, MASTERCLAVE...) llegan como variables de
# entorno del proveedor; nunca se guardan dentro de la imagen.
# $PORT lo define el proveedor; en local queda en 8000.
CMD ["sh", "-c", "uvicorn main:app --host 0.0.0.0 --port ${PORT:-8000} --proxy-headers"]
