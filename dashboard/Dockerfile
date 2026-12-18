# start from a small official python image
FROM python:3.12-slim

WORKDIR /app

# install libraries FIRST, so docker caches this layer.
# rebuilding after a code-only change then takes seconds, not minutes.
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py .

# never run as root inside a container (if it's hacked, damage stays small)
RUN useradd --create-home appuser
USER appuser

EXPOSE 8000
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]