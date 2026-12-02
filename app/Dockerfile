FROM python:3.13-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py test_app.py ./
# runs as root: reading the mounted docker.sock requires it
CMD ["gunicorn", "--bind", "0.0.0.0:5000", "app:app"]
