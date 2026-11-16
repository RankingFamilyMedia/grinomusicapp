FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg libflite1 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY server/requirements.txt server/requirements.txt
RUN pip install --no-cache-dir -r server/requirements.txt
COPY . .
RUN useradd -m grinobeats && mkdir -p /data && chown grinobeats:grinobeats /data
USER grinobeats
ENV DATA_DIR=/data HOST=0.0.0.0 PORT=8000
EXPOSE 8000
CMD ["python", "scripts/run_server.py"]
