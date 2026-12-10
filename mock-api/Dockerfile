FROM python:3.12.8-slim
WORKDIR /app
COPY server.py /app/server.py
RUN mkdir /data && chown -R 10001:10001 /app /data
USER 10001:10001
EXPOSE 8080
HEALTHCHECK --interval=5s --timeout=3s --retries=10 CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health',timeout=2)"
CMD ["python", "-u", "server.py"]
